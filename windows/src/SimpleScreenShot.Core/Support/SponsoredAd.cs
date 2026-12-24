namespace SimpleScreenShot.Core;

/// <summary>
/// One sponsor message for the slim bar at the bottom of the main window. Ads are bundled with the app:
/// nothing is downloaded, nothing is personalised and clicks are not tracked; a click only opens the link.
/// To sell the slot and add a sponsor, see docs/SPONSORS.md (the Windows steps are in windows/README.md).
/// </summary>
/// <param name="Glyph">Segoe Fluent Icons glyph shown when there is no logo.</param>
/// <param name="Logo">Optional logo file in the app's Assets\Sponsors folder (PNG, about 32 x 32 px).</param>
public sealed record SponsoredAd(string Id, string Title, string Message, string Glyph, string Url, string Destination, string? Logo = null)
{
    /// <summary>Where "Report This Ad" goes.</summary>
    public string ReportUrl =>
        $"mailto:{SupportLinks.Email}?subject=Report%20ad%20%22{Uri.EscapeDataString(Id)}%22%20in%20SimpleScreenShot%20for%20Windows";

    public static readonly SponsoredAd BlueText = new(
        "bluetext", "BlueTEXT", "More simple, private apps from the makers of SimpleScreenShot.",
        "\uE734", "https://bluetext.in", "Opens bluetext.in");

    public static readonly SponsoredAd Advertise = new(
        "advertise", "Advertise here", "Reach Windows users who capture and share every day.",
        "\uE789", "mailto:admin@bluetext.in?subject=Advertising%20in%20SimpleScreenShot%20for%20Windows",
        "Email admin@bluetext.in");

    /// <summary>
    /// The ads, in rotation order. Edit this list to change the bar. "Advertise here" is left out of the
    /// Microsoft Store build, where it could look like placeholder content.
    /// </summary>
    public static IReadOnlyList<SponsoredAd> All(bool storeBuild) => storeBuild ? [BlueText] : [BlueText, Advertise];

    public const string AboutText =
        "Ads in SimpleScreenShot are chosen by the developer and are the same for everyone. No information about " +
        "you is used to pick them, nothing is downloaded, and the app doesn't track clicks. An advertiser's " +
        "website may count visits that come from the app.";
}

/// <summary>Rotates through the ads every 30 seconds, except while paused (pointer over the bar, info open).</summary>
public sealed class AdRotation
{
    private readonly IReadOnlyList<SponsoredAd> _ads;
    private int _index;

    public AdRotation(IReadOnlyList<SponsoredAd> ads)
    {
        _ads = ads;
    }

    public static readonly TimeSpan Interval = TimeSpan.FromSeconds(30);

    public SponsoredAd? Current => _ads.Count == 0 ? null : _ads[_index % _ads.Count];

    public bool IsPaused { get; set; }

    /// <summary>Moves to the next ad unless paused. Returns true if the ad changed.</summary>
    public bool Tick()
    {
        if (IsPaused || _ads.Count < 2) return false;
        _index = (_index + 1) % _ads.Count;
        return true;
    }
}

public static class SupportLinks
{
    public const string KoFi = "https://ko-fi.com/bluetextin";
    public const string Razorpay = "https://razorpay.me/@bluetext";
    public const string BlueTextSupport = "https://bluetextin.stck.me";
    public const string Upi = "Bluetext.in@UPI";
    public const string Website = "https://bluetext.in";
    public const string PrivacyPolicy = "https://bluetext.in/assets/nav/privacy";
    public const string GitHub = "https://github.com/bluetext-in/SimpleScreenShot";
    public const string Releases = "https://github.com/bluetext-in/SimpleScreenShot/releases/latest";
    public const string Email = "admin@bluetext.in";
}

/// <summary>Timestamped file names, matching the Mac app ("Screenshot_2026-12-24_21-08-05.png").</summary>
public static class FileNaming
{
    public static string Stem(DateTime time, FilenameFormat format) => "Screenshot_" + format switch
    {
        FilenameFormat.Compact => time.ToString("yyyyMMdd_HHmmss", System.Globalization.CultureInfo.InvariantCulture),
        FilenameFormat.DateOnly => time.ToString("yyyy-MM-dd", System.Globalization.CultureInfo.InvariantCulture),
        _ => time.ToString("yyyy-MM-dd_HH-mm-ss", System.Globalization.CultureInfo.InvariantCulture),
    };

    public static string Extension(ImageFormat format) => format == ImageFormat.Jpeg ? ".jpg" : ".png";

    /// <summary>A path in <paramref name="folder"/> that doesn't exist yet: "Screenshot_… (2).png" on a clash.</summary>
    public static string UniquePath(string folder, string stem, string extension)
    {
        var path = Path.Combine(folder, stem + extension);
        for (int n = 2; File.Exists(path); n++) path = Path.Combine(folder, $"{stem} ({n}){extension}");
        return path;
    }
}
