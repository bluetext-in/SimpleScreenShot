using System.Text.Json;
using System.Text.Json.Serialization;

namespace SimpleScreenShot.Core;

public enum CaptureMode { Region, FullScreen, AllDisplays, Window }

/// <summary>What Return does in a region selection.</summary>
public enum RegionReturnBehavior { Copy, Edit, Save }

/// <summary>What happens after a window, full-screen or all-displays capture.</summary>
public enum AfterCaptureBehavior { Edit, Copy, Save }

public enum ImageFormat { Png, Jpeg }

public enum FilenameFormat { Timestamp, Compact, DateOnly }

/// <summary>Everything in Settings, stored as JSON in %LOCALAPPDATA%\BlueTEXT\SimpleScreenShot\settings.json.</summary>
public sealed class AppSettings
{
    public CaptureMode DefaultCaptureMode { get; set; } = CaptureMode.Region;
    public RegionReturnBehavior RegionReturn { get; set; } = RegionReturnBehavior.Copy;
    public AfterCaptureBehavior AfterCapture { get; set; } = AfterCaptureBehavior.Edit;
    public bool ShowSelectionDimensions { get; set; } = true;

    public string AnnotationColor { get; set; } = ArgbColor.Red.ToHex();
    public double AnnotationThickness { get; set; } = 4;
    public double AnnotationFontSize { get; set; } = 28;

    public ImageFormat ImageFormat { get; set; } = ImageFormat.Png;
    public double JpegQuality { get; set; } = 0.9;
    public FilenameFormat FilenameFormat { get; set; } = FilenameFormat.Timestamp;

    /// <summary>Folder for Save; null means Pictures\SimpleScreenShot.</summary>
    public string? SaveFolder { get; set; }

    public bool HistoryEnabled { get; set; } = true;
    public int HistoryLimit { get; set; } = 100;
    public bool ClipboardHistoryEnabled { get; set; } = true;

    public bool CheckForUpdates { get; set; } = true;
    public DateTimeOffset? LastUpdateCheck { get; set; }
    public bool LastUpdateCheckFailed { get; set; }
    public string? LatestKnownVersion { get; set; }
    public string? LatestReleaseUrl { get; set; }

    /// <summary>The welcome guide was finished; clipboard history records only after this.</summary>
    public bool OnboardingCompleted { get; set; }

    /// <summary>Shortcut text per action ("Ctrl+Shift+1"); an empty string means no shortcut.</summary>
    public Dictionary<HotkeyAction, string> Hotkeys { get; set; } = HotkeyActions.Defaults();

    public AnnotationDefaults AnnotationDefaults =>
        new(ArgbColor.ParseHexOrDefault(AnnotationColor, ArgbColor.Red), AnnotationThickness, AnnotationFontSize);

    public Hotkey? HotkeyFor(HotkeyAction action) =>
        Hotkeys.TryGetValue(action, out var text) && Hotkey.TryParse(text, out var hotkey) ? hotkey : null;

    /// <summary>Puts out-of-range values (from an edited or old file) back in range.</summary>
    public void Normalize()
    {
        // Enums can arrive as out-of-range numbers from an edited file.
        if (!Enum.IsDefined(DefaultCaptureMode)) DefaultCaptureMode = CaptureMode.Region;
        if (!Enum.IsDefined(RegionReturn)) RegionReturn = RegionReturnBehavior.Copy;
        if (!Enum.IsDefined(AfterCapture)) AfterCapture = AfterCaptureBehavior.Edit;
        if (!Enum.IsDefined(ImageFormat)) ImageFormat = ImageFormat.Png;
        if (!Enum.IsDefined(FilenameFormat)) FilenameFormat = FilenameFormat.Timestamp;
        AnnotationThickness = Clamp(AnnotationThickness, AnnotationDocument.MinThickness, AnnotationDocument.MaxThickness, 4);
        AnnotationFontSize = Clamp(AnnotationFontSize, AnnotationDocument.MinFontSize, AnnotationDocument.MaxFontSize, 28);
        JpegQuality = Clamp(JpegQuality, 0.1, 1, 0.9);
        HistoryLimit = Math.Clamp(HistoryLimit, 1, 1000);
        if (!ArgbColor.TryParseHex(AnnotationColor, out _)) AnnotationColor = ArgbColor.Red.ToHex();
        Hotkeys ??= HotkeyActions.Defaults();
        foreach (var key in Hotkeys.Keys.Where(k => !Enum.IsDefined(k)).ToList()) Hotkeys.Remove(key);
        foreach (var action in HotkeyActions.All)
            if (!Hotkeys.ContainsKey(action) || Hotkeys[action] is null) Hotkeys[action] = HotkeyActions.Defaults()[action];
        if (SaveFolder is not null && string.IsNullOrWhiteSpace(SaveFolder)) SaveFolder = null;
    }

    private static double Clamp(double value, double min, double max, double fallback) =>
        double.IsFinite(value) ? Math.Clamp(value, min, max) : fallback;
}

/// <summary>Loads and saves <see cref="AppSettings"/>. A missing or damaged file gives the defaults.</summary>
public sealed class SettingsStore
{
    private static readonly JsonSerializerOptions Options = new()
    {
        WriteIndented = true,
        Converters = { new JsonStringEnumConverter() },
    };

    public SettingsStore(string path)
    {
        Path = path;
    }

    public string Path { get; }

    /// <summary>Why the last load fell back to defaults, if it did.</summary>
    public string? LoadProblem { get; private set; }

    public AppSettings Load()
    {
        LoadProblem = null;
        AppSettings? settings = null;
        try
        {
            if (File.Exists(Path)) settings = JsonSerializer.Deserialize<AppSettings>(File.ReadAllText(Path), Options);
        }
        catch (Exception ex) when (ex is JsonException or IOException or UnauthorizedAccessException or NotSupportedException)
        {
            LoadProblem = $"Settings could not be read and were reset ({ex.Message}).";
        }
        settings ??= new AppSettings();
        settings.Normalize();
        return settings;
    }

    public void Save(AppSettings settings)
    {
        var folder = System.IO.Path.GetDirectoryName(Path);
        if (!string.IsNullOrEmpty(folder)) Directory.CreateDirectory(folder);
        AtomicFile.WriteAllText(Path, JsonSerializer.Serialize(settings, Options));
    }
}

/// <summary>Writes a file through a temporary file, so a crash never leaves it half written.</summary>
public static class AtomicFile
{
    public static void WriteAllText(string path, string contents)
    {
        var temp = path + ".tmp";
        File.WriteAllText(temp, contents);
        File.Move(temp, path, overwrite: true);
    }

    public static void WriteAllBytes(string path, byte[] contents)
    {
        var temp = path + ".tmp";
        File.WriteAllBytes(temp, contents);
        File.Move(temp, path, overwrite: true);
    }
}
