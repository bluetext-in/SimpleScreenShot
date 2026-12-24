using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace SimpleScreenShot.Core;

public enum ClipboardKind { Text, Image, Files }

public enum ClipboardSort { Newest, Oldest, Kind }

public sealed record ClipboardEntry
{
    public Guid Id { get; init; } = Guid.NewGuid();
    public ClipboardKind Kind { get; init; }
    public DateTimeOffset CopiedAt { get; init; }
    /// <summary>First characters of the text, the file names, or the image size.</summary>
    public string Preview { get; init; } = "";
    public int CharacterCount { get; init; }
    public int ImageWidth { get; init; }
    public int ImageHeight { get; init; }
    /// <summary>File paths (stored as references, not copies).</summary>
    public string[] Files { get; init; } = [];
    /// <summary>Payload file in the history folder (text or PNG), if any.</summary>
    public string? DataFile { get; init; }
    public string ContentHash { get; init; } = "";
    public long ByteSize { get; init; }

    [JsonIgnore]
    public string Title => Kind switch
    {
        ClipboardKind.Image => $"Image {ImageWidth} × {ImageHeight}",
        ClipboardKind.Files => Files.Length == 1 ? System.IO.Path.GetFileName(Files[0]) : $"{Files.Length} files",
        _ => Preview,
    };
}

/// <summary>
/// Persistent clipboard history: index.json plus one payload file per text or image entry. Copying the
/// same thing again moves it to the top instead of adding a duplicate. Old entries are dropped beyond
/// <see cref="MaxEntries"/> or <see cref="MaxBytes"/> (128 MB, like the Mac app).
/// </summary>
public sealed class ClipboardHistory
{
    private const string IndexFile = "index.json";
    private const int PreviewLength = 300;
    private static readonly JsonSerializerOptions Options = new() { Converters = { new JsonStringEnumConverter() } };
    private List<ClipboardEntry> _entries = [];

    public ClipboardHistory(string folder, long maxBytes = 128L * 1024 * 1024, int maxEntries = 500)
    {
        Folder = folder;
        MaxBytes = maxBytes;
        MaxEntries = maxEntries;
        Load();
    }

    public string Folder { get; }
    public long MaxBytes { get; }
    public int MaxEntries { get; }
    public IReadOnlyList<ClipboardEntry> Entries => _entries;

    public event EventHandler? Changed;

    /// <summary>Records text. Returns null when there is nothing to record.</summary>
    public ClipboardEntry? AddText(string text, DateTimeOffset now)
    {
        if (string.IsNullOrWhiteSpace(text)) return null;
        var bytes = Encoding.UTF8.GetBytes(text);
        if (bytes.Length > MaxBytes) return null;
        var hash = Hash(ClipboardKind.Text, bytes);
        if (MoveToTop(hash, now) is { } existing) return existing;
        var id = Guid.NewGuid();
        var file = id.ToString("N") + ".txt";
        WritePayload(file, bytes);
        var preview = text.Length > PreviewLength ? text[..PreviewLength] : text;
        return Insert(new ClipboardEntry
        {
            Id = id, Kind = ClipboardKind.Text, CopiedAt = now, Preview = preview.Replace("\r\n", "\n"),
            CharacterCount = text.Length, DataFile = file, ContentHash = hash, ByteSize = bytes.Length,
        });
    }

    public ClipboardEntry? AddImage(byte[] png, int width, int height, DateTimeOffset now)
    {
        if (png.Length == 0 || png.Length > MaxBytes) return null;
        var hash = Hash(ClipboardKind.Image, png);
        if (MoveToTop(hash, now) is { } existing) return existing;
        var id = Guid.NewGuid();
        var file = id.ToString("N") + ".png";
        WritePayload(file, png);
        return Insert(new ClipboardEntry
        {
            Id = id, Kind = ClipboardKind.Image, CopiedAt = now, Preview = $"{width} × {height}",
            ImageWidth = width, ImageHeight = height, DataFile = file, ContentHash = hash, ByteSize = png.Length,
        });
    }

    public ClipboardEntry? AddFiles(IReadOnlyList<string> paths, DateTimeOffset now)
    {
        var files = paths.Where(p => !string.IsNullOrWhiteSpace(p)).ToArray();
        if (files.Length == 0) return null;
        var bytes = Encoding.UTF8.GetBytes(string.Join('\n', files));
        var hash = Hash(ClipboardKind.Files, bytes);
        if (MoveToTop(hash, now) is { } existing) return existing;
        return Insert(new ClipboardEntry
        {
            Kind = ClipboardKind.Files, CopiedAt = now, Files = files,
            Preview = string.Join(", ", files.Select(System.IO.Path.GetFileName)), ContentHash = hash, ByteSize = bytes.Length,
        });
    }

    public string? LoadText(ClipboardEntry entry)
    {
        if (entry.Kind != ClipboardKind.Text || entry.DataFile is null) return null;
        try { return File.ReadAllText(System.IO.Path.Combine(Folder, entry.DataFile), Encoding.UTF8); }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { return null; }
    }

    public string? ImagePath(ClipboardEntry entry) =>
        entry.Kind == ClipboardKind.Image && entry.DataFile is not null ? System.IO.Path.Combine(Folder, entry.DataFile) : null;

    /// <summary>Text of the selected entries joined by line breaks; file entries contribute their paths.</summary>
    public string CombinedText(IEnumerable<ClipboardEntry> entries)
    {
        var parts = new List<string>();
        foreach (var entry in entries)
        {
            if (entry.Kind == ClipboardKind.Text && LoadText(entry) is { } text) parts.Add(text);
            else if (entry.Kind == ClipboardKind.Files) parts.AddRange(entry.Files);
        }
        return string.Join(Environment.NewLine, parts);
    }

    public IReadOnlyList<ClipboardEntry> Query(string? search, ClipboardSort sort)
    {
        IEnumerable<ClipboardEntry> result = _entries;
        if (!string.IsNullOrWhiteSpace(search))
        {
            var q = search.Trim();
            result = result.Where(e => e.Preview.Contains(q, StringComparison.CurrentCultureIgnoreCase) ||
                                       e.Files.Any(f => f.Contains(q, StringComparison.CurrentCultureIgnoreCase)) ||
                                       (e.Kind == ClipboardKind.Text && e.CharacterCount > PreviewLength &&
                                        (LoadText(e)?.Contains(q, StringComparison.CurrentCultureIgnoreCase) ?? false)));
        }
        return sort switch
        {
            ClipboardSort.Oldest => result.OrderBy(e => e.CopiedAt).ToList(),
            ClipboardSort.Kind => result.OrderBy(e => e.Kind).ThenByDescending(e => e.CopiedAt).ToList(),
            _ => result.OrderByDescending(e => e.CopiedAt).ToList(),
        };
    }

    public void Delete(IEnumerable<Guid> ids)
    {
        var set = ids.ToHashSet();
        if (set.Count == 0) return;
        foreach (var entry in _entries.Where(e => set.Contains(e.Id))) DeletePayload(entry);
        _entries.RemoveAll(e => set.Contains(e.Id));
        Save();
        Changed?.Invoke(this, EventArgs.Empty);
    }

    public void Clear() => Delete(_entries.Select(e => e.Id).ToList());

    public long TotalBytes => _entries.Sum(e => e.ByteSize);

    private ClipboardEntry? MoveToTop(string hash, DateTimeOffset now)
    {
        int index = _entries.FindIndex(e => e.ContentHash == hash);
        if (index < 0) return null;
        var moved = _entries[index] with { CopiedAt = now };
        _entries.RemoveAt(index);
        _entries.Insert(0, moved);
        Save();
        Changed?.Invoke(this, EventArgs.Empty);
        return moved;
    }

    private ClipboardEntry Insert(ClipboardEntry entry)
    {
        _entries.Insert(0, entry);
        while (_entries.Count > 1 && (_entries.Count > MaxEntries || TotalBytes > MaxBytes))
        {
            DeletePayload(_entries[^1]);
            _entries.RemoveAt(_entries.Count - 1);
        }
        Save();
        Changed?.Invoke(this, EventArgs.Empty);
        return entry;
    }

    private static string Hash(ClipboardKind kind, byte[] content)
    {
        using var sha = SHA256.Create();
        sha.TransformBlock([(byte)kind], 0, 1, null, 0);
        sha.TransformFinalBlock(content, 0, content.Length);
        return Convert.ToHexString(sha.Hash!);
    }

    private void WritePayload(string file, byte[] bytes)
    {
        Directory.CreateDirectory(Folder);
        File.WriteAllBytes(System.IO.Path.Combine(Folder, file), bytes);
    }

    private void DeletePayload(ClipboardEntry entry)
    {
        if (entry.DataFile is null) return;
        try { File.Delete(System.IO.Path.Combine(Folder, entry.DataFile)); }
        catch (IOException) { }
        catch (UnauthorizedAccessException) { }
    }

    private void Load()
    {
        try
        {
            var index = System.IO.Path.Combine(Folder, IndexFile);
            if (File.Exists(index)) _entries = JsonSerializer.Deserialize<List<ClipboardEntry>>(File.ReadAllText(index), Options) ?? [];
        }
        catch (Exception ex) when (ex is JsonException or IOException or UnauthorizedAccessException)
        {
            _entries = [];
        }
        _entries = _entries.Where(e => e.DataFile is null ||
                                       (e.DataFile.IndexOfAny(System.IO.Path.GetInvalidFileNameChars()) < 0 &&
                                        File.Exists(System.IO.Path.Combine(Folder, e.DataFile))))
                           .OrderByDescending(e => e.CopiedAt).ToList();
    }

    private void Save()
    {
        Directory.CreateDirectory(Folder);
        AtomicFile.WriteAllText(System.IO.Path.Combine(Folder, IndexFile), JsonSerializer.Serialize(_entries, Options));
    }
}
