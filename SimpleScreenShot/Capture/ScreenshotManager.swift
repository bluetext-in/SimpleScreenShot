import AppKit

/// Coordinates capture requests: permission checks, target lookup, and result creation.
@MainActor
final class ScreenshotManager {
    private let service = ScreenCaptureService()
    private let overlay = CaptureOverlayController()

    func displayOptions() async throws -> [DisplayOption] {
        try await service.displayOptions()
    }

    func windowOptions() async throws -> [WindowOption] {
        try await service.windowOptions()
    }

    /// Captures the display currently containing the mouse cursor.
    func captureFullScreen() async throws -> CapturedScreenshot {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        guard let id = screen?.displayID else { throw CaptureError.noDisplays }
        let name = screen?.localizedName ?? "Full Screen"
        return try await captureDisplay(id: id, name: name)
    }

    func captureDisplay(id: CGDirectDisplayID, name: String) async throws -> CapturedScreenshot {
        try ensurePermission()
        let image = try await service.captureDisplay(id: id)
        return CapturedScreenshot(image: image, source: name, capturedAt: Date())
    }

    /// Captures every connected display at once, as one image (like ⇧⌘3, but in a single file).
    func captureAllDisplays() async throws -> CapturedScreenshot {
        let ids = NSScreen.screens.compactMap(\.displayID)
        return try await captureDisplays(ids: ids, name: ids.count > 1 ? "All Displays" : nil)
    }

    /// Captures the given displays at the same moment. One display gives its own image; several are
    /// stitched into one image that keeps their real arrangement. `name` overrides the source label.
    func captureDisplays(ids: [CGDirectDisplayID], name: String? = nil) async throws -> CapturedScreenshot {
        try ensurePermission()
        guard !ids.isEmpty else { throw CaptureError.noDisplays }
        let captures = try await service.captureDisplays(ids: ids)
        guard captures.count == ids.count, let first = captures.first else { throw CaptureError.displayNotFound }
        if captures.count == 1 {
            return CapturedScreenshot(image: first.image, source: name ?? first.name, capturedAt: Date())
        }
        // Lay the images out with the frames they were sized from, so a display change during the
        // capture cannot stretch an image into a different shape.
        let scale = captures.map(\.scale).max() ?? 2
        guard let layout = CaptureGeometry.stitchedLayout(frames: captures.map(\.frame), scale: scale),
              let combined = CaptureGeometry.stitch(captures.map(\.image), layout: layout) else {
            throw CaptureError.captureFailed("The combined image could not be created.")
        }
        return CapturedScreenshot(image: combined, source: name ?? "\(captures.count) Displays", capturedAt: Date())
    }

    /// The front window of an app, for the window shortcut. See `ScreenCaptureService.frontWindow`.
    func frontWindow(ofProcess processID: pid_t) -> (id: CGWindowID, title: String)? {
        service.frontWindow(ofProcess: processID)
    }

    func captureWindow(id: CGWindowID, title: String) async throws -> CapturedScreenshot {
        try ensurePermission()
        let image = try await service.captureWindow(id: id)
        return CapturedScreenshot(image: image, source: title, capturedAt: Date())
    }

    func captureRegion() async throws -> CaptureResult {
        try ensurePermission()
        var snapshots: [CaptureOverlayController.DisplaySnapshot] = []
        for screen in NSScreen.screens {
            guard let id = screen.displayID else { continue }
            let image = try await service.captureDisplay(id: id)
            snapshots.append(.init(screen: screen, image: image))
        }
        guard !snapshots.isEmpty else { throw CaptureError.noDisplays }
        let selection: CaptureOverlayController.Selection
        switch await overlay.select(from: snapshots) {
        case .selected(let result):
            selection = result
        case .cancelled:
            throw CaptureError.cancelled
        case .displaysChanged:
            throw CaptureError.displayNotFound
        }
        if let document = selection.document {
            return CaptureResult(screenshot: document.screenshot, document: document)
        }
        let rect = selection.rect
        let image = selection.snapshot.image
        let screenSize = selection.snapshot.screen.frame.size
        guard let pixelRect = CaptureGeometry.pixelRect(
            selection: rect, screenSize: screenSize,
            imageSize: CGSize(width: image.width, height: image.height)
        ),
              let cropped = image.cropping(to: pixelRect) else {
            throw CaptureError.invalidSelection
        }
        let screenshot = CapturedScreenshot(image: cropped, source: "Selected Region", capturedAt: Date())
        return CaptureResult(screenshot: screenshot)
    }

    private func ensurePermission() throws {
        guard PermissionManager.hasScreenRecordingPermission else {
            PermissionManager.requestScreenRecordingPermissionIfNeeded()
            throw CaptureError.permissionDenied
        }
    }
}
