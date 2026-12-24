using System.Globalization;

namespace SimpleScreenShot.Core;

/// <summary>An sRGB color with straight (not premultiplied) alpha.</summary>
public readonly record struct ArgbColor(byte A, byte R, byte G, byte B)
{
    public static ArgbColor FromRgb(byte r, byte g, byte b) => new(255, r, g, b);

    // The Mac app's annotation swatches (Apple system colors), in the same order.
    public static readonly ArgbColor Red = FromRgb(255, 59, 48);
    public static readonly ArgbColor Orange = FromRgb(255, 149, 0);
    public static readonly ArgbColor Yellow = FromRgb(255, 204, 0);
    public static readonly ArgbColor Green = FromRgb(52, 199, 89);
    public static readonly ArgbColor Blue = FromRgb(0, 122, 255);
    public static readonly ArgbColor Black = FromRgb(0, 0, 0);
    public static readonly ArgbColor White = FromRgb(255, 255, 255);
    public static readonly ArgbColor Transparent = new(0, 0, 0, 0);

    /// <summary>Selection border color of the region overlay (the Mac default, 0.1/0.5/1.0).</summary>
    public static readonly ArgbColor SelectionBlue = FromRgb(26, 128, 255);

    public static IReadOnlyList<(string Name, ArgbColor Color)> Swatches { get; } =
    [
        ("Red", Red), ("Orange", Orange), ("Yellow", Yellow), ("Green", Green),
        ("Blue", Blue), ("Black", Black), ("White", White),
    ];

    public ArgbColor WithAlpha(double alpha) =>
        new((byte)Math.Clamp(Math.Round(alpha * 255, MidpointRounding.AwayFromZero), 0, 255), R, G, B);

    public string ToHex() => $"#{R:X2}{G:X2}{B:X2}";

    public static bool TryParseHex(string? text, out ArgbColor color)
    {
        color = default;
        if (string.IsNullOrWhiteSpace(text)) return false;
        var hex = text.Trim().TrimStart('#');
        if (hex.Length == 6 &&
            uint.TryParse(hex, NumberStyles.HexNumber, CultureInfo.InvariantCulture, out var rgb))
        {
            color = FromRgb((byte)(rgb >> 16), (byte)(rgb >> 8), (byte)rgb);
            return true;
        }
        if (hex.Length == 8 &&
            uint.TryParse(hex, NumberStyles.HexNumber, CultureInfo.InvariantCulture, out var argb))
        {
            color = new ArgbColor((byte)(argb >> 24), (byte)(argb >> 16), (byte)(argb >> 8), (byte)argb);
            return true;
        }
        return false;
    }

    public static ArgbColor ParseHexOrDefault(string? text, ArgbColor fallback) =>
        TryParseHex(text, out var color) ? color : fallback;
}
