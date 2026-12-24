import AppKit

/// Shows the region selection overlay on every display and returns what the user selected.
@MainActor
final class CaptureOverlayController {
    typealias Display = RegionSelectionSession.Display

    struct Selection {
        /// The selected area, cut from the display images (stitched when it spans displays).
        let image: CGImage
        /// Set once the selection toolbar was shown: the same image, with any annotations added in place.
        let document: AnnotationDocument?
    }

    /// One display's captured image and the frame it was sized from (global AppKit coordinates).
    struct DisplayImage {
        let image: CGImage
        let frame: CGRect
    }

    enum Outcome {
        case selected(Selection)
        case cancelled
        case displaysChanged
        case failed(Error)
    }

    private var panels: [NSPanel] = []
    private var session: RegionSelectionSession?
    private var continuation: CheckedContinuation<Outcome, Never>?
    private var displayObserver: NSObjectProtocol?
    private var captureTask: Task<Void, Never>?
    private var hiddenWindows: [(window: NSWindow, alpha: CGFloat)] = []

    /// Shows the overlay on every display at once (like ⇧⌘4, with no wait), then captures the displays
    /// while the user starts selecting. `capture` must return one image per display, in `displays` order;
    /// the overlay and this app's windows are left out of the images. Each display's overlay shows the
    /// live screen until its image arrives, then that frozen image.
    func select(displays: [Display],
                capture: @escaping @MainActor () async throws -> [DisplayImage]) async -> Outcome {
        await withCheckedContinuation { continuation in
            self.continuation = continuation
            displayObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.finish(.displaysChanged) }
            }
            let session = RegionSelectionSession(displays: displays) { [weak self] selection in
                if let selection {
                    self?.finish(.selected(selection))
                } else {
                    self?.finish(.cancelled)
                }
            }
            self.session = session
            // This app's windows are left out of the images. Hide them while selecting, so the live screen
            // under the overlay already looks like the image that freezes in a moment later.
            // Only real titled windows (main, History, Settings…): never the menu bar icon's window, menus
            // or popovers, which must stay as they are.
            hiddenWindows = NSApp.windows
                .filter { $0.isVisible && $0.alphaValue > 0 && $0.level == .normal && $0.styleMask.contains(.titled) }
                .map { ($0, $0.alphaValue) }
            hiddenWindows.forEach { $0.window.alphaValue = 0 }
            for display in displays {
                // Placed in global coordinates. (With `screen:`, a content rect would be relative to that
                // screen, which once pushed every overlay but the main display's off screen.)
                let panel = SelectionPanel(contentRect: CGRect(origin: .zero, size: display.frame.size),
                                           styleMask: [.borderless, .nonactivatingPanel],
                                           backing: .buffered, defer: false)
                panel.setFrame(display.frame, display: false)
                panel.level = .screenSaver
                panel.isOpaque = false
                panel.backgroundColor = .clear
                panel.hasShadow = false
                // Take every click, even where the overlay is see-through. (It is left out of the images by
                // the capture filter, not by hiding it from screen capture, which would also hide it on
                // displays that are driven by capturing the screen, like DisplayLink docks.)
                panel.ignoresMouseEvents = false
                panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
                panel.contentView = session.makeView(for: display)
                panels.append(panel)
                panel.orderFrontRegardless()
            }
            let mouse = NSEvent.mouseLocation
            let activePanel = panels.first { $0.frame.contains(mouse) } ?? panels.first
            activePanel?.makeKey()
            activePanel?.makeFirstResponder(activePanel?.contentView)
            NSCursor.crosshair.set()
            captureTask = Task { [weak self] in
                do {
                    let captures = try await capture()
                    guard !Task.isCancelled, let self, let session = self.session else { return }
                    guard captures.count == displays.count else {
                        self.finish(.displaysChanged)
                        return
                    }
                    for (display, capture) in zip(displays, captures) {
                        // A display that moved or changed size since the overlay opened: start again.
                        guard capture.frame == display.frame else {
                            self.finish(.displaysChanged)
                            return
                        }
                        session.deliver(capture.image, for: display.id)
                    }
                } catch {
                    guard !Task.isCancelled else { return }
                    self?.finish(.failed(error))
                }
            }
        }
    }

    private func finish(_ outcome: Outcome) {
        guard let continuation else { return }
        self.continuation = nil
        captureTask?.cancel()
        captureTask = nil
        if let displayObserver { NotificationCenter.default.removeObserver(displayObserver) }
        displayObserver = nil
        panels.forEach { $0.orderOut(nil); $0.close() }
        panels.removeAll()
        session = nil
        for hidden in hiddenWindows { hidden.window.alphaValue = hidden.alpha }
        hiddenWindows.removeAll()
        NSCursor.arrow.set()
        continuation.resume(returning: outcome)
    }
}

private final class SelectionPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}
