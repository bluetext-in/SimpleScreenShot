import AppKit
import SwiftUI

/// One region selection across every display. Each display has its own overlay window and view (a
/// window can't span displays that have separate Spaces), and all of them draw this shared selection,
/// which is kept in global AppKit coordinates (points, bottom-left origin) so it can cross displays,
/// like ⇧⌘4. The overlay appears before the displays are captured; their images arrive a moment later
/// (`deliver`), and the selection is cut out of them, stitched into one image when it spans displays.
/// Annotating in place works across displays too: each display gets a canvas for its part of the image.
@MainActor
final class RegionSelectionSession {
    struct Display {
        let id: CGDirectDisplayID
        /// Frame in global AppKit coordinates (points, bottom-left origin).
        let frame: CGRect
        /// Pixels per point, for the size label until the display's image arrives.
        var scale: CGFloat = 2
    }

    let displays: [Display]
    /// Where a selection can go: the bounding box of all displays.
    private let area: CGRect
    private let editingStarted: () -> Void
    private let copyToClipboard: @MainActor (AnnotationDocument) throws -> Void
    private let completion: (CaptureOverlayController.Selection?) -> Void

    /// The selection in global coordinates; empty until the user drags.
    private(set) var rect: CGRect = .zero
    private var images: [CGDirectDisplayID: CGImage] = [:]
    private var views: [SelectionOverlayView] = []
    private var drag: Drag = .new
    private var startPoint: CGPoint = .zero
    private var startRect: CGRect = .zero
    private(set) var document: AnnotationDocument?
    private var toolbar: NSHostingView<RegionAnnotationToolbar>?
    /// One canvas per display under the selection while annotating in place.
    private var canvases: [NSHostingView<AnnotationCanvas>] = []
    /// Where each display's part of the selection is in `document`'s image.
    private var documentPieces: [Piece] = []
    /// Waiting for display images before showing the toolbar or finishing.
    private var wantsToolbar = false
    private var wantsCompletion = false
    private(set) var message: String?
    private let handleReach: CGFloat = 8

    private enum Drag {
        case new, move, resize(Int)
    }

    /// One display's part of the selection: its frame (global coordinates) and where it sits in the
    /// selection image (pixels, top-left origin).
    private struct Piece {
        let display: Display
        let frame: CGRect
        let imageRect: CGRect
    }

    init(displays: [Display], editingStarted: @escaping () -> Void = {},
         copyToClipboard: @escaping @MainActor (AnnotationDocument) throws -> Void = { try ImageExportService.copy(document: $0) },
         completion: @escaping (CaptureOverlayController.Selection?) -> Void) {
        self.displays = displays
        area = displays.dropFirst().reduce(displays.first?.frame ?? .zero) { $0.union($1.frame) }
        self.editingStarted = editingStarted
        self.copyToClipboard = copyToClipboard
        self.completion = completion
    }

    func makeView(for display: Display) -> SelectionOverlayView {
        let view = SelectionOverlayView(display: display, session: self)
        views.append(view)
        return view
    }

    /// A display's captured image. Until it arrives, that display's overlay shows the live screen.
    func deliver(_ image: CGImage, for displayID: CGDirectDisplayID) {
        images[displayID] = image
        invalidate()
        if wantsCompletion {
            wantsCompletion = false
            complete()
        } else if wantsToolbar {
            prepareToolbar()
        }
    }

    func image(for displayID: CGDirectDisplayID) -> CGImage? { images[displayID] }

    var isEditing: Bool { !canvases.isEmpty }

    // MARK: - Coordinates

    /// `rect` (global) in the flipped coordinates of `display`'s overlay view. May reach beyond it.
    func localRect(_ rect: CGRect, in display: Display) -> CGRect {
        CGRect(x: rect.minX - display.frame.minX, y: display.frame.maxY - rect.maxY,
               width: rect.width, height: rect.height)
    }

    func localPoint(_ point: CGPoint, in display: Display) -> CGPoint {
        CGPoint(x: point.x - display.frame.minX, y: display.frame.maxY - point.y)
    }

    func globalPoint(_ point: CGPoint, in display: Display) -> CGPoint {
        CGPoint(x: display.frame.minX + point.x, y: display.frame.maxY - point.y)
    }

    /// Top-left, top, top-right, right, bottom-right, bottom, bottom-left and left, in global coordinates.
    var handlePoints: [CGPoint] {
        let r = rect
        return [CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.midX, y: r.maxY),
                CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.maxX, y: r.midY),
                CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.midX, y: r.minY),
                CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.minX, y: r.midY)]
    }

    private func display(containing point: CGPoint) -> Display? {
        displays.first { $0.frame.contains(point) }
    }

    /// The display that holds the whole selection, if any.
    private var singleDisplay: Display? {
        guard !rect.isEmpty else { return nil }
        return displays.first { $0.frame.contains(rect) }
    }

    /// The display whose overlay shows the toolbar: the one under the selection's bottom-right corner,
    /// else the one showing most of the selection.
    private var anchorDisplay: Display? {
        if let single = singleDisplay { return single }
        if let corner = display(containing: CGPoint(x: rect.maxX - 0.5, y: rect.minY + 0.5)) { return corner }
        return largestPart
    }

    /// The display whose overlay shows the size label: the one under the selection's top-left corner.
    var labelDisplayID: CGDirectDisplayID? {
        guard !rect.isEmpty else { return nil }
        return (display(containing: CGPoint(x: rect.minX + 0.5, y: rect.maxY - 0.5)) ?? largestPart)?.id
    }

    private var largestPart: Display? {
        displays.max { a, b in
            let pa = rect.intersection(a.frame), pb = rect.intersection(b.frame)
            return (pa.isNull ? 0 : pa.width * pa.height) < (pb.isNull ? 0 : pb.width * pb.height)
        }
    }

    private func view(for displayID: CGDirectDisplayID) -> SelectionOverlayView? {
        views.first { $0.display.id == displayID }
    }

    private func invalidate() {
        views.forEach { $0.needsDisplay = true }
    }

    // MARK: - Mouse and keyboard

    func mouseDown(at point: CGPoint, clickCount: Int) {
        guard !isEditing else { NSSound.beep(); return }
        message = nil
        removeToolbar()
        wantsCompletion = false
        startPoint = point
        startRect = rect
        if !rect.isEmpty, let index = handlePoints.firstIndex(where: {
            abs($0.x - point.x) <= handleReach && abs($0.y - point.y) <= handleReach
        }) {
            drag = .resize(index)
        } else if rect.contains(point) {
            if clickCount == 2 {
                complete()
                return
            }
            drag = .move
        } else {
            drag = .new
            rect = .zero
        }
        invalidate()
    }

    func mouseDragged(to raw: CGPoint) {
        guard !isEditing else { return }
        let point = CGPoint(x: min(max(raw.x, area.minX), area.maxX), y: min(max(raw.y, area.minY), area.maxY))
        switch drag {
        case .new:
            rect = CGRect(x: min(startPoint.x, point.x), y: min(startPoint.y, point.y),
                          width: abs(point.x - startPoint.x), height: abs(point.y - startPoint.y))
        case .move:
            let x = min(max(startRect.minX + point.x - startPoint.x, area.minX), area.maxX - startRect.width)
            let y = min(max(startRect.minY + point.y - startPoint.y, area.minY), area.maxY - startRect.height)
            rect.origin = CGPoint(x: x, y: y)
        case .resize(let index):
            var left = startRect.minX, right = startRect.maxX
            var bottom = startRect.minY, top = startRect.maxY
            if [0, 6, 7].contains(index) { left = min(point.x, right - 1) }
            if [2, 3, 4].contains(index) { right = max(point.x, left + 1) }
            if [0, 1, 2].contains(index) { top = max(point.y, bottom + 1) }
            if [4, 5, 6].contains(index) { bottom = min(point.y, top - 1) }
            rect = CGRect(x: left, y: bottom, width: right - left, height: top - bottom)
        }
        invalidate()
    }

    func mouseUp() {
        guard !isEditing else { return }
        requestToolbar()
    }

    /// Returns false for keys the overlay doesn't use.
    func keyDown(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags.intersection([.command, .shift, .option, .control]) == .command,
           event.charactersIgnoringModifiers?.lowercased() == "c" {
            if document == nil { NSSound.beep() } else { copySelection() }
            return true
        }
        switch event.keyCode {
        case 53:
            cancel()
        case 36, 76:
            complete()
        case 123...126:
            guard !isEditing, !rect.isEmpty else { NSSound.beep(); return true }
            let step: CGFloat = flags.contains(.shift) ? 10 : 1
            let dx: CGFloat = event.keyCode == 123 ? -step : event.keyCode == 124 ? step : 0
            // Positive is down on screen (global y points up).
            let down: CGFloat = event.keyCode == 125 ? step : event.keyCode == 126 ? -step : 0
            if flags.contains(.option) {
                // Resize from the bottom-right corner, keeping the top-left in place.
                let width = min(max(rect.width + dx, 2), area.maxX - rect.minX)
                let height = min(max(rect.height + down, 2), rect.maxY - area.minY)
                rect = CGRect(x: rect.minX, y: rect.maxY - height, width: width, height: height)
            } else {
                rect.origin.x = min(max(rect.minX + dx, area.minX), area.maxX - rect.width)
                rect.origin.y = min(max(rect.minY - down, area.minY), area.maxY - rect.height)
            }
            removeToolbar()
            requestToolbar()
            invalidate()
        default:
            return false
        }
        return true
    }

    func cancel() {
        completion(nil)
    }

    // MARK: - Result

    /// Whether every display under the selection has delivered its image.
    private var hasImagesForSelection: Bool {
        displays.allSatisfy { display in
            let part = rect.intersection(display.frame)
            return part.isNull || part.width <= 0 || part.height <= 0 || images[display.id] != nil
        }
    }

    /// The selected area cut from the display images; several displays are stitched in their real
    /// arrangement, with transparent gaps where no display is. Nil while images are missing.
    func selectionImage() -> CGImage? { selectionCut()?.image }

    /// The selection image, and where each display's part of it is.
    private func selectionCut() -> (image: CGImage, pieces: [Piece])? {
        var parts: [(display: Display, frame: CGRect, image: CGImage)] = []
        for display in displays {
            let part = rect.intersection(display.frame)
            guard !part.isNull, part.width > 0, part.height > 0 else { continue }
            guard let image = images[display.id],
                  let pixels = CaptureGeometry.pixelRect(
                      selection: localRect(part, in: display), screenSize: display.frame.size,
                      imageSize: CGSize(width: image.width, height: image.height)),
                  let cropped = image.cropping(to: pixels) else { return nil }
            parts.append((display, part, cropped))
        }
        guard let first = parts.first else { return nil }
        if parts.count == 1 {
            let size = CGRect(x: 0, y: 0, width: first.image.width, height: first.image.height)
            return (first.image, [Piece(display: first.display, frame: first.frame, imageRect: size)])
        }
        let scale = parts.map { CGFloat($0.image.width) / $0.frame.width }.max() ?? 2
        guard let layout = CaptureGeometry.stitchedLayout(frames: parts.map(\.frame), scale: scale),
              let image = CaptureGeometry.stitch(parts.map(\.image), layout: layout) else { return nil }
        // The layout's rects have a bottom-left origin; annotations use a top-left one.
        let pieces = zip(parts, layout.rects).map { part, rect in
            Piece(display: part.display, frame: part.frame,
                  imageRect: CGRect(x: rect.minX, y: layout.canvasSize.height - rect.maxY,
                                    width: rect.width, height: rect.height))
        }
        return (image, pieces)
    }

    /// The size the captured image will have, for the label.
    var pixelSize: CGSize {
        if pieceCount == 1, let display = singleDisplay, let image = images[display.id],
           let pixels = CaptureGeometry.pixelRect(selection: localRect(rect, in: display),
                                                  screenSize: display.frame.size,
                                                  imageSize: CGSize(width: image.width, height: image.height)) {
            return pixels.size
        }
        let scale = displays.filter { !rect.intersection($0.frame).isNull }.map(\.scale).max() ?? 2
        return CGSize(width: (rect.width * scale).rounded(), height: (rect.height * scale).rounded())
    }

    private var pieceCount: Int {
        displays.filter { let part = rect.intersection($0.frame); return !part.isNull && part.width > 0 && part.height > 0 }.count
    }

    func complete() {
        guard rect.width >= 2, rect.height >= 2 else {
            NSSound.beep()
            return
        }
        if let document {
            completion(CaptureOverlayController.Selection(image: document.screenshot.image, document: document))
            return
        }
        guard hasImagesForSelection else {
            // The displays are still being captured; finish as soon as their images arrive.
            wantsCompletion = true
            return
        }
        guard let image = selectionImage() else {
            message = "The selection could not be captured. Please try again."
            NSSound.beep()
            invalidate()
            return
        }
        completion(CaptureOverlayController.Selection(image: image, document: nil))
    }

    // MARK: - Toolbar and in-place editing

    private func requestToolbar() {
        wantsToolbar = true
        prepareToolbar()
    }

    private func prepareToolbar() {
        guard wantsToolbar, toolbar == nil else { return }
        guard rect.width >= 2, rect.height >= 2, let anchor = anchorDisplay, let host = view(for: anchor.id) else {
            wantsToolbar = false
            return
        }
        guard hasImagesForSelection else { return }
        wantsToolbar = false
        guard let cut = selectionCut() else {
            message = "The selection could not be prepared. Please try again."
            NSSound.beep()
            invalidate()
            return
        }
        let screenshot = CapturedScreenshot(image: cut.image, source: "Selected Region", capturedAt: Date())
        let document = AnnotationDocument(screenshot: screenshot)
        self.document = document
        documentPieces = cut.pieces
        let toolbar = NSHostingView(rootView: RegionAnnotationToolbar(
            document: document,
            beginEditing: { [weak self] in self?.beginEditing() },
            copy: { [weak self] in self?.copySelection() },
            capture: { [weak self] in self?.complete() },
            cancel: { [weak self] in self?.cancel() },
            textPanelChanged: { [weak self] shown in self?.setToolbarHeight(shown ? 276 : 156) }
        ))
        let bounds = host.bounds
        let width = min(CGFloat(700), max(0, bounds.width - 8))
        toolbar.frame = CGRect(origin: toolbarOrigin(width: width, height: 156, in: host), size: CGSize(width: width, height: 156))
        host.addSubview(toolbar)
        self.toolbar = toolbar
    }

    /// Below the part of the selection on the host display when it fits, otherwise above it.
    private func toolbarOrigin(width: CGFloat, height: CGFloat, in host: SelectionOverlayView) -> CGPoint {
        let bounds = host.bounds
        var visible = localRect(rect, in: host.display).intersection(bounds)
        if visible.isNull { visible = CGRect(x: bounds.midX, y: bounds.midY, width: 0, height: 0) }
        let x = min(max(visible.maxX - width, 4), max(4, bounds.width - width - 4))
        let y = visible.maxY + height + 8 <= bounds.height ? visible.maxY + 8 : max(4, visible.minY - height - 8)
        return CGPoint(x: x, y: y)
    }

    private func setToolbarHeight(_ height: CGFloat) {
        guard let toolbar, let host = toolbar.superview as? SelectionOverlayView else { return }
        let origin = toolbarOrigin(width: toolbar.frame.width, height: height, in: host)
        toolbar.frame = CGRect(x: toolbar.frame.minX, y: origin.y, width: toolbar.frame.width, height: height)
    }

    private func beginEditing() {
        guard canvases.isEmpty, let document, let toolbar, !documentPieces.isEmpty else { return }
        editingStarted()
        let spansDisplays = documentPieces.count > 1
        for piece in documentPieces {
            guard let host = view(for: piece.display.id) else { continue }
            // On one display the canvas fits the image as before; across displays each canvas shows
            // exactly its display's part, so the parts line up with the screens and with each other.
            let canvas = NSHostingView(rootView: AnnotationCanvas(
                document: document,
                viewport: spansDisplays ? piece.imageRect : nil,
                onConfirm: { [weak self] in self?.complete() },
                onCancel: { [weak self] in self?.cancel() },
                onCopy: { [weak self] in self?.copySelection() }
            ))
            canvas.frame = localRect(piece.frame, in: piece.display)
            if toolbar.superview === host {
                host.addSubview(canvas, positioned: .below, relativeTo: toolbar)
            } else {
                host.addSubview(canvas)
            }
            canvases.append(canvas)
        }
        invalidate()
    }

    private func removeToolbar() {
        toolbar?.removeFromSuperview()
        toolbar = nil
        document = nil
        documentPieces = []
        wantsToolbar = false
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

/// One display's part of the region selection: shows the display (live until its image arrives, then
/// frozen), dims it outside the selection, and passes mouse and key events to the shared session.
@MainActor
final class SelectionOverlayView: NSView {
    let display: RegionSelectionSession.Display
    private weak var session: RegionSelectionSession?

    init(display: RegionSelectionSession.Display, session: RegionSelectionSession) {
        self.display = display
        self.session = session
        super.init(frame: CGRect(origin: .zero, size: display.frame.size))
    }

    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    /// The first click on any display starts a selection at once, instead of only focusing its overlay.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let session else { return }
        if let image = session.image(for: display.id) {
            NSImage(cgImage: image, size: bounds.size).draw(in: bounds, from: .zero, operation: .copy,
                                                            fraction: 1, respectFlipped: true, hints: nil)
        } else {
            NSColor.clear.set()
            bounds.fill(using: .copy)
        }
        let selection = session.localRect(session.rect, in: display)
        let visible = session.rect.isEmpty ? CGRect.null : selection.intersection(bounds)
        let shade = NSBezierPath(rect: bounds)
        if !visible.isNull, !visible.isEmpty { shade.appendRect(visible) }
        shade.windingRule = .evenOdd
        NSColor.black.withAlphaComponent(0.45).setFill()
        shade.fill()

        guard !session.rect.isEmpty else {
            drawLabel("Drag to select a region · Esc to cancel", at: CGPoint(x: 20, y: 20))
            return
        }
        guard !visible.isNull, !visible.isEmpty else { return }
        let defaults = UserDefaults.standard
        NSColor(srgbRed: defaults.object(forKey: "selectionRed") as? Double ?? 0.1,
                green: defaults.object(forKey: "selectionGreen") as? Double ?? 0.5,
                blue: defaults.object(forKey: "selectionBlue") as? Double ?? 1,
                alpha: 1).setStroke()
        let border = NSBezierPath(rect: selection)
        border.lineWidth = 2
        border.stroke()
        NSColor.white.setFill()
        let handleSize: CGFloat = 9
        for point in session.handlePoints.map({ session.localPoint($0, in: display) }) where bounds.contains(point) {
            NSBezierPath(rect: CGRect(x: point.x - handleSize / 2, y: point.y - handleSize / 2,
                                      width: handleSize, height: handleSize)).fill()
        }
        if session.labelDisplayID == display.id {
            let size = session.pixelSize
            let showDimensions = defaults.object(forKey: "showSelectionDimensions") as? Bool ?? true
            let action = switch RegionReturnBehavior.current {
            case "edit": "edit"
            case "save": "save"
            default: "copy"
            }
            let label = session.message ?? (showDimensions
                ? "\(Int(size.width)) × \(Int(size.height)) px · Return to \(action) · Esc to cancel"
                : "Return to \(action) · Esc to cancel")
            drawLabel(label, at: CGPoint(x: max(4, selection.minX), y: max(4, selection.minY - 28)))
        }
    }

    private func drawLabel(_ text: String, at point: CGPoint) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium),
            .foregroundColor: NSColor.white,
            .backgroundColor: NSColor.black.withAlphaComponent(0.8)
        ]
        (text as NSString).draw(at: point, withAttributes: attributes)
    }

    /// The event's position in global coordinates. Drags keep coming to the view where they started,
    /// even over other displays, so points beyond this view are converted the same way.
    private func globalPoint(_ event: NSEvent) -> CGPoint {
        let local = convert(event.locationInWindow, from: nil)
        return CGPoint(x: display.frame.minX + local.x, y: display.frame.maxY - local.y)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeKey()
        window?.makeFirstResponder(self)
        session?.mouseDown(at: globalPoint(event), clickCount: event.clickCount)
    }

    override func mouseDragged(with event: NSEvent) {
        session?.mouseDragged(to: globalPoint(event))
    }

    override func mouseUp(with event: NSEvent) {
        session?.mouseUp()
    }

    override func keyDown(with event: NSEvent) {
        if session?.keyDown(event) != true { super.keyDown(with: event) }
    }

    override func cancelOperation(_ sender: Any?) { session?.cancel() }
}
