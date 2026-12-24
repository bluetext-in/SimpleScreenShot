import AppKit
import CoreImage
import Observation

enum AnnotationTool: String, CaseIterable, Identifiable {
    case select, arrow, line, rectangle, ellipse, pencil, highlighter, text, blur, pixelate, eraser, crop
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    /// Short label shown under the tool icon.
    var caption: String {
        switch self {
        case .select: "Select"
        case .arrow: "Arrow"
        case .line: "Line"
        case .rectangle: "Box"
        case .ellipse: "Oval"
        case .pencil: "Pen"
        case .highlighter: "Marker"
        case .text: "Text"
        case .blur: "Blur"
        case .pixelate: "Pixelate"
        case .eraser: "Erase"
        case .crop: "Crop"
        }
    }
    /// Longer description shown as a tooltip.
    var hint: String {
        switch self {
        case .select: "Select: click an annotation to move, resize or delete it"
        case .arrow: "Arrow: drag to draw an arrow"
        case .line: "Line: drag to draw a straight line"
        case .rectangle: "Box: drag to draw a rectangle"
        case .ellipse: "Oval: drag to draw an ellipse"
        case .pencil: "Pen: draw freehand"
        case .highlighter: "Marker: highlight an area with a translucent stroke"
        case .text: "Text: click to add a text label"
        case .blur: "Blur: drag over private information to blur it"
        case .pixelate: "Pixelate: drag over private information to pixelate it"
        case .eraser: "Erase: click an annotation to remove it"
        case .crop: "Crop: drag to keep only part of the image"
        }
    }
    var symbol: String {
        switch self {
        case .select: "cursorarrow"
        case .arrow: "arrow.up.right"
        case .line: "line.diagonal"
        case .rectangle: "rectangle"
        case .ellipse: "circle"
        case .pencil: "pencil.tip"
        case .highlighter: "highlighter"
        case .text: "textformat"
        case .blur: "drop"
        case .pixelate: "square.grid.3x3"
        case .eraser: "eraser"
        case .crop: "crop"
        }
    }
}

struct Annotation: Identifiable {
    let id: UUID
    let tool: AnnotationTool
    var points: [CGPoint]
    let color: NSColor
    let thickness: CGFloat
    var fontSize: CGFloat
    var text: String
    /// How much stronger than nominal a blur or pixelation is. Like stroke width and text size, it grows on
    /// captures the editor shows shrunk (full screen, all displays), so the effect looks the same as on a
    /// region capture instead of nearly invisible.
    var effectScale: CGFloat = 1

    var bounds: CGRect {
        guard let first = points.first else { return .zero }
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for point in points.dropFirst() {
            minX = min(minX, point.x); maxX = max(maxX, point.x)
            minY = min(minY, point.y); maxY = max(maxY, point.y)
        }
        if tool == .text {
            let size = (text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: fontSize)])
            maxX = max(maxX, minX + size.width)
            maxY = max(maxY, minY + size.height)
        }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}

@MainActor @Observable
final class AnnotationDocument: Identifiable {
    private struct EditingState {
        let annotations: [Annotation]
        let crop: CGRect
    }

    let id = UUID()
    let screenshot: CapturedScreenshot
    var tool: AnnotationTool = .select
    var color: NSColor
    var thickness: CGFloat
    var fontSize: CGFloat
    private(set) var annotations: [Annotation] = []
    private(set) var cropRect: CGRect
    var selectedID: UUID?
    var zoom: CGFloat = 1
    var pan: CGPoint = .zero
    var renderError: String?
    var feedback: String?
    var feedbackIsError = false
    private(set) var hasUnexportedChanges = false
    private(set) var revision: UInt64 = 0
    /// The Screenshot History entry this image came from or was stored as, if any. Lets the editor say
    /// truthfully whether closing it loses only the annotations or the screenshot itself.
    @ObservationIgnored var historyEntryID: UUID?
    /// The blur or pixelation being dragged on a canvas right now, so other canvases showing this document
    /// (one per display for a region that spans displays) draw its outline instead of recomputing it.
    @ObservationIgnored var draggedAnnotationID: UUID?
    @ObservationIgnored private var effectCache: [UUID: (CGRect, CGImage)] = [:]
    @ObservationIgnored private let imageContext = CIContext(options: nil)
    private var undoStack: [EditingState] = []
    private var redoStack: [EditingState] = []
    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    init(screenshot: CapturedScreenshot) {
        self.screenshot = screenshot
        cropRect = CGRect(x: 0, y: 0, width: screenshot.pixelWidth, height: screenshot.pixelHeight)
        let defaults = UserDefaults.standard
        color = NSColor(
            red: defaults.object(forKey: "annotationRed") as? Double ?? 1,
            green: defaults.object(forKey: "annotationGreen") as? Double ?? 0.23,
            blue: defaults.object(forKey: "annotationBlue") as? Double ?? 0.19,
            alpha: 1
        )
        thickness = defaults.object(forKey: "annotationThickness") as? Double ?? 4
        fontSize = defaults.object(forKey: "annotationFontSize") as? Double ?? 28
    }

    func commit(_ updated: [Annotation], previous: [Annotation]? = nil) {
        clearMessages()
        hasUnexportedChanges = true
        revision &+= 1
        undoStack.append(EditingState(annotations: previous ?? annotations, crop: cropRect))
        redoStack.removeAll()
        annotations = updated
        pruneEffects()
    }

    func preview(_ updated: [Annotation], markDirty: Bool = false) {
        clearMessages()
        if markDirty { hasUnexportedChanges = true }
        revision &+= 1
        annotations = updated
    }

    func undo() {
        guard let previous = undoStack.popLast() else { return }
        clearMessages()
        hasUnexportedChanges = true
        revision &+= 1
        redoStack.append(EditingState(annotations: annotations, crop: cropRect))
        if cropRect != previous.crop { zoom = 1; pan = .zero }
        annotations = previous.annotations
        cropRect = previous.crop
        pruneEffects()
        selectedID = nil
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        clearMessages()
        hasUnexportedChanges = true
        revision &+= 1
        undoStack.append(EditingState(annotations: annotations, crop: cropRect))
        if cropRect != next.crop { zoom = 1; pan = .zero }
        annotations = next.annotations
        cropRect = next.crop
        pruneEffects()
        selectedID = nil
    }

    func deleteSelected() {
        guard let selectedID, annotations.contains(where: { $0.id == selectedID }) else { return }
        commit(annotations.filter { $0.id != selectedID })
        self.selectedID = nil
    }

    func crop(to rect: CGRect) {
        let cropped = rect.standardized.integral.intersection(cropRect)
        guard cropped.width >= 2, cropped.height >= 2 else { return }
        clearMessages()
        hasUnexportedChanges = true
        revision &+= 1
        undoStack.append(EditingState(annotations: annotations, crop: cropRect))
        redoStack.removeAll()
        cropRect = cropped
        selectedID = nil
        zoom = 1
        pan = .zero
    }

    func effectImage(for annotation: Annotation) throws -> CGImage {
        let image = screenshot.image
        let rect = annotation.bounds.standardized.integral
            .intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard rect.width >= 1, rect.height >= 1 else { throw AnnotationRenderError.invalidEffect }
        if let cached = effectCache[annotation.id], cached.0 == rect { return cached.1 }
        let source = CIImage(cgImage: image).clampedToExtent()
        let processed: CIImage
        let strength = max(1, annotation.effectScale)
        if annotation.tool == .blur {
            processed = source.applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 12 * strength])
        } else {
            processed = source.applyingFilter("CIPixellate", parameters: [kCIInputScaleKey: 18 * strength])
        }
        let ciRect = CGRect(x: rect.minX, y: CGFloat(image.height) - rect.maxY,
                            width: rect.width, height: rect.height)
        guard let result = imageContext.createCGImage(processed, from: ciRect) else {
            throw AnnotationRenderError.effectFailed
        }
        effectCache[annotation.id] = (rect, result)
        return result
    }

    private func pruneEffects() {
        let ids = Set(annotations.map(\.id))
        effectCache = effectCache.filter { ids.contains($0.key) }
    }

    private func clearMessages() {
        renderError = nil
        feedback = nil
    }

    func markExported(ifRevisionMatches exportedRevision: UInt64) {
        if revision == exportedRevision { hasUnexportedChanges = false }
    }
}

enum AnnotationRenderError: LocalizedError {
    case invalidEffect
    case effectFailed

    var errorDescription: String? {
        switch self {
        case .invalidEffect: "A blur or pixelation area is invalid."
        case .effectFailed: "A blur or pixelation effect could not be rendered. The image was not exported."
        }
    }
}
