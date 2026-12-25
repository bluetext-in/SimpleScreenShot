using System.Globalization;
using System.Text.Json;

namespace SimpleScreenShot.Core;

public sealed record ScreenshotEntry(Guid Id, string FileName, DateTimeOffset CreatedAt, int Width, int Height, string Source)
{
    public string SizeText => $"{Width} × {Height}";
}

/// <summary>
/// Local screenshot history: PNG files plus index.json in one folder, newest first. Keeps the original,
/// unannotated captures (as the Mac app does), so turn it off before capturing sensitive material.
/// </summary>
public sealed class ScreenshotHistory
{
    private const string IndexFile = "index.json";
    private static readonly JsonSerializerOptions Options = new() { WriteIndented = false };
    private List<ScreenshotEntry> _entries = [];

    public ScreenshotHistory(string folder)
    {
        Folder = folder;
        Load();
    }

    public string Folder { get; }

    public IReadOnlyList<ScreenshotEntry> Entries => _entries;

    public event EventHandler? Changed;

    public string PathFor(ScreenshotEntry entry) => System.IO.Path.Combine(Folder, entry.FileName);

    public ScreenshotEntry? Find(Guid id) => _entries.FirstOrDefault(e => e.Id == id);

    /// <summary>Stores a PNG and drops the oldest entries beyond <paramref name="limit"/>.</summary>
    public ScreenshotEntry Add(byte[] png, int width, int height, string source, int limit, DateTimeOffset now)
    {
        Directory.CreateDirectory(Folder);
        var id = Guid.NewGuid();
        var name = $"{now.LocalDateTime.ToString("yyyy-MM-dd_HH-mm-ss", CultureInfo.InvariantCulture)}_{id.ToString("N")[..8]}.png";
        File.WriteAllBytes(System.IO.Path.Combine(Folder, name), png);
        var entry = new ScreenshotEntry(id, name, now, width, height, source);
        _entries.Insert(0, entry);
        PruneInternal(limit);
        Save();
        Changed?.Invoke(this, EventArgs.Empty);
        return entry;
    }

    public void Delete(IEnumerable<Guid> ids)
    {
        var set = ids.ToHashSet();
        if (set.Count == 0) return;
        foreach (var entry in _entries.Where(e => set.Contains(e.Id))) TryDelete(PathFor(entry));
        _entries.RemoveAll(e => set.Contains(e.Id));
        Save();
        Changed?.Invoke(this, EventArgs.Empty);
    }

    public void Clear() => Delete(_entries.Select(e => e.Id).ToList());

    public void Prune(int limit)
    {
        if (PruneInternal(limit))
        {
            Save();
            Changed?.Invoke(this, EventArgs.Empty);
        }
    }

    /// <summary>Entries whose date, time, size or capture type contains the text.</summary>
    public IReadOnlyList<ScreenshotEntry> Search(string? query)
    {
        if (string.IsNullOrWhiteSpace(query)) return _entries;
        var q = query.Trim();
        return _entries.Where(e =>
            e.CreatedAt.LocalDateTime.ToString("yyyy-MM-dd HH:mm", CultureInfo.InvariantCulture).Contains(q, StringComparison.OrdinalIgnoreCase) ||
            e.CreatedAt.LocalDateTime.ToString("D", CultureInfo.CurrentCulture).Contains(q, StringComparison.OrdinalIgnoreCase) ||
            e.Source.Contains(q, StringComparison.OrdinalIgnoreCase) ||
            e.SizeText.Replace(" ", "").Contains(q.Replace(" ", "").Replace('x', '×'), StringComparison.OrdinalIgnoreCase)).ToList();
    }

    private bool PruneInternal(int limit)
    {
        limit = Math.Max(1, limit);
        if (_entries.Count <= limit) return false;
        foreach (var entry in _entries.Skip(limit)) TryDelete(PathFor(entry));
        _entries = _entries.Take(limit).ToList();
        return true;
    }

    private void Load()
    {
        var index = System.IO.Path.Combine(Folder, IndexFile);
        try
        {
            if (File.Exists(index))
                _entries = JsonSerializer.Deserialize<List<ScreenshotEntry>>(File.ReadAllText(index), Options) ?? [];
        }
        catch (Exception ex) when (ex is JsonException or IOException or UnauthorizedAccessException)
        {
            _entries = [];
        }
        // Forget entries whose files were deleted outside the app.
        int before = _entries.Count;
        _entries = _entries.Where(e => e.FileName.IndexOfAny(System.IO.Path.GetInvalidFileNameChars()) < 0 && File.Exists(PathFor(e)))
                           .OrderByDescending(e => e.CreatedAt).ToList();
        if (_entries.Count != before) Save();
    }

    private void Save()
    {
        Directory.CreateDirectory(Folder);
        AtomicFile.WriteAllText(System.IO.Path.Combine(Folder, IndexFile), JsonSerializer.Serialize(_entries, Options));
    }

    private static void TryDelete(string path)
    {
        try { File.Delete(path); }
        catch (IOException) { }
        catch (UnauthorizedAccessException) { }
    }
}
