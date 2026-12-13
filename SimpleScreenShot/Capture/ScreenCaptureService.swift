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

    func displayOptions() async throws -> [DisplayOption] {
        let content = try await shareableContent()
        return content.displays.map { display in
            DisplayOption(
                id: display.displayID,
                name: NSScreen.screen(for: display.displayID)?.localizedName ?? "Display \(display.displayID)"
            )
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
                return WindowOption(id: window.windowID, title: "\(app) — \(title)")
            }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    func captureDisplay(id: CGDirectDisplayID) async throws -> CGImage {
        let content = try await shareableContent()
        guard let display = content.displays.first(where: { $0.displayID == id }),
              let screen = NSScreen.screen(for: id) else {
            throw CaptureError.displayNotFound
        }
        // Exclude this app's own windows so the app never appears in its screenshots.
        let ownWindows = content.windows.filter { $0.owningApplication?.bundleIdentifier == ownBundleID }
        let filter = SCContentFilter(display: display, excludingWindows: ownWindows)
        let scale = screen.backingScaleFactor
        let config = makeConfiguration(
            width: Int(screen.frame.width * scale),
            height: Int(screen.frame.height * scale)
        )
        return try await capture(filter: filter, configuration: config)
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
