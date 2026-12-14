import SwiftUI
import Observation

/// Shared observable state for the main window (and later the menu bar and editor).
@Observable
final class AppState {
    static let shared = AppState()
    let screenshotManager = ScreenshotManager()
    let history = ScreenshotHistoryService()
    let clipboardHistory = ClipboardHistoryService()
    let shortcuts = ShortcutManager()
    #if !APPSTORE
    let updates = UpdateChecker()
    #endif
    var openMainWindow: (() -> Void)?
    var openClipboardHistory: (() -> Void)?
    private var pendingIntentAction: ShortcutAction?

    var hasScreenPermission = PermissionManager.hasScreenRecordingPermission
    var displays: [DisplayOption] = []
    var windows: [WindowOption] = []
    var selectedDisplayID: CGDirectDisplayID?
    var selectedWindowID: CGWindowID?
    var lastCapture: CapturedScreenshot?
    var editor: AnnotationDocument?
    var lastEditor: AnnotationDocument?
    var statusMessage: String?
    var errorMessage: String?
    var isCapturing = false

    init() {
        shortcuts.onAction = { [weak self] action in
            guard let self else { return }
            if action == .clipboardHistory {
                self.openClipboardHistory?()
                NSApplication.shared.activate(ignoringOtherApps: true)
                return
            }
            self.openMainWindow?()
            NSApplication.shared.activate(ignoringOtherApps: true)
            self.hasScreenPermission = PermissionManager.hasScreenRecordingPermission
            guard self.hasScreenPermission else {
                self.errorMessage = CaptureError.permissionDenied.localizedDescription
                return
            }
            switch action {
            case .region: self.captureRegion()
            case .fullScreen: self.captureFullScreen()
            case .window: self.captureSelectedWindow()
            case .fullScreenToClipboard: self.captureFullScreenToClipboard()
            case .clipboardHistory: break
            }
        }
    }

    func requestIntentAction(_ action: ShortcutAction) {
        pendingIntentAction = action
        openMainWindow?()
        NSApplication.shared.activate(ignoringOtherApps: true)
        if openMainWindow != nil { runPendingIntentAction() }
    }

    func runPendingIntentAction() {
        guard !clipboardHistory.needsOnboarding else { return }
        guard let action = pendingIntentAction else { return }
        pendingIntentAction = nil
        hasScreenPermission = PermissionManager.hasScreenRecordingPermission
        guard hasScreenPermission else {
            errorMessage = CaptureError.permissionDenied.localizedDescription
            return
        }
        switch action {
        case .region: captureRegion()
        case .fullScreenToClipboard: captureFullScreenToClipboard()
        default: break
        }
    }

    func refreshTargets() async {
        hasScreenPermission = PermissionManager.hasScreenRecordingPermission
        guard hasScreenPermission else {
            displays = []
            windows = []
            return
        }
        do {
            displays = try await screenshotManager.displayOptions()
            windows = try await screenshotManager.windowOptions()
            if !displays.contains(where: { $0.id == selectedDisplayID }) {
                selectedDisplayID = displays.first?.id
            }
            if !windows.contains(where: { $0.id == selectedWindowID }) {
                selectedWindowID = windows.first?.id
            }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func captureFullScreen() {
        run { try await self.screenshotManager.captureFullScreen() }
    }

    func captureFullScreenToClipboard() {
        run(behavior: "copy") { try await self.screenshotManager.captureFullScreen() }
    }

    func captureRegion() {
        runResult { try await self.screenshotManager.captureRegion() }
    }

    func captureDefault() {
        switch UserDefaults.standard.string(forKey: "defaultCaptureMode") ?? "region" {
        case "fullScreen": captureFullScreen()
        case "window": captureSelectedWindow()
        default: captureRegion()
        }
    }

    func captureSelectedDisplay() {
        guard let id = selectedDisplayID,
              let name = displays.first(where: { $0.id == id })?.name else {
            errorMessage = CaptureError.displayNotFound.localizedDescription
            return
        }
        run { try await self.screenshotManager.captureDisplay(id: id, name: name) }
    }

    func captureSelectedWindow() {
        guard let id = selectedWindowID,
              let title = windows.first(where: { $0.id == id })?.title else {
            errorMessage = CaptureError.windowNotFound.localizedDescription
            return
        }
        run { try await self.screenshotManager.captureWindow(id: id, title: title) }
    }

    private func run(behavior: String? = nil, _ operation: @escaping () async throws -> CapturedScreenshot) {
        runResult(behavior: behavior) { CaptureResult(screenshot: try await operation()) }
    }

    private func runResult(behavior: String? = nil, _ operation: @escaping () async throws -> CaptureResult) {
        guard !isCapturing else { return }
        if lastEditor?.hasUnexportedChanges == true {
            let alert = NSAlert()
            alert.messageText = "Replace the current screenshot?"
            alert.informativeText = "Its unexported annotations will be replaced if the new capture succeeds."
            alert.addButton(withTitle: "Cancel")
            alert.addButton(withTitle: "Capture New")
            guard alert.runModal() == .alertSecondButtonReturn else {
                statusMessage = "Capture cancelled."
                return
            }
        }
        isCapturing = true
        errorMessage = nil
        statusMessage = "Capturing…"
        Task {
            defer { isCapturing = false }
            do {
                let result = try await operation()
                let shot = result.screenshot
                lastCapture = shot
                let document = result.document ?? AnnotationDocument(screenshot: shot)
                lastEditor = document
                statusMessage = "Captured \(shot.source) — \(shot.pixelWidth) × \(shot.pixelHeight) px"
                hasScreenPermission = true
                do {
                    switch behavior ?? UserDefaults.standard.string(forKey: "captureBehavior") ?? "edit" {
                    case "copy":
                        try ImageExportService.copy(document: document)
                        statusMessage = "Screenshot copied to clipboard."
                    case "save":
                        if let url = try await ImageExportService.save(document: document) {
                            statusMessage = "Saved \(url.lastPathComponent)."
                        } else {
                            statusMessage = "Save cancelled. The screenshot is available to edit."
                        }
                    default:
                        editor = document
                    }
                } catch {
                    errorMessage = error.localizedDescription
                }
                await history.add(shot)
            } catch CaptureError.cancelled {
                statusMessage = "Screenshot cancelled."
            } catch {
                statusMessage = nil
                errorMessage = error.localizedDescription
                hasScreenPermission = PermissionManager.hasScreenRecordingPermission
            }
        }
    }
}
