import AppKit
import SwiftUI

@MainActor
final class SelectionOverlayView: NSView {
    private let snapshot: CaptureOverlayController.DisplaySnapshot
    private let backgroundImage: NSImage
    private let completion: (CGRect?, AnnotationDocument?) -> Void
    private let editingStarted: () -> Void
    private let copyToClipboard: @MainActor (AnnotationDocument) throws -> Void
    private var selection: CGRect = .zero
    private var startPoint: CGPoint = .zero
    private var startRect: CGRect = .zero
    private var drag: Drag = .new
    private let handleSize: CGFloat = 9
    private var document: AnnotationDocument?
    private var toolbar: NSHostingView<RegionAnnotationToolbar>?
    private var canvas: NSHostingView<AnnotationCanvas>?
    private var selectionError: String?
    var isLocked = false

    private enum Drag {
        case new, move, resize(Int)
    }

    init(snapshot: CaptureOverlayController.DisplaySnapshot, editingStarted: @escaping () -> Void,
         copyToClipboard: @escaping @MainActor (AnnotationDocument) throws -> Void = { try ImageExportService.copy(document: $0) },
         completion: @escaping (CGRect?, AnnotationDocument?) -> Void) {
        self.snapshot = snapshot
        backgroundImage = NSImage(cgImage: snapshot.image, size: snapshot.screen.frame.size)
        self.editingStarted = editingStarted
        self.copyToClipboard = copyToClipboard
        self.completion = completion
        super.init(frame: CGRect(origin: .zero, size: snapshot.screen.frame.size))
    }

    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        backgroundImage.draw(in: bounds, from: .zero, operation: .copy,
                             fraction: 1, respectFlipped: true, hints: nil)

        let shade = NSBezierPath(rect: bounds)
        if !selection.isEmpty { shade.appendRect(selection) }
        shade.windingRule = .evenOdd
        NSColor.black.withAlphaComponent(0.45).setFill()
        shade.fill()

        guard !selection.isEmpty else {
            drawLabel("Drag to select a region · Esc to cancel", at: CGPoint(x: 20, y: 20))
            return
        }
        let defaults = UserDefaults.standard
        NSColor(srgbRed: defaults.object(forKey: "selectionRed") as? Double ?? 0.1,
                green: defaults.object(forKey: "selectionGreen") as? Double ?? 0.5,
                blue: defaults.object(forKey: "selectionBlue") as? Double ?? 1,
                alpha: 1).setStroke()
        let border = NSBezierPath(rect: selection)
        border.lineWidth = 2
        border.stroke()
        NSColor.white.setFill()
        for point in handlePoints {
            NSBezierPath(rect: CGRect(x: point.x - handleSize / 2, y: point.y - handleSize / 2,
                                      width: handleSize, height: handleSize)).fill()
        }
        let pixelRect = CaptureGeometry.pixelRect(
            selection: selection, screenSize: bounds.size,
            imageSize: CGSize(width: snapshot.image.width, height: snapshot.image.height)
        )
        let width = Int(pixelRect?.width ?? 0)
        let height = Int(pixelRect?.height ?? 0)
        let showDimensions = UserDefaults.standard.object(forKey: "showSelectionDimensions") as? Bool ?? true
        let label = selectionError ?? (showDimensions ? "\(width) × \(height) px · Return to capture · Esc to cancel" : "Return to capture · Esc to cancel")
        drawLabel(label,
                  at: CGPoint(x: selection.minX, y: max(4, selection.minY - 28)))
    }

    private func drawLabel(_ text: String, at point: CGPoint) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium),
            .foregroundColor: NSColor.white,
            .backgroundColor: NSColor.black.withAlphaComponent(0.8)
        ]
        (text as NSString).draw(at: point, withAttributes: attributes)
    }

    private var handlePoints: [CGPoint] {
        let r = selection
        return [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.midX, y: r.minY),
                CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.midY),
                CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.midX, y: r.maxY),
                CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.minX, y: r.midY)]
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeKey()
        window?.makeFirstResponder(self)
        guard !isLocked, canvas == nil else { NSSound.beep(); return }
        selectionError = nil
        removeToolbar()
        let point = convert(event.locationInWindow, from: nil)
        startPoint = point
        startRect = selection
        if !selection.isEmpty, let index = handlePoints.firstIndex(where: {
            abs($0.x - point.x) <= 8 && abs($0.y - point.y) <= 8
        }) {
            drag = .resize(index)
        } else if selection.contains(point) {
            if event.clickCount == 2 {
                completeSelection()
                return
            }
            drag = .move
        } else {
            drag = .new
            selection = .zero
        }
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        let raw = convert(event.locationInWindow, from: nil)
        let point = CGPoint(x: min(max(raw.x, 0), bounds.width),
                            y: min(max(raw.y, 0), bounds.height))
        switch drag {
        case .new:
            selection = CGRect(x: min(startPoint.x, point.x), y: min(startPoint.y, point.y),
                               width: abs(point.x - startPoint.x), height: abs(point.y - startPoint.y))
        case .move:
            let x = min(max(startRect.minX + point.x - startPoint.x, 0), bounds.width - startRect.width)
            let y = min(max(startRect.minY + point.y - startPoint.y, 0), bounds.height - startRect.height)
            selection.origin = CGPoint(x: x, y: y)
        case .resize(let index):
            var left = startRect.minX, right = startRect.maxX
            var top = startRect.minY, bottom = startRect.maxY
            if [0, 6, 7].contains(index) { left = min(point.x, right - 1) }
            if [2, 3, 4].contains(index) { right = max(point.x, left + 1) }
            if [0, 1, 2].contains(index) { top = min(point.y, bottom - 1) }
            if [4, 5, 6].contains(index) { bottom = max(point.y, top + 1) }
            selection = CGRect(x: left, y: top, width: right - left, height: bottom - top)
        }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard !isLocked, canvas == nil else { return }
        prepareToolbar()
    }

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags.intersection([.command, .shift, .option, .control]) == .command,
           event.charactersIgnoringModifiers?.lowercased() == "c" {
            if document == nil { NSSound.beep() } else { copySelection() }
            return
        }
        switch event.keyCode {
        case 53: completion(nil, nil)
        case 36, 76:
            if !isLocked { completeSelection() }
        case 123...126:
            guard !isLocked, canvas == nil else { NSSound.beep(); return }
            guard !selection.isEmpty else { NSSound.beep(); return }
            let step: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
            let dx: CGFloat = event.keyCode == 123 ? -step : event.keyCode == 124 ? step : 0
            let dy: CGFloat = event.keyCode == 126 ? -step : event.keyCode == 125 ? step : 0
            if event.modifierFlags.contains(.option) {
                selection.size.width = min(max(selection.width + dx, 2), bounds.width - selection.minX)
                selection.size.height = min(max(selection.height + dy, 2), bounds.height - selection.minY)
            } else {
                selection.origin.x = min(max(selection.minX + dx, 0), bounds.width - selection.width)
                selection.origin.y = min(max(selection.minY + dy, 0), bounds.height - selection.height)
            }
            removeToolbar()
            prepareToolbar()
            needsDisplay = true
        default: super.keyDown(with: event)
        }
    }

    override func cancelOperation(_ sender: Any?) { completion(nil, nil) }

    private func completeSelection() {
        guard selection.width >= 2, selection.height >= 2 else {
            NSSound.beep()
            return
        }
        completion(selection, document)
    }

    private func prepareToolbar() {
        guard selection.width >= 2, selection.height >= 2,
              let pixels = CaptureGeometry.pixelRect(
                selection: selection, screenSize: bounds.size,
                imageSize: CGSize(width: snapshot.image.width, height: snapshot.image.height)
              ), let image = snapshot.image.cropping(to: pixels) else {
            if selection.width >= 2 && selection.height >= 2 {
                selectionError = "The selection could not be prepared. Please try again."
                NSSound.beep()
                needsDisplay = true
            }
            return
        }
        let screenshot = CapturedScreenshot(image: image, source: "Selected Region", capturedAt: Date())
        let document = AnnotationDocument(screenshot: screenshot)
        self.document = document
        let toolbar = NSHostingView(rootView: RegionAnnotationToolbar(
            document: document,
            beginEditing: { [weak self] in self?.beginEditing() },
            copy: { [weak self] in self?.copySelection() },
            capture: { [weak self] in self?.completeSelection() },
            cancel: { [weak self] in self?.completion(nil, nil) },
            textPanelChanged: { [weak self] shown in self?.setToolbarHeight(shown ? 262 : 142) }
        ))
        let width = min(CGFloat(580), max(0, bounds.width - 8))
        let height: CGFloat = 142
        let x = min(max(selection.maxX - width, 4), max(4, bounds.width - width - 4))
        let y = selection.maxY + height + 8 <= bounds.height ? selection.maxY + 8 : max(4, selection.minY - height - 8)
        toolbar.frame = CGRect(x: x, y: y, width: width, height: height)
        addSubview(toolbar)
        self.toolbar = toolbar
    }

    private func setToolbarHeight(_ height: CGFloat) {
        guard let toolbar else { return }
        let y = selection.maxY + height + 8 <= bounds.height ? selection.maxY + 8 : max(4, selection.minY - height - 8)
        toolbar.frame = CGRect(x: toolbar.frame.minX, y: y, width: toolbar.frame.width, height: height)
    }

    private func beginEditing() {
        guard canvas == nil, let document, let toolbar else { return }
        editingStarted()
        let canvas = NSHostingView(rootView: AnnotationCanvas(
            document: document,
            onConfirm: { [weak self] in self?.completeSelection() },
            onCancel: { [weak self] in self?.completion(nil, nil) },
            onCopy: { [weak self] in self?.copySelection() }
        ))
        canvas.frame = selection
        addSubview(canvas, positioned: .below, relativeTo: toolbar)
        self.canvas = canvas
        needsDisplay = true
    }

    private func removeToolbar() {
        toolbar?.removeFromSuperview()
        toolbar = nil
        document = nil
    }

    private func copySelection() {
        guard let document else { return }
        do {
            try copyToClipboard(document)
            document.feedback = "Copied to clipboard"
            document.feedbackIsError = false
        } catch {
            document.feedback = error.localizedDescription
            document.feedbackIsError = true
        }
    }
}
