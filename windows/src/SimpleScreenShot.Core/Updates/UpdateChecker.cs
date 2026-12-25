using System.Globalization;
using System.Net.Http.Headers;
using System.Text.Json;

namespace SimpleScreenShot.Core;

public sealed record ReleaseInfo(string Version, string Url, bool HasWindowsAsset);

public sealed record UpdateCheckResult(bool Succeeded, ReleaseInfo? Latest, bool UpdateAvailable, string? Error);

/// <summary>
/// The optional update check, the app's only network use. It asks GitHub for the latest release's version
/// number about once a day (hourly while GitHub can't be reached), sends nothing about the user, and
/// downloads nothing: it only offers a link to the release page. Releases are shared with the Mac app, so
/// one counts only if it has a Windows download attached.
/// </summary>
public sealed class UpdateChecker
{
    public static readonly Uri LatestReleaseApi = new("https://api.github.com/repos/bluetext-in/SimpleScreenShot/releases/latest");
    public const string LatestReleasePage = "https://github.com/bluetext-in/SimpleScreenShot/releases/latest";

    private readonly HttpClient _http;
    private readonly string _currentVersion;

    public UpdateChecker(HttpClient http, string currentVersion)
    {
        _http = http;
        _currentVersion = currentVersion;
    }

    public static bool IsDue(DateTimeOffset? lastCheck, bool lastFailed, DateTimeOffset now)
    {
        if (lastCheck is not { } last) return true;
        var interval = lastFailed ? TimeSpan.FromHours(1) : TimeSpan.FromHours(24);
        return now - last >= interval || last > now;
    }

    public async Task<UpdateCheckResult> CheckAsync(CancellationToken cancellationToken = default)
    {
        try
        {
            using var request = new HttpRequestMessage(HttpMethod.Get, LatestReleaseApi);
            // A generic client name: nothing that identifies the user or the PC.
            request.Headers.UserAgent.Add(new ProductInfoHeaderValue("SimpleScreenShot-Windows", _currentVersion));
            request.Headers.Accept.Add(new MediaTypeWithQualityHeaderValue("application/vnd.github+json"));
            using var response = await _http.SendAsync(request, cancellationToken).ConfigureAwait(false);
            if (!response.IsSuccessStatusCode)
                return new UpdateCheckResult(false, null, false, $"GitHub answered {(int)response.StatusCode}.");
            var json = await response.Content.ReadAsStringAsync(cancellationToken).ConfigureAwait(false);
            var release = ParseRelease(json);
            if (release is null) return new UpdateCheckResult(false, null, false, "GitHub's answer had no version number.");
            bool newer = release.HasWindowsAsset && VersionComparer.IsNewer(release.Version, _currentVersion);
            return new UpdateCheckResult(true, release, newer, null);
        }
        catch (Exception ex) when (ex is HttpRequestException or TaskCanceledException or IOException)
        {
            return new UpdateCheckResult(false, null, false, ex.Message);
        }
    }

    /// <summary>Reads tag_name, html_url and asset names from GitHub's "latest release" JSON.</summary>
    public static ReleaseInfo? ParseRelease(string json)
    {
        try
        {
            using var document = JsonDocument.Parse(json);
            var root = document.RootElement;
            if (!root.TryGetProperty("tag_name", out var tag) || tag.ValueKind != JsonValueKind.String) return null;
            var version = tag.GetString()!.Trim();
            if (version.Length == 0) return null;
            var url = root.TryGetProperty("html_url", out var html) && html.ValueKind == JsonValueKind.String
                ? html.GetString()! : LatestReleasePage;
            bool windows = false;
            if (root.TryGetProperty("assets", out var assets) && assets.ValueKind == JsonValueKind.Array)
            {
                foreach (var asset in assets.EnumerateArray())
                {
                    if (asset.TryGetProperty("name", out var name) && name.ValueKind == JsonValueKind.String &&
                        IsWindowsAsset(name.GetString()!))
                    {
                        windows = true;
                        break;
                    }
                }
            }
            return new ReleaseInfo(version.TrimStart('v', 'V'), url, windows);
        }
        catch (JsonException)
        {
            return null;
        }
    }

    public static bool IsWindowsAsset(string name)
    {
        var lower = name.ToLowerInvariant();
        return lower.Contains("windows") || lower.EndsWith(".msi") || lower.EndsWith(".msix") ||
               lower.EndsWith(".msixbundle") || lower.EndsWith("-setup.exe");
    }
}

/// <summary>Compares dotted version numbers like 1.2.0 and v1.10.</summary>
public static class VersionComparer
{
    public static bool IsNewer(string remote, string local) => Compare(remote, local) > 0;

    public static int Compare(string a, string b)
    {
        var x = Parts(a);
        var y = Parts(b);
        for (int i = 0; i < Math.Max(x.Count, y.Count); i++)
        {
            int left = i < x.Count ? x[i] : 0, right = i < y.Count ? y[i] : 0;
            if (left != right) return left.CompareTo(right);
        }
        return 0;
    }

    private static List<int> Parts(string version)
    {
        var text = version.Trim().TrimStart('v', 'V');
        int cut = text.IndexOfAny(['-', '+', ' ']);
        if (cut >= 0) text = text[..cut];
        return text.Split('.').Select(part =>
        {
            var digits = new string(part.TakeWhile(char.IsAsciiDigit).ToArray());
            return int.TryParse(digits, NumberStyles.None, CultureInfo.InvariantCulture, out int value) ? value : 0;
        }).ToList();
    }
}
