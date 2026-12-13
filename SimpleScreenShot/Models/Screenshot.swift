import AppKit

/// An in-memory capture result. Pixel data is held only while the screenshot is open.
struct CapturedScreenshot: Identifiable {
    let id = UUID()
    let image: CGImage
    let source: String
    let capturedAt: Date

    var pixelWidth: Int { image.width }
    var pixelHeight: Int { image.height }

    var nsImage: NSImage {
        NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }
}

struct CaptureResult {
    let screenshot: CapturedScreenshot
    var document: AnnotationDocument?
}

struct DisplayOption: Identifiable, Hashable {
    let id: CGDirectDisplayID
    let name: String
}

struct WindowOption: Identifiable, Hashable {
    let id: CGWindowID
    let title: String
}

enum CaptureError: LocalizedError {
    case permissionDenied
    case cancelled
    case invalidSelection
    case noDisplays
    case displayNotFound
    case windowNotFound
    case captureFailed(String)

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "Screen Recording permission is required. Enable SimpleScreenShot in System Settings › Privacy & Security › Screen & System Audio Recording, then quit and reopen the app."
        case .cancelled:
            return "Screenshot cancelled."
        case .invalidSelection:
            return "The selected area could not be captured. Please try again."
        case .noDisplays:
            return "No displays were found."
        case .displayNotFound:
            return "The selected display is no longer connected. Refresh the display list and try again."
        case .windowNotFound:
            return "The selected window is no longer available. Refresh the window list and try again."
        case .captureFailed(let reason):
            return "Screenshot capture failed: \(reason)"
        }
    }
}
