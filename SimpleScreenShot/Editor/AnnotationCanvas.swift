import AppKit
import Observation
import SwiftUI

struct AnnotationCanvas: NSViewRepresentable {
    let document: AnnotationDocument
    /// See `AnnotationCanvasView.viewport`.
    var viewport: CGRect?
    var onConfirm: (() -> Void)?
    var onCancel: (() -> Void)?
    var onCopy: (() -> Void)?

    func makeNSView(context: Context) -> AnnotationCanvasView {
        AnnotationCanvasView(document: document, viewport: viewport,
                             onConfirm: onConfirm, onCancel: onCancel, onCopy: onCopy)
    }

    func updateNSView(_ view: AnnotationCanvasView, context: Context) {
        _ = document.annotations
        _ = document.selectedID
        _ = document.tool
        _ = document.cropRect
        _ = document.zoom
        _ = document.pan
        view.needsDisplay = true
    }
}

@MainActor
final class AnnotationCanvasView: NSView {
    private let document: AnnotationDocument
    /// When set, the canvas shows exactly this part of the image (image pixels, top-left origin) and fills
    /// its bounds with it, with no fitting, zoom or pan. Region selections that span displays use one canvas
    /// per display, each showing its own part; drags that leave a canvas carry on into the image beyond it.
    private let viewport: CGRect?
    private let onConfirm: (() -> Void)?
    private let onCancel: (() -> Void)?
    private let onCopy: (() -> Void)?
    private var start: CGPoint?
    private var initial: [Annotation] = []
    private var activeID: UUID?
    private var didDrag = false
    private var resizing = false
    private var cropSelection: CGRect?

    init(document: AnnotationDocument, viewport: CGRect? = nil, onConfirm: (() -> Void)? = nil,
         onCancel: (() -> Void)? = nil, onCopy: (() -> Void)? = nil) {
        self.document = document
        self.viewport = viewport.flatMap { $0.width > 0 && $0.height > 0 ? $0 : nil }
        self.onConfirm = onConfirm
        self.onCancel = onCancel
        self.onCopy = onCopy
        super.init(frame: .zero)
        // macOS 14+ no longer clips subviews to their bounds by default; without this a
        // zoomed image paints over the toolbar and header around the canvas.
        clipsToBounds = true
        observeChanges()
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    private func observeChanges() {
        withObservationTracking {
            _ = document.annotations
            _ = document.selectedID
            _ = document.cropRect
            _ = document.zoom
            _ = document.pan
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.needsDisplay = true
                self.observeChanges()
            }
        }
    }

    private var imageRect: CGRect {
        if let viewport {
            // Where the crop would be drawn so that `viewport` lands exactly on the bounds.
            let sx = bounds.width / viewport.width, sy = bounds.height / viewport.height
            let crop = document.cropRect
            return CGRect(x: (crop.minX - viewport.minX) * sx, y: (crop.minY - viewport.minY) * sy,
                          width: crop.width * sx, height: crop.height * sy)
        }
        let size = document.cropRect.size
        let scale = min(bounds.width / size.width, bounds.height / size.height) * document.zoom
        let fitted = CGSize(width: size.width * scale, height: size.height * scale)
        return CGRect(x: (bounds.width - fitted.width) / 2 + document.pan.x,
                      y: (bounds.height - fitted.height) / 2 + document.pan.y,
                      width: fitted.width, height: fitted.height)
    }

    /// Image pixels per view point at the current zoom. Click targets and outlines are multiplied by it, so
    /// they keep the same size on screen however much the image is shrunk or zoomed.
    private var pixelsPerPoint: CGFloat {
        let rect = imageRect
        return rect.width > 0 ? document.cropRect.width / rect.width : 1
    }

    /// How much larger than their nominal size new annotations are made (stroke, text, blur, pixelation).
    /// A capture shown smaller than its own size (full screen, all displays: often a tenth or less) would
    /// otherwise get lines and text several times thinner and smaller than on a region capture, which
    /// looks as if the tools did nothing. 1 when the image is shown at its own size or larger.
    private var annotationScale: CGFloat {
        let size = document.cropRect.size
        guard bounds.width > 0, bounds.height > 0, size.width > 0, size.height > 0 else { return 1 }
        // View points per image pixel when the image fits the canvas (zoom 1), or as fixed by the viewport.
        let fit = viewport.map { bounds.width / $0.width } ?? min(bounds.width / size.width, bounds.height / size.height)
        let backing = window?.backingScaleFactor ?? 2
        let scale = 1 / (fit * backing)
        return scale.isFinite ? max(1, scale) : 1
    }

    /// A smaller copy of the screenshot for drawing on screen, when it is shown much smaller than its own
    /// size. Resampling a full-screen or all-displays capture (tens of megapixels) on every mouse movement
    /// made drawing and cropping lag. Copy and Save always use the original.
    private var displayCopy: (scale: CGFloat, image: CGImage)?

    private func displayImage(forViewScale viewScale: CGFloat) -> CGImage? {
        let backing = window?.backingScaleFactor ?? 2
        let needed = viewScale * backing  // device pixels per image pixel
        guard needed > 0, needed.isFinite else { return nil }
        // Powers of two, rounded up, so the copy is never blurrier than the screen and small zoom or
        // window size changes reuse it.
        let scale = pow(2, ceil(log2(needed)))
        guard scale < 1 else { return nil }
        if let displayCopy, displayCopy.scale == scale { return displayCopy.image }
        let original = document.screenshot.image
        let width = max(1, Int((CGFloat(original.width) * scale).rounded(.up)))
        let height = max(1, Int((CGFloat(original.height) * scale).rounded(.up)))
        let space = original.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)
        guard let space,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                ?? CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                             space: CGColorSpace(name: CGColorSpace.sRGB)!,
                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(original, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let image = context.makeImage() else { return nil }
        displayCopy = (scale, image)
        return image
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        bounds.fill()
        let rect = imageRect
        guard rect.width > 0, let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        context.clip(to: rect.intersection(bounds))
        context.translateBy(x: rect.minX, y: rect.minY)
        context.scaleBy(x: rect.width / document.cropRect.width,
                        y: rect.height / document.cropRect.height)
        context.translateBy(x: -document.cropRect.minX, y: -document.cropRect.minY)
        do {
            // Also skip an effect that another canvas of the same document is dragging right now.
            try AnnotationRenderer.draw(document, skippingEffectID: didDrag ? activeID : document.draggedAnnotationID,
                                        baseImage: displayImage(forViewScale: rect.width / document.cropRect.width))
        } catch {
            NSColor.systemRed.setFill()
            NSBezierPath(rect: document.cropRect).fill()
            let description = error.localizedDescription
            if document.renderError != description {
                DispatchQueue.main.async { self.document.renderError = description }
            }
        }
        if let selected = document.annotations.first(where: { $0.id == document.selectedID }) {
            let unit = document.cropRect.width / rect.width  // image pixels per view point
            let border = NSBezierPath(rect: selected.bounds.insetBy(dx: -6 * unit, dy: -6 * unit))
            NSColor.controlAccentColor.setStroke()
            border.lineWidth = 2 * unit
            border.setLineDash([6 * unit, 4 * unit], count: 2, phase: 0)
            border.stroke()
            let handle = selected.bounds
            let size = 10 * document.cropRect.width / rect.width
            NSColor.controlAccentColor.setFill()
            NSBezierPath(rect: CGRect(x: handle.maxX - size / 2, y: handle.maxY - size / 2,
                                      width: size, height: size)).fill()
        }
        if let cropSelection {
            NSColor.controlAccentColor.setStroke()
            let border = NSBezierPath(rect: cropSelection)
            border.lineWidth = 2 * document.cropRect.width / rect.width
            border.stroke()
        }
        context.restoreGState()
    }

    private func imagePoint(_ event: NSEvent, clamp: Bool = false) -> CGPoint? {
        let point = convert(event.locationInWindow, from: nil)
        let rect = imageRect
        guard rect.width > 0, clamp || rect.contains(point) else { return nil }
        let x = min(max(point.x, rect.minX), rect.maxX)
        let y = min(max(point.y, rect.minY), rect.maxY)
        return CGPoint(x: document.cropRect.minX + (x - rect.minX) * document.cropRect.width / rect.width,
                       y: document.cropRect.minY + (y - rect.minY) * document.cropRect.height / rect.height)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        // A crop may start beside the image (wide captures leave space above and below it), which makes
        // cropping right up to an edge easy; other tools start only on the image.
        guard let point = imagePoint(event, clamp: document.tool == .crop) else { return }
        start = point
        initial = document.annotations
        didDrag = false
        resizing = false
        activeID = nil
        if document.tool == .select || document.tool == .eraser {
            if document.tool == .select,
               let selected = document.annotations.first(where: { $0.id == document.selectedID }) {
                let tolerance = 10 * pixelsPerPoint
                if abs(point.x - selected.bounds.maxX) <= tolerance &&
                    abs(point.y - selected.bounds.maxY) <= tolerance {
                    activeID = selected.id
                    resizing = true
                    return
                }
            }
            // 12 points around each annotation on screen, whatever the image's scale.
            let reach = 12 * pixelsPerPoint
            let hit = document.annotations.last { $0.bounds.insetBy(dx: -reach, dy: -reach).contains(point) }
            document.selectedID = hit?.id
            if document.tool == .eraser { document.deleteSelected() }
            else if event.clickCount == 2, let hit, hit.tool == .text {
                if let text = promptForText(initial: hit.text), !text.isEmpty,
                   let index = document.annotations.firstIndex(where: { $0.id == hit.id }) {
                    var annotations = document.annotations
                    annotations[index].text = text
                    document.commit(annotations)
                }
                start = nil
            } else { activeID = hit?.id }
        } else if document.tool == .crop {
            cropSelection = CGRect(origin: point, size: .zero)
        } else if document.tool == .text {
            if let text = promptForText(initial: ""), !text.isEmpty {
                let annotation = makeAnnotation(points: [point], text: text)
                document.commit(document.annotations + [annotation])
                document.selectedID = annotation.id
            }
            start = nil
        } else {
            let annotation = makeAnnotation(points: [point, point])
            activeID = annotation.id
            document.selectedID = nil
            document.preview(initial + [annotation])
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start, let point = imagePoint(event, clamp: true) else { return }
        if document.tool == .crop {
            cropSelection = CGRect(x: min(start.x, point.x), y: min(start.y, point.y),
                                   width: abs(point.x - start.x), height: abs(point.y - start.y))
            needsDisplay = true
            return
        }
        guard let activeID,
              let index = document.annotations.firstIndex(where: { $0.id == activeID }) else { return }
        didDrag = true
        document.draggedAnnotationID = activeID
        var annotations = document.annotations
        if document.tool == .select, let original = initial.first(where: { $0.id == activeID }) {
            if resizing {
                let bounds = original.bounds
                let sx = max(0.05, (bounds.width + point.x - start.x) / max(bounds.width, 1))
                let sy = max(0.05, (bounds.height + point.y - start.y) / max(bounds.height, 1))
                annotations[index].points = original.points.map {
                    var x = bounds.minX + ($0.x - bounds.minX) * sx
                    var y = bounds.minY + ($0.y - bounds.minY) * sy
                    if bounds.width == 0, bounds.height > 0 {
                        x += ($0.y - bounds.minY) / bounds.height * max(point.x - start.x, 0)
                    }
                    if bounds.height == 0, bounds.width > 0 {
                        y += ($0.x - bounds.minX) / bounds.width * max(point.y - start.y, 0)
                    }
                    return CGPoint(x: x, y: y)
                }
                if original.tool == .text { annotations[index].fontSize = max(1, original.fontSize * sy) }
            } else {
                var dx = point.x - start.x
                var dy = point.y - start.y
                if original.tool == .blur || original.tool == .pixelate {
                    dx = min(max(dx, -original.bounds.minX),
                             CGFloat(document.screenshot.pixelWidth) - original.bounds.maxX)
                    dy = min(max(dy, -original.bounds.minY),
                             CGFloat(document.screenshot.pixelHeight) - original.bounds.maxY)
                }
                annotations[index].points = original.points.map { CGPoint(x: $0.x + dx, y: $0.y + dy) }
            }
        } else if document.tool == .pencil || document.tool == .highlighter {
            annotations[index].points.append(point)
        } else {
            annotations[index].points = [start, point]
        }
        document.preview(annotations, markDirty: true)
    }

    override func mouseUp(with event: NSEvent) {
        if document.tool == .crop {
            if let cropSelection, cropSelection.width >= 2, cropSelection.height >= 2 {
                document.crop(to: cropSelection)
            } else {
                NSSound.beep()
            }
            cropSelection = nil
            start = nil
            needsDisplay = true
            return
        }
        guard start != nil, activeID != nil else { start = nil; return }
        if didDrag {
            if let current = document.annotations.first(where: { $0.id == activeID }),
               (current.tool == .blur || current.tool == .pixelate),
               (current.bounds.width < 2 || current.bounds.height < 2) {
                document.preview(initial)
                NSSound.beep()
            } else {
                document.commit(document.annotations, previous: initial)
            }
        } else if document.tool != .select {
            document.preview(initial)
        }
        self.activeID = nil
        document.draggedAnnotationID = nil
        start = nil
        didDrag = false
        needsDisplay = true
    }

    override func scrollWheel(with event: NSEvent) {
        guard viewport == nil, document.zoom > 1 else { return }
        let rect = imageRect
        let maxX = max(0, (rect.width - bounds.width) / 2)
        let maxY = max(0, (rect.height - bounds.height) / 2)
        document.pan = CGPoint(x: min(max(document.pan.x + event.scrollingDeltaX, -maxX), maxX),
                               y: min(max(document.pan.y - event.scrollingDeltaY, -maxY), maxY))
    }

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags.contains(.command), !flags.contains(.option), !flags.contains(.control), event.keyCode == 6 {
            if flags.contains(.shift) { document.redo() } else { document.undo() }
        } else if flags.intersection([.command, .shift, .option, .control]) == .command,
                  event.charactersIgnoringModifiers?.lowercased() == "c", let onCopy {
            onCopy()
        } else if flags.isEmpty, (event.keyCode == 36 || event.keyCode == 76), let onConfirm {
            onConfirm()
        } else if flags.isEmpty, event.keyCode == 53, let onCancel {
            onCancel()
        } else if event.keyCode == 51 || event.keyCode == 117 {
            document.deleteSelected()
        } else {
            super.keyDown(with: event)
        }
    }

    private func makeAnnotation(points: [CGPoint], text: String = "") -> Annotation {
        let scale = annotationScale
        return Annotation(id: UUID(), tool: document.tool, points: points, color: document.color,
                          thickness: document.thickness * scale, fontSize: document.fontSize * scale, text: text,
                          effectScale: scale)
    }

    private func promptForText(initial: String) -> String? {
        let alert = NSAlert()
        if window?.level == .screenSaver { alert.window.level = .screenSaver }
        alert.messageText = "Text Annotation"
        alert.informativeText = "Enter the text to add to the screenshot."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        field.stringValue = initial
        alert.accessoryView = field
        alert.addButton(withTitle: "Add")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn ? field.stringValue : nil
    }
}

@MainActor
enum AnnotationRenderer {
    /// Draws the screenshot and its annotations in image coordinates. `baseImage` is a smaller copy of the
    /// screenshot to draw instead of the original (on screen only); it is stretched to the original's size.
    static func draw(_ document: AnnotationDocument, skippingEffectID: UUID? = nil, baseImage: CGImage? = nil) throws {
        let image = document.screenshot.image
        let size = CGSize(width: image.width, height: image.height)
        NSImage(cgImage: baseImage ?? image, size: size)
            .draw(in: CGRect(origin: .zero, size: size), from: .zero, operation: .copy,
                  fraction: 1, respectFlipped: true, hints: nil)
        for annotation in document.annotations {
            guard let first = annotation.points.first, let last = annotation.points.last else { continue }
            if annotation.tool == .blur || annotation.tool == .pixelate {
                if annotation.id == skippingEffectID {
                    NSColor.controlAccentColor.setStroke()
                    NSBezierPath(rect: annotation.bounds).stroke()
                } else {
                    let effect = try document.effectImage(for: annotation)
                    let rect = annotation.bounds.standardized.integral
                        .intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
                    NSImage(cgImage: effect, size: rect.size)
                        .draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1,
                              respectFlipped: true, hints: nil)
                }
                continue
            }
            if annotation.tool == .text {
                (annotation.text as NSString).draw(at: first, withAttributes: [
                    .font: NSFont.systemFont(ofSize: annotation.fontSize),
                    .foregroundColor: annotation.color
                ])
                continue
            }
            let path: NSBezierPath
            switch annotation.tool {
            case .rectangle: path = NSBezierPath(rect: annotation.bounds)
            case .ellipse: path = NSBezierPath(ovalIn: annotation.bounds)
            default:
                path = NSBezierPath()
                path.move(to: first)
                for point in annotation.points.dropFirst() { path.line(to: point) }
                if annotation.tool == .arrow {
                    let angle = atan2(last.y - first.y, last.x - first.x)
                    let length = max(14, annotation.thickness * 4)
                    path.move(to: CGPoint(x: last.x - length * cos(angle - .pi / 6),
                                          y: last.y - length * sin(angle - .pi / 6)))
                    path.line(to: last)
                    path.line(to: CGPoint(x: last.x - length * cos(angle + .pi / 6),
                                          y: last.y - length * sin(angle + .pi / 6)))
                }
            }
            path.lineWidth = annotation.tool == .highlighter ? annotation.thickness * 4 : annotation.thickness
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            (annotation.tool == .highlighter ? annotation.color.withAlphaComponent(0.3) : annotation.color).setStroke()
            path.stroke()
        }
    }
}
