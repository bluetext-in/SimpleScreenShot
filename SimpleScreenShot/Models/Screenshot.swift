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

/// What Return does in a region selection (Settings › Capture): "copy" (the default), "edit" or "save".
/// Copying is the default because the annotations were already made in the selection itself.
enum RegionReturnBehavior {
    static let key = "regionCaptureBehavior"
    static var current: String { UserDefaults.standard.string(forKey: key) ?? "copy" }
}

struct CaptureResult {
    let screenshot: CapturedScreenshot
    var document: AnnotationDocument?
}

struct DisplayOption: Identifiable, Hashable {
    let id: CGDirectDisplayID
    let name: String
    /// Frame in global AppKit coordinates (points, bottom-left origin), so arrangement changes
    /// in System Settings › Displays are noticed.
    var frame: CGRect = .zero
    /// Native size in pixels.
    var pixelSize: CGSize = .zero

    static func == (lhs: DisplayOption, rhs: DisplayOption) -> Bool {
        lhs.id == rhs.id && lhs.name == rhs.name && lhs.frame == rhs.frame && lhs.pixelSize == rhs.pixelSize
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

struct WindowOption: Identifiable, Hashable {
    let id: CGWindowID
    /// "App — Window title", used in menus and as the capture's source name.
    let title: String
    var appName: String = ""
    var windowTitle: String = ""
    /// Owning process, used to show the app's icon. 0 when unknown.
    var processID: pid_t = 0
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
            return "A display was disconnected or the display arrangement changed. Try again."
        case .windowNotFound:
            return "The selected window is no longer available. Refresh the window list and try again."
        case .captureFailed(let reason):
            return "Screenshot capture failed: \(reason)"
        }
    }
}
