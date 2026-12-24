import AppKit
import ScreenCaptureKit

/// Low-level ScreenCaptureKit wrapper. Produces native-resolution (Retina-correct) CGImages.
@MainActor
final class ScreenCaptureService {
    private var ownBundleID: String? { Bundle.main.bundleIdentifier }

    func shareableContent() async throws -> SCShareableContent {
        guard PermissionManager.hasScreenRecordingPermission else {
            throw CaptureError.permissionDenied
        }
        do {
            return try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            throw CaptureError.captureFailed(error.localizedDescription)
        }
    }

    /// Connected displays, ordered left to right (then top to bottom) as arranged in System Settings.
    /// Identical monitors get a number so they can be told apart. Displays without an `NSScreen`
    /// (which every capture path needs) are left out, because they could never be captured.
    func displayOptions() async throws -> [DisplayOption] {
        let content = try await shareableContent()
        let screens = content.displays
            .compactMap { display in NSScreen.screen(for: display.displayID).map { (id: display.displayID, screen: $0) } }
            .sorted { a, b in
                let fa = CGDisplayBounds(a.id), fb = CGDisplayBounds(b.id)
                return fa.minX != fb.minX ? fa.minX < fb.minX : fa.minY < fb.minY
            }
        let names = screens.map(\.screen.localizedName)
        var seen: [String: Int] = [:]
        return zip(screens, names).map { item, name in
            let duplicates = names.filter { $0 == name }.count
            seen[name, default: 0] += 1
            let frame = item.screen.frame
            let scale = item.screen.backingScaleFactor
            return DisplayOption(id: item.id,
                                 name: duplicates > 1 ? "\(name) (\(seen[name]!))" : name,
                                 frame: frame,
                                 pixelSize: CGSize(width: frame.width * scale, height: frame.height * scale))
        }
    }

    func windowOptions() async throws -> [WindowOption] {
        let content = try await shareableContent()
        return content.windows
            .filter { window in
                window.windowLayer == 0
                    && window.isOnScreen
                    && window.frame.width > 0
                    && window.frame.height > 0
                    && window.owningApplication?.bundleIdentifier != ownBundleID
            }
            .map { window in
                let app = window.owningApplication?.applicationName ?? "Unknown App"
                let rawTitle = window.title ?? ""
                let title = rawTitle.isEmpty ? "Untitled" : rawTitle
                return WindowOption(id: window.windowID, title: "\(app) — \(title)", appName: app,
                                    windowTitle: title, processID: window.owningApplication?.processID ?? 0)
            }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    /// A filter for `display` without this app, so the app never appears in its screenshots. Excluding the
    /// app (rather than the windows listed now) also covers windows it opens or orders in later, like the
    /// region overlay.
    private func filterExcludingThisApp(_ display: SCDisplay, content: SCShareableContent) -> SCContentFilter {
        let ownProcess = ProcessInfo.processInfo.processIdentifier
        if let app = content.applications.first(where: { $0.processID == ownProcess }) {
            return SCContentFilter(display: display, excludingApplications: [app], exceptingWindows: [])
        }
        let ownWindows = content.windows.filter { $0.owningApplication?.bundleIdentifier == ownBundleID }
        return SCContentFilter(display: display, excludingWindows: ownWindows)
    }

    func captureDisplay(id: CGDirectDisplayID) async throws -> CGImage {
        let content = try await shareableContent()
        guard let display = content.displays.first(where: { $0.displayID == id }),
              let screen = NSScreen.screen(for: id) else {
            throw CaptureError.displayNotFound
        }
        let filter = filterExcludingThisApp(display, content: content)
        let scale = screen.backingScaleFactor
        let config = makeConfiguration(
            width: Int(screen.frame.width * scale),
            height: Int(screen.frame.height * scale)
        )
        return try await capture(filter: filter, configuration: config)
    }

    /// One display's image, with the frame and scale its capture was sized from.
    struct DisplayCapture {
        let image: CGImage
        /// Frame in global AppKit coordinates (points, bottom-left origin) when the capture was set up.
        let frame: CGRect
        let scale: CGFloat
        let name: String
    }

    /// Captures several displays from one content query. All captures start before any is awaited,
    /// so the displays are taken at (nearly) the same moment. Results are returned in `ids` order and
    /// carry the frames the images were sized from, so stitching never mixes in a later arrangement.
    func captureDisplays(ids: [CGDirectDisplayID]) async throws -> [DisplayCapture] {
        let content = try await shareableContent()
        var requests: [(filter: SCContentFilter, configuration: SCStreamConfiguration,
                        frame: CGRect, scale: CGFloat, name: String)] = []
        for id in ids {
            guard let display = content.displays.first(where: { $0.displayID == id }),
                  let screen = NSScreen.screen(for: id) else {
                throw CaptureError.displayNotFound
            }
            let frame = screen.frame
            let scale = screen.backingScaleFactor
            requests.append((filterExcludingThisApp(display, content: content),
                             makeConfiguration(width: Int(frame.width * scale), height: Int(frame.height * scale)),
                             frame, scale, screen.localizedName))
        }
        let tasks = requests.map { request in
            Task { try await self.capture(filter: request.filter, configuration: request.configuration) }
        }
        var captures: [DisplayCapture] = []
        do {
            for (task, request) in zip(tasks, requests) {
                captures.append(DisplayCapture(image: try await task.value, frame: request.frame,
                                               scale: request.scale, name: request.name))
            }
        } catch {
            tasks.forEach { $0.cancel() }
            throw error
        }
        return captures
    }

    /// The front window of an app: its first normal (layer 0), visible window in the window server's
    /// front-to-back order. `title` is "App — Window title", like `WindowOption.title`.
    func frontWindow(ofProcess processID: pid_t) -> (id: CGWindowID, title: String)? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String: Any]] else { return nil }
        for info in list {
            guard let owner = info[kCGWindowOwnerPID as String] as? Int, owner == Int(processID),
                  let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                  let number = info[kCGWindowNumber as String] as? Int,
                  let id = CGWindowID(exactly: number),
                  let boundsInfo = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsInfo as CFDictionary),
                  bounds.width >= 40, bounds.height >= 40 else { continue }
            if let alpha = info[kCGWindowAlpha as String] as? Double, alpha <= 0 { continue }
            let app = info[kCGWindowOwnerName as String] as? String ?? "Unknown App"
            let name = info[kCGWindowName as String] as? String ?? ""
            return (id, "\(app) — \(name.isEmpty ? "Untitled" : name)")
        }
        return nil
    }

    func captureWindow(id: CGWindowID) async throws -> CGImage {
        let content = try await shareableContent()
        guard let window = content.windows.first(where: { $0.windowID == id }) else {
            throw CaptureError.windowNotFound
        }
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let scale = backingScale(at: CGPoint(x: window.frame.midX, y: window.frame.midY))
        let config = makeConfiguration(
            width: Int(window.frame.width * scale),
            height: Int(window.frame.height * scale)
        )
        config.ignoreShadowsSingleWindow = true
        return try await capture(filter: filter, configuration: config)
    }

    // MARK: - Helpers

    private func makeConfiguration(width: Int, height: Int) -> SCStreamConfiguration {
        let config = SCStreamConfiguration()
        config.width = max(width, 1)
        config.height = max(height, 1)
        config.showsCursor = false
        config.colorSpaceName = CGColorSpace.sRGB
        return config
    }

    private func capture(filter: SCContentFilter, configuration: SCStreamConfiguration) async throws -> CGImage {
        do {
            return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        } catch {
            throw CaptureError.captureFailed(error.localizedDescription)
        }
    }

    /// Backing scale of the screen containing a point given in global CoreGraphics (top-left) coordinates.
    private func backingScale(at point: CGPoint) -> CGFloat {
        let screen = NSScreen.screens.first { screen in
            guard let id = screen.displayID else { return false }
            return CGDisplayBounds(id).contains(point)
        }
        return screen?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
    }
}
