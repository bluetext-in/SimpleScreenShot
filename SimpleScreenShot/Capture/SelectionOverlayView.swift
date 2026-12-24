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
    /// The display that held the whole selection when the drag started, if one did.
    private var startHome: Display?
    /// How far past a display's edge a drag can go before the selection reaches onto the next display.
    private let snapDistance: CGFloat = 8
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
        view(for: displayID)?.needsDisplay = true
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

    /// Repaints only what changed: the old and new selection (with its border, handles and size label) on
    /// the displays they touch, and the hint when the selection appears or goes. Repainting every display
    /// in full on each mouse movement made dragging lag with several displays.
    private func invalidate(from old: CGRect) {
        for view in views {
            var dirty = CGRect.null
            for selection in [old, rect] where !selection.isEmpty {
                let local = localRect(selection, in: view.display)
                dirty = dirty.union(local.insetBy(dx: -10, dy: -10)).union(SelectionOverlayView.labelRect(for: local))
            }
            if old.isEmpty != rect.isEmpty { dirty = dirty.union(SelectionOverlayView.hintRect) }
            let visible = dirty.intersection(view.bounds)
            if !visible.isNull, !visible.isEmpty { view.setNeedsDisplay(visible) }
        }
    }

    // MARK: - Keeping the selection on the displays

    /// The point on a display nearest to `point` (the pointer never leaves the displays; this keeps any
    /// other input from dragging the selection into space no display shows).
    private func nearestPointOnDisplays(_ point: CGPoint) -> CGPoint {
        guard !displays.contains(where: { $0.frame.contains(point) }) else { return point }
        var best = point
        var bestDistance = CGFloat.greatestFiniteMagnitude
        for display in displays {
            let frame = display.frame
            let candidate = CGPoint(x: min(max(point.x, frame.minX), frame.maxX),
                                    y: min(max(point.y, frame.minY), frame.maxY))
            let distance = hypot(candidate.x - point.x, candidate.y - point.y)
            if distance < bestDistance {
                best = candidate
                bestDistance = distance
            }
        }
        return best
    }

    /// `point`, pulled back onto `home` when it is only a little past its edge, so a selection dragged to a
    /// display's edge doesn't pick up a sliver of the display next to it.
    private func snapped(_ point: CGPoint, to home: Display?) -> CGPoint {
        guard let home, !home.frame.contains(point) else { return point }
        let frame = home.frame
        let dx = max(frame.minX - point.x, 0, point.x - frame.maxX)
        let dy = max(frame.minY - point.y, 0, point.y - frame.maxY)
        guard max(dx, dy) <= snapDistance else { return point }
        return CGPoint(x: min(max(point.x, frame.minX), frame.maxX), y: min(max(point.y, frame.minY), frame.maxY))
    }

    private func clamped(_ rect: CGRect, into frame: CGRect) -> CGRect {
        let x = rect.width >= frame.width ? frame.minX : min(max(rect.minX, frame.minX), frame.maxX - rect.width)
        let y = rect.height >= frame.height ? frame.minY : min(max(rect.minY, frame.minY), frame.maxY - rect.height)
        return CGRect(x: x, y: y, width: rect.width, height: rect.height)
    }

    private func intersectsDisplay(_ rect: CGRect) -> Bool {
        displays.contains { display in
            let part = rect.intersection(display.frame)
            return !part.isNull && part.width > 0 && part.height > 0
        }
    }

    // MARK: - Mouse and keyboard

    func mouseDown(at point: CGPoint, clickCount: Int) {
        guard !isEditing else { NSSound.beep(); return }
        let old = rect
        message = nil
        removeToolbar()
        wantsCompletion = false
        startPoint = nearestPointOnDisplays(point)
        startRect = rect
        startHome = rect.isEmpty ? nil : displays.first { $0.frame.contains(rect) }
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
        invalidate(from: old)
    }

    func mouseDragged(to raw: CGPoint) {
        guard !isEditing else { return }
        let old = rect
        let pointer = nearestPointOnDisplays(raw)
        switch drag {
        case .new:
            let point = snapped(pointer, to: display(containing: startPoint))
            rect = CGRect(x: min(startPoint.x, point.x), y: min(startPoint.y, point.y),
                          width: abs(point.x - startPoint.x), height: abs(point.y - startPoint.y))
        case .move:
            let moved = startRect.offsetBy(dx: pointer.x - startPoint.x, dy: pointer.y - startPoint.y)
            if let home = startHome, home.frame.insetBy(dx: -snapDistance, dy: -snapDistance).contains(pointer) {
                // A selection on one display stays on it while the pointer does.
                rect = clamped(moved, into: home.frame)
            } else {
                let candidate = clamped(moved, into: area)
                if intersectsDisplay(candidate) { rect = candidate }
            }
        case .resize(let index):
            let point = snapped(pointer, to: startHome)
            var left = startRect.minX, right = startRect.maxX
            var bottom = startRect.minY, top = startRect.maxY
            if [0, 6, 7].contains(index) { left = min(point.x, right - 1) }
            if [2, 3, 4].contains(index) { right = max(point.x, left + 1) }
            if [0, 1, 2].contains(index) { top = max(point.y, bottom + 1) }
            if [4, 5, 6].contains(index) { bottom = min(point.y, top - 1) }
            rect = CGRect(x: left, y: bottom, width: right - left, height: top - bottom)
        }
        invalidate(from: old)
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
            let old = rect
            let step: CGFloat = flags.contains(.shift) ? 10 : 1
            let dx: CGFloat = event.keyCode == 123 ? -step : event.keyCode == 124 ? step : 0
            // Positive is down on screen (global y points up).
            let down: CGFloat = event.keyCode == 125 ? step : event.keyCode == 126 ? -step : 0
            // A selection on one display stays on it; one across displays stays within them.
            let bounds = singleDisplay?.frame ?? area
            let target: CGRect
            if flags.contains(.option) {
                // Resize from the bottom-right corner, keeping the top-left in place.
                let width = min(max(rect.width + dx, 2), bounds.maxX - rect.minX)
                let height = min(max(rect.height + down, 2), rect.maxY - bounds.minY)
                target = CGRect(x: rect.minX, y: rect.maxY - height, width: width, height: height)
            } else {
                target = clamped(rect.offsetBy(dx: dx, dy: -down), into: bounds)
            }
            guard intersectsDisplay(target) else { NSSound.beep(); return true }
            rect = target
            removeToolbar()
            requestToolbar()
            invalidate(from: old)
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

    /// Where each display's part of the selection goes in the selection image. Each part is cut at its
    /// display's own resolution and placed at whole-pixel positions on a grid of the highest resolution among
    /// them, so parts from displays with that resolution are copied 1:1 (nothing blurs) and the image matches
    /// the selection's size on screen. Parts thinner than half a pixel are left out.
    private struct Plan {
        struct Part {
            let display: Display
            let frame: CGRect
            /// In the display's image (pixels).
            let crop: CGRect
            /// In the selection image (pixels, top-left origin).
            let placement: CGRect
        }
        let size: CGSize
        let parts: [Part]
    }

    private func pixelScale(of display: Display) -> CGFloat {
        if let image = images[display.id], display.frame.width > 0 { return CGFloat(image.width) / display.frame.width }
        return display.scale
    }

    private func plan() -> Plan? {
        var cuts: [(display: Display, frame: CGRect, crop: CGRect, scale: CGFloat)] = []
        for display in displays {
            let part = rect.intersection(display.frame)
            guard !part.isNull, part.width > 0, part.height > 0 else { continue }
            let scale = pixelScale(of: display)
            guard part.width * scale >= 0.5, part.height * scale >= 0.5 else { continue }
            let imageSize = images[display.id].map { CGSize(width: $0.width, height: $0.height) }
                ?? CGSize(width: display.frame.width * scale, height: display.frame.height * scale)
            guard let crop = CaptureGeometry.pixelRect(selection: localRect(part, in: display),
                                                       screenSize: display.frame.size, imageSize: imageSize) else { continue }
            cuts.append((display, part, crop, scale))
        }
        guard let first = cuts.first else { return nil }
        if cuts.count == 1 {
            return Plan(size: first.crop.size, parts: [Plan.Part(display: first.display, frame: first.frame, crop: first.crop,
                                                                 placement: CGRect(origin: .zero, size: first.crop.size))])
        }
        let union = cuts.dropFirst().reduce(first.frame) { $0.union($1.frame) }
        let highest = cuts.map(\.scale).max() ?? 2
        // Very large selections are scaled down, like All Displays.
        let scale = min(highest, CaptureGeometry.maxStitchedDimension / max(union.width, union.height))
        var size = CGSize.zero
        let parts = cuts.map { cut in
            let factor = scale / cut.scale
            let placement = CGRect(x: ((cut.frame.minX - union.minX) * scale).rounded(),
                                   y: ((union.maxY - cut.frame.maxY) * scale).rounded(),
                                   width: (cut.crop.width * factor).rounded(),
                                   height: (cut.crop.height * factor).rounded())
            size = CGSize(width: max(size.width, placement.maxX), height: max(size.height, placement.maxY))
            return Plan.Part(display: cut.display, frame: cut.frame, crop: cut.crop, placement: placement)
        }
        return Plan(size: size, parts: parts)
    }

    /// The selection image, and where each display's part of it is.
    private func selectionCut() -> (image: CGImage, pieces: [Piece])? {
        guard hasImagesForSelection, let plan = plan() else { return nil }
        var crops: [CGImage] = []
        for part in plan.parts {
            guard let image = images[part.display.id], let cropped = image.cropping(to: part.crop) else { return nil }
            crops.append(cropped)
        }
        let pieces = plan.parts.map { Piece(display: $0.display, frame: $0.frame, imageRect: $0.placement) }
        if crops.count == 1 { return (crops[0], pieces) }
        guard plan.size.width >= 1, plan.size.height >= 1,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: Int(plan.size.width), height: Int(plan.size.height),
                                      bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        for (part, crop) in zip(plan.parts, crops) {
            // CGContext has a bottom-left origin; placements have a top-left one.
            context.draw(crop, in: CGRect(x: part.placement.minX, y: plan.size.height - part.placement.maxY,
                                          width: part.placement.width, height: part.placement.height))
        }
        guard let image = context.makeImage() else { return nil }
        return (image, pieces)
    }

    /// The size the captured image will have, for the label (the same plan as the image itself).
    var pixelSize: CGSize { plan()?.size ?? .zero }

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
            invalidate(from: rect)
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
            invalidate(from: rect)
            return
        }
        if message != nil {
            message = nil
            invalidate(from: rect)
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
        invalidate(from: rect)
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

    /// Where the "Drag to select" hint is drawn.
    static let hintRect = CGRect(x: 12, y: 12, width: 520, height: 36)

    /// Where the size label is drawn for a selection (local coordinates), with room for its longest text.
    static func labelRect(for selection: CGRect) -> CGRect {
        CGRect(x: max(4, selection.minX) - 4, y: max(4, selection.minY - 28) - 4, width: 560, height: 30)
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach { removeTrackingArea($0) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
                                       owner: self))
    }

    // Cursor rects only apply in the key window, and only one display's overlay is key at a time, so the
    // crosshair is also set as the pointer moves over any overlay (an arrow over the toolbar).
    override func mouseEntered(with event: NSEvent) { updateCursor(for: event) }
    override func mouseMoved(with event: NSEvent) { updateCursor(for: event) }

    private func updateCursor(for event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let overToolbar = subviews.contains { $0 is NSHostingView<RegionAnnotationToolbar> && $0.frame.contains(point) }
        (overToolbar ? NSCursor.arrow : NSCursor.crosshair).set()
    }

    private var drawnImage: (source: CGImage, image: NSImage)?

    override func draw(_ dirtyRect: NSRect) {
        guard let session else { return }
        if let image = session.image(for: display.id) {
            if drawnImage?.source !== image { drawnImage = (image, NSImage(cgImage: image, size: bounds.size)) }
            drawnImage?.image.draw(in: bounds, from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: nil)
        } else {
            // Almost, but not fully, transparent: the window server passes clicks on fully transparent pixels
            // to the window below, and the live screen must not take clicks while the images are on their way.
            NSColor.black.withAlphaComponent(0.01).set()
            dirtyRect.fill(using: .copy)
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
