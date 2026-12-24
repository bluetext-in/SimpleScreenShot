import AppKit
import CoreGraphics

/// Handles Screen Recording permission checks.
/// The system prompt is requested at most once per install to avoid repeated dialogs.
enum PermissionManager {
    private static let requestedKey = "screenRecordingPermissionRequested"

    static var hasScreenRecordingPermission: Bool {
        CGPreflightScreenCaptureAccess()
    }

    /// Whether the app has asked before. macOS shows its prompt only the first time, so after that the
    /// switch has to be turned on in System Settings.
    static var hasRequestedPermission: Bool {
        UserDefaults.standard.bool(forKey: requestedKey)
    }

    /// Shows the system permission prompt only if it has never been shown before.
    /// Returns `true` if permission is already granted.
    @discardableResult
    static func requestScreenRecordingPermissionIfNeeded() -> Bool {
        if CGPreflightScreenCaptureAccess() { return true }
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: requestedKey) else { return false }
        defaults.set(true, forKey: requestedKey)
        return CGRequestScreenCaptureAccess()
    }

    @discardableResult
    static func openScreenRecordingSettings() -> Bool {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") else {
            return false
        }
        return NSWorkspace.shared.open(url)
    }
}
