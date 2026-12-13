import AppKit

@MainActor
final class CaptureOverlayController {
    struct DisplaySnapshot {
        let screen: NSScreen
        let image: CGImage
    }

    struct Selection {
        let snapshot: DisplaySnapshot
        let rect: CGRect
        let document: AnnotationDocument?
    }

    enum Outcome {
        case selected(Selection)
        case cancelled
        case displaysChanged
    }

    private var panels: [NSPanel] = []
    private var continuation: CheckedContinuation<Outcome, Never>?
    private var displayObserver: NSObjectProtocol?

    func select(from snapshots: [DisplaySnapshot]) async -> Outcome {
        await withCheckedContinuation { continuation in
            self.continuation = continuation
            displayObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.finish(.displaysChanged) }
            }
            for snapshot in snapshots {
                let panel = SelectionPanel(
                    contentRect: snapshot.screen.frame,
                    styleMask: [.borderless, .nonactivatingPanel],
                    backing: .buffered,
                    defer: false,
                    screen: snapshot.screen
                )
                panel.level = .screenSaver
                panel.isOpaque = true
                panel.hasShadow = false
                panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
                panel.contentView = SelectionOverlayView(snapshot: snapshot, editingStarted: { [weak self] in
                    self?.lockOtherSelections(except: snapshot.screen.displayID)
                }) { [weak self] rect, document in
                    if let rect {
                        self?.finish(.selected(Selection(snapshot: snapshot, rect: rect, document: document)))
                    } else {
                        self?.finish(.cancelled)
                    }
                }
                panels.append(panel)
                panel.orderFrontRegardless()
            }
            let mouse = NSEvent.mouseLocation
            let activePanel = panels.first { $0.frame.contains(mouse) } ?? panels.first
            activePanel?.makeKey()
            activePanel?.makeFirstResponder(activePanel?.contentView)
        }
    }

    private func lockOtherSelections(except displayID: CGDirectDisplayID?) {
        for panel in panels where panel.screen?.displayID != displayID {
            (panel.contentView as? SelectionOverlayView)?.isLocked = true
        }
    }

    private func finish(_ outcome: Outcome) {
        guard let continuation else { return }
        self.continuation = nil
        if let displayObserver { NotificationCenter.default.removeObserver(displayObserver) }
        displayObserver = nil
        panels.forEach { $0.orderOut(nil); $0.close() }
        panels.removeAll()
        continuation.resume(returning: outcome)
    }
}

private final class SelectionPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}
