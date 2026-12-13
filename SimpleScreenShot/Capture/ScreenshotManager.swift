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
