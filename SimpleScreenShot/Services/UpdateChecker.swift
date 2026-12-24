import Foundation
import Observation

/// A published release that is newer than the running app.
struct ReleaseInfo: Equatable {
    let version: String
    let url: URL
}

enum VersionComparison {
    /// Numeric dotted-version comparison. A leading "v" and any "-suffix" are ignored.
    static func isNewer(_ remote: String, than local: String) -> Bool {
        let r = components(remote), l = components(local)
        for i in 0..<max(r.count, l.count) {
            let a = i < r.count ? r[i] : 0
            let b = i < l.count ? l[i] : 0
            if a != b { return a > b }
        }
        return false
    }

    private static func components(_ version: String) -> [Int] {
        var text = version.trimmingCharacters(in: .whitespaces)
        if text.lowercased().hasPrefix("v") { text.removeFirst() }
        if let dash = text.firstIndex(of: "-") { text = String(text[..<dash]) }
        return text.split(separator: ".").map { Int($0.prefix(while: \.isNumber)) ?? 0 }
    }
}

/// Checks GitHub for a newer release. Notify-only: nothing is downloaded or installed.
/// The only data sent is an ordinary HTTPS request to api.github.com (falling back to the
/// github.com releases page if that fails); no screenshots, clipboard content or identifiers
/// are included.
@Observable
final class UpdateChecker {
    static let defaultsKey = "checkForUpdates"
    static let lastCheckKey = "lastUpdateCheck"
    static let latestReleaseURL = URL(string: "https://api.github.com/repos/bluetext-in/SimpleScreenShot/releases/latest")!
    static let latestReleasePageURL = URL(string: "https://github.com/bluetext-in/SimpleScreenShot/releases/latest")!
    private static let interval: TimeInterval = 24 * 60 * 60

    var availableUpdate: ReleaseInfo?
    var statusMessage: String?
    var isChecking = false
    private var loop: Task<Void, Never>?

    static var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    }

    private var automaticEnabled: Bool {
        UserDefaults.standard.object(forKey: Self.defaultsKey) as? Bool ?? true
    }

    /// Checks shortly after launch, then re-evaluates hourly; a check runs at most once a day.
    func startAutomaticChecks() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                if self.automaticEnabled, self.isDue { await self.check(manual: false) }
                try? await Task.sleep(for: .seconds(3600))
            }
        }
    }

    private var isDue: Bool {
        let last = UserDefaults.standard.object(forKey: Self.lastCheckKey) as? Date
        return last.map { Date().timeIntervalSince($0) >= Self.interval } ?? true
    }

    func check(manual: Bool) async {
        guard !isChecking else { return }
        isChecking = true
        defer { isChecking = false }
        if manual { statusMessage = "Checking…" }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        let session = URLSession(configuration: configuration)
        let userAgent = "SimpleScreenShot/\(Self.currentVersion)"

        var failure = "no response"
        var found: ReleaseInfo?

        // 1. GitHub's API.
        var api = URLRequest(url: Self.latestReleaseURL)
        api.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        api.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await session.data(for: api)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 200, let release = Self.parse(data) {
                found = release
            } else {
                failure = "GitHub API returned HTTP \(status)"
            }
        } catch {
            failure = error.localizedDescription
        }

        // 2. Fallback with no API or JSON: /releases/latest redirects to the newest tag page.
        if found == nil {
            var page = URLRequest(url: Self.latestReleasePageURL)
            page.setValue(userAgent, forHTTPHeaderField: "User-Agent")
            do {
                let (_, response) = try await session.data(for: page)
                if (response as? HTTPURLResponse)?.statusCode == 200,
                   let final = response.url, let release = Self.release(fromTagPage: final) {
                    found = release
                } else {
                    failure += "; release page returned HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0)"
                }
            } catch {
                failure += "; \(error.localizedDescription)"
            }
        }

        guard let release = found else {
            // Offline or blocked: stay silent for background checks.
            if manual { statusMessage = "Could not check for updates (\(failure))." }
            return
        }
        UserDefaults.standard.set(Date(), forKey: Self.lastCheckKey)
        if VersionComparison.isNewer(release.version, than: Self.currentVersion) {
            availableUpdate = release
            statusMessage = "Version \(release.version) is available."
        } else {
            availableUpdate = nil
            if manual { statusMessage = "You're up to date (version \(Self.currentVersion))." }
        }
    }

    /// Reads the version from a `https://github.com/<owner>/<repo>/releases/tag/<tag>` URL.
    static func release(fromTagPage url: URL) -> ReleaseInfo? {
        guard url.scheme == "https", url.host == "github.com",
              url.pathComponents.contains("tag"), var version = url.pathComponents.last else { return nil }
        if version.lowercased().hasPrefix("v") { version.removeFirst() }
        guard version.first?.isNumber == true else { return nil }
        return ReleaseInfo(version: version, url: url)
    }

    /// Extracts the release from GitHub's JSON. Only github.com release pages are accepted.
    static func parse(_ data: Data) -> ReleaseInfo? {
        struct Payload: Decodable { let tag_name: String; let html_url: String }
        guard let payload = try? JSONDecoder().decode(Payload.self, from: data),
              let url = URL(string: payload.html_url),
              url.scheme == "https", url.host == "github.com" else { return nil }
        var version = payload.tag_name
        if version.lowercased().hasPrefix("v") { version.removeFirst() }
        return ReleaseInfo(version: version, url: url)
    }
}
