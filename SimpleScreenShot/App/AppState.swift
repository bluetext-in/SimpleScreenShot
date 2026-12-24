import SwiftUI
import Observation
import ImageIO

/// Shared observable state for the main window, the menu bar, the history windows and the editor.
@Observable
final class AppState {
    static let shared = AppState()
    let screenshotManager = ScreenshotManager()
    let history = ScreenshotHistoryService()
    let clipboardHistory = ClipboardHistoryService()
    let shortcuts = ShortcutManager()
    #if !APPSTORE
    let updates = UpdateChecker()
    #else
    /// The one-time Supporter purchase that removes the ad bar.
    let supporter = SupporterStore()
    #endif
    var openMainWindow: (() -> Void)?
    var openClipboardHistory: (() -> Void)?
    private var pendingIntentAction: ShortcutAction?

    var hasScreenPermission = PermissionManager.hasScreenRecordingPermission
    /// Connected displays, ordered left to right as arranged in System Settings.
    var displays: [DisplayOption] = []
    var windows: [WindowOption] = []
    /// Number of connected screens. "All Displays" is only offered with two or more.
    private(set) var screenCount = NSScreen.screens.count
    /// Displays the user left out of "Capture N Displays". Stored, so the choice survives relaunches
    /// and a display that disconnects for a moment keeps it. New displays start included.
    private(set) var excludedDisplayIDs: Set<CGDirectDisplayID> = AppState.storedExcludedDisplays()
    /// Shows the window list in the main window (the Window tile, or the window shortcut when the
    /// app in front has no window to capture).
    var showsWindowPicker = false
    var lastCapture: CapturedScreenshot?
    /// What the main window shows for the latest capture, including annotations once the editor closes.
    var lastPreview: NSImage?
    var editor: AnnotationDocument?
    var lastEditor: AnnotationDocument?
    var statusMessage: String?
    var errorMessage: String?
    var isCapturing = false

    init() {
        shortcuts.onAction = { [weak self] action in
            guard let self else { return }
            // The app the user is working in, read before this app comes to the front.
            let frontProcess = NSWorkspace.shared.frontmostApplication?.processIdentifier
            if action == .clipboardHistory {
                self.openClipboardHistory?()
                NSApplication.shared.activate(ignoringOtherApps: true)
                return
            }
            // The window shortcut captures the app in front, so this app stays in the background until the
            // image is taken: coming forward first would make that window draw as inactive.
            if action != .window { self.showMainWindow() }
            self.hasScreenPermission = PermissionManager.hasScreenRecordingPermission
            guard self.hasScreenPermission else {
                self.showMainWindow()
                self.errorMessage = CaptureError.permissionDenied.localizedDescription
                return
            }
            switch action {
            case .region: self.captureRegion()
            case .fullScreen: self.captureFullScreen()
            case .allDisplays: self.captureAllDisplays()
            case .window: self.captureFrontWindow(ofProcess: frontProcess)
            case .fullScreenToClipboard: self.captureFullScreenToClipboard()
            case .clipboardHistory: break
            }
        }
        // Keep the display list current even while the main window is closed (the menu bar uses it).
        // Quietly: the same display change may have just aborted a capture, and its message must stay.
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in await self?.refreshTargets(reportsErrors: false) }
        }
    }

    /// Opens the main window and brings the app to the front (shortcuts and Shortcuts actions start
    /// while another app is active).
    private func showMainWindow() {
        openMainWindow?()
        NSApplication.shared.activate(ignoringOtherApps: true)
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
        case .allDisplays: captureAllDisplays()
        case .fullScreenToClipboard: captureFullScreenToClipboard()
        default: break
        }
    }

    /// Reloads the display and window lists. On success it clears only a message it showed itself (or a
    /// permission error, now outdated), never a capture or save error: the main window refreshes when it
    /// opens, which can be right after such an error. With `reportsErrors` false (automatic refreshes after
    /// a display change) it shows no failure of its own and clears nothing.
    func refreshTargets(reportsErrors: Bool = true) async {
        screenCount = NSScreen.screens.count
        hasScreenPermission = PermissionManager.hasScreenRecordingPermission
        guard hasScreenPermission else {
            displays = []
            windows = []
            return
        }
        do {
            displays = try await screenshotManager.displayOptions()
            windows = try await screenshotManager.windowOptions()
            if reportsErrors, let message = errorMessage,
               message == refreshError || message == CaptureError.permissionDenied.localizedDescription {
                errorMessage = nil
            }
            refreshError = nil
        } catch {
            guard reportsErrors else { return }
            errorMessage = error.localizedDescription
            refreshError = errorMessage
        }
    }

    /// The message `refreshTargets` showed for its own failure, so a later refresh clears only that.
    @ObservationIgnored private var refreshError: String?

    // MARK: - Display selection

    /// Connected displays that "Capture N Displays" includes.
    var selectedDisplayIDs: Set<CGDirectDisplayID> {
        Set(displays.map(\.id)).subtracting(excludedDisplayIDs)
    }

    func setDisplay(_ id: CGDirectDisplayID, included: Bool) {
        if included { excludedDisplayIDs.remove(id) } else { excludedDisplayIDs.insert(id) }
        UserDefaults.standard.set(excludedDisplayIDs.map { Int($0) }.sorted(), forKey: Self.excludedDisplaysKey)
    }

    private static let excludedDisplaysKey = "excludedDisplayIDs"

    private static func storedExcludedDisplays() -> Set<CGDirectDisplayID> {
        let stored = UserDefaults.standard.array(forKey: excludedDisplaysKey) as? [Int] ?? []
        return Set(stored.compactMap { CGDirectDisplayID(exactly: $0) })
    }

    // MARK: - Capture

    func captureFullScreen() {
        run { try await self.screenshotManager.captureFullScreen() }
    }

    func captureAllDisplays() {
        run { try await self.screenshotManager.captureAllDisplays() }
    }

    /// Captures the included displays together, as one image in their real arrangement.
    func captureSelectedDisplays() {
        let ids = displays.map(\.id).filter { !excludedDisplayIDs.contains($0) }
        guard !ids.isEmpty else {
            errorMessage = "Choose at least one display to capture."
            return
        }
        let name = ids.count > 1 && ids.count == displays.count ? "All Displays" : nil
        run { try await self.screenshotManager.captureDisplays(ids: ids, name: name) }
    }

    func captureDisplay(id: CGDirectDisplayID) {
        guard let display = displays.first(where: { $0.id == id }) else {
            errorMessage = CaptureError.displayNotFound.localizedDescription
            return
        }
        run { try await self.screenshotManager.captureDisplay(id: id, name: display.name) }
    }

    func captureFullScreenToClipboard() {
        run(behavior: "copy") { try await self.screenshotManager.captureFullScreen() }
    }

    /// Finishes as set for Return in a region selection (copying by default), not as other captures.
    func captureRegion() {
        runResult(behavior: RegionReturnBehavior.current) { try await self.screenshotManager.captureRegion() }
    }

    func captureWindow(id: CGWindowID) {
        guard let title = windows.first(where: { $0.id == id })?.title else {
            errorMessage = CaptureError.windowNotFound.localizedDescription
            return
        }
        run { try await self.screenshotManager.captureWindow(id: id, title: title) }
    }

    /// Captures the front window of the app that was active when the shortcut was pressed, while that app
    /// is still in front (so the window looks active), then shows the main window.
    /// When that app has no window to capture (or it is this app), shows the window list instead.
    func captureFrontWindow(ofProcess processID: pid_t?) {
        guard let processID, processID != ProcessInfo.processInfo.processIdentifier,
              let window = screenshotManager.frontWindow(ofProcess: processID) else {
            chooseWindow()
            return
        }
        run(frontProcess: processID) {
            try await self.screenshotManager.captureWindow(id: window.id, title: window.title)
        }
    }

    /// Gives focus back to the app the user was working in, after a cancelled front-window capture.
    private func returnFocus(to processID: pid_t) {
        guard let app = NSRunningApplication(processIdentifier: processID), !app.isTerminated else { return }
        NSApplication.shared.yieldActivation(to: app)
        app.activate(from: .current, options: [])
    }

    /// Shows the window list in the main window.
    func chooseWindow() {
        openMainWindow?()
        NSApplication.shared.activate(ignoringOtherApps: true)
        guard editor == nil else {
            NSSound.beep()
            return
        }
        // Present after the window is on screen; a popover requested before that may not appear.
        showsWindowPicker = false
        Task {
            try? await Task.sleep(for: .milliseconds(200))
            showsWindowPicker = true
        }
    }

    // MARK: - Latest capture

    func editLastCapture() {
        guard let lastEditor else { return }
        // Never swap out an older screenshot whose annotations have not been copied or saved.
        if let open = editor, open !== lastEditor, open.hasUnexportedChanges {
            NSSound.beep()
            return
        }
        editor = lastEditor
    }

    func copyLastCapture() {
        guard let document = lastEditor else { return }
        do {
            try ImageExportService.copy(document: document)
            errorMessage = nil
            statusMessage = "Screenshot copied to clipboard."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func saveLastCapture() {
        guard let document = lastEditor else { return }
        Task {
            do {
                if let url = try await ImageExportService.save(document: document) {
                    errorMessage = nil
                    statusMessage = "Saved \(url.lastPathComponent)."
                }
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    /// Re-renders the main window preview after the editor closes, so it shows the annotations.
    func editorDidClose() {
        guard let document = lastEditor else { return }
        guard document.revision > 0 else {
            lastPreview = document.screenshot.nsImage
            return
        }
        if let image = try? ImageExportService.render(document: document) {
            lastPreview = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
        }
    }

    /// Whether the original image of `document` is still in Screenshot History, so closing the editor
    /// loses only its annotations.
    func isKeptInHistory(_ document: AnnotationDocument) -> Bool {
        guard let id = document.historyEntryID,
              let entry = history.entries.first(where: { $0.id == id }),
              let url = history.fileURL(for: entry) else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    /// Opens a saved image (for example from Screenshot History) in the editor in the main window.
    /// It does not replace the latest capture. `historyEntryID` names the History entry it came from.
    func openInEditor(imageAt url: URL, source: String, capturedAt: Date, historyEntryID: UUID? = nil) throws {
        guard let imageSource = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(imageSource, 0, nil) else {
            throw EditorOpenError.unreadable
        }
        // The latest capture stays available under Edit, so only an older screenshot can lose work.
        if let current = editor, current !== lastEditor, current.hasUnexportedChanges {
            let alert = NSAlert()
            alert.messageText = "Close the screenshot in the editor?"
            alert.informativeText = "Your annotations on “\(current.screenshot.source)” haven’t been copied or saved. They will be lost."
                + historyNote(for: current)
            alert.addButton(withTitle: "Cancel")
            alert.addButton(withTitle: "Open")
            guard alert.runModal() == .alertSecondButtonReturn else { return }
        }
        let shot = CapturedScreenshot(image: image, source: source, capturedAt: capturedAt)
        openMainWindow?()
        NSApplication.shared.activate(ignoringOtherApps: true)
        let document = AnnotationDocument(screenshot: shot)
        document.historyEntryID = historyEntryID
        editor = document
    }

    enum EditorOpenError: LocalizedError {
        case unreadable
        var errorDescription: String? { "The image could not be opened. It may be missing or damaged." }
    }

    /// Added to warnings about discarding an older screenshot open in the editor, when the screenshot
    /// itself goes too because it is no longer in Screenshot History (or never was).
    private func historyNote(for document: AnnotationDocument) -> String {
        isKeptInHistory(document)
            ? ""
            : " “\(document.screenshot.source)” isn’t in History, so the screenshot itself will be lost too. Copy or save it first if you want to keep it."
    }

    // MARK: - Running captures

    private func run(behavior: String? = nil, frontProcess: pid_t? = nil,
                     _ operation: @escaping () async throws -> CapturedScreenshot) {
        runResult(behavior: behavior, frontProcess: frontProcess) {
            CaptureResult(screenshot: try await operation())
        }
    }

    /// `frontProcess` is set for captures that start while that app is in front and must not disturb it
    /// (the front-window shortcut): the image is taken first, a question about unsaved annotations comes
    /// afterwards, then the main window comes forward (on Cancel, that app gets focus back instead).
    private func runResult(behavior: String? = nil, frontProcess: pid_t? = nil,
                           _ operation: @escaping () async throws -> CaptureResult) {
        guard !isCapturing else { return }
        let mode = behavior ?? UserDefaults.standard.string(forKey: "captureBehavior") ?? "edit"
        let opensEditor = mode != "copy" && mode != "save"
        if frontProcess == nil {
            guard confirmReplacingAnnotations(opensEditor: opensEditor) else {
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
                if let frontProcess {
                    // Asked only now, so the captured window still looked active.
                    guard confirmReplacingAnnotations(opensEditor: opensEditor) else {
                        statusMessage = "Capture cancelled."
                        returnFocus(to: frontProcess)
                        return
                    }
                    showMainWindow()
                }
                let shot = result.screenshot
                lastCapture = shot
                let document = result.document ?? AnnotationDocument(screenshot: shot)
                lastEditor = document
                if document.revision > 0, let rendered = try? ImageExportService.render(document: document) {
                    lastPreview = NSImage(cgImage: rendered, size: NSSize(width: rendered.width, height: rendered.height))
                } else {
                    lastPreview = shot.nsImage
                }
                statusMessage = "Captured \(shot.source) — \(shot.pixelWidth) × \(shot.pixelHeight) px"
                hasScreenPermission = true
                do {
                    switch mode {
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
                document.historyEntryID = await history.add(shot)?.id
            } catch CaptureError.cancelled {
                statusMessage = "Screenshot cancelled."
            } catch {
                if frontProcess != nil { showMainWindow() }
                statusMessage = nil
                errorMessage = error.localizedDescription
                hasScreenPermission = PermissionManager.hasScreenRecordingPermission
            }
        }
    }

    /// Asks before a capture throws away annotations that were never copied or saved: those on the
    /// latest capture (a new capture always replaces it), and those on an older screenshot open in
    /// the editor (replaced only when the new capture opens in the editor).
    private func confirmReplacingAnnotations(opensEditor: Bool) -> Bool {
        let latest = lastEditor?.hasUnexportedChanges == true
        var open: AnnotationDocument?
        if opensEditor, let current = editor, current !== lastEditor, current.hasUnexportedChanges {
            open = current
        }
        guard latest || open != nil else { return true }
        let alert = NSAlert()
        switch (latest, open) {
        case (true, let open?):
            alert.messageText = "Replace your annotated screenshots?"
            alert.informativeText = "Your annotations on the latest capture and on “\(open.screenshot.source)” haven’t been copied or saved. They will be lost if the new capture succeeds."
                + historyNote(for: open)
        case (false, let open?):
            alert.messageText = "Close the screenshot in the editor?"
            alert.informativeText = "Your annotations on “\(open.screenshot.source)” haven’t been copied or saved. They will be lost when the new capture opens in the editor."
                + historyNote(for: open)
        default:
            alert.messageText = "Replace the current screenshot?"
            alert.informativeText = "Your annotations on the latest capture haven’t been copied or saved. They will be lost if the new capture succeeds."
        }
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Capture New")
        // The front-window shortcut asks after its capture, while another app is still in front.
        NSApplication.shared.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertSecondButtonReturn
    }
}

/// Lets AppState open the main and Clipboard History windows from whichever window appears first.
/// Shortcuts, Shortcuts actions and History's Edit need these, and macOS may restore only some windows
/// at launch (for example just Screenshot History), so the main window may not have appeared yet.
struct WindowOpenerRegistration: ViewModifier {
    let appState: AppState
    @Environment(\.openWindow) private var openWindow

    func body(content: Content) -> some View {
        content.onAppear {
            if appState.openMainWindow == nil {
                appState.openMainWindow = { openWindow(id: "main") }
            }
            if appState.openClipboardHistory == nil {
                appState.openClipboardHistory = { openWindow(id: "clipboardHistory") }
            }
        }
    }
}
