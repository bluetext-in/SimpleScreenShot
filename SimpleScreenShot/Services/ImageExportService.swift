import AppKit
import ImageIO
import UniformTypeIdentifiers

enum ImageExportError: LocalizedError {
    case renderingFailed
    case encodingFailed
    case clipboardFailed
    case missingDestination

    var errorDescription: String? {
        switch self {
        case .renderingFailed: "The screenshot could not be rendered."
        case .encodingFailed: "The screenshot could not be encoded in the selected format."
        case .clipboardFailed: "The screenshot could not be copied to the clipboard."
        case .missingDestination: "The save panel did not provide a destination."
        }
    }
}

enum ScreenshotFormat: String {
    case png = "PNG"
    case jpeg = "JPEG"
    case pdf = "PDF"

    var contentType: UTType {
        switch self {
        case .png: .png
        case .jpeg: .jpeg
        case .pdf: .pdf
        }
    }
}

@MainActor
enum ImageExportService {
    static func render(document: AnnotationDocument) throws -> CGImage {
        let crop = document.cropRect
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: Int(crop.width), height: Int(crop.height),
                                      bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw ImageExportError.renderingFailed
        }
        context.translateBy(x: 0, y: crop.height)
        context.scaleBy(x: 1, y: -1)
        context.translateBy(x: -crop.minX, y: -crop.minY)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        defer { NSGraphicsContext.restoreGraphicsState() }
        try AnnotationRenderer.draw(document)
        guard let result = context.makeImage() else { throw ImageExportError.renderingFailed }
        return result
    }

    static func copy(document: AnnotationDocument, pasteboard: NSPasteboard = .general) throws {
        let revision = document.revision
        let image = try render(document: document)
        let nsImage = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
        pasteboard.clearContents()
        guard pasteboard.writeObjects([nsImage]) else { throw ImageExportError.clipboardFailed }
        document.markExported(ifRevisionMatches: revision)
    }

    static func save(document: AnnotationDocument) async throws -> URL? {
        let selector = ExportFormatSelector()
        let panel = NSSavePanel()
        let folder = try SaveLocationService.accessFolder()
        defer { folder?.stopAccessingSecurityScopedResource() }
        panel.directoryURL = folder
        panel.title = "Save Screenshot"
        panel.canCreateDirectories = true
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        switch UserDefaults.standard.string(forKey: "filenameFormat") {
        case "compact": formatter.dateFormat = "yyyyMMdd_HHmmss"
        case "dateOnly": formatter.dateFormat = "yyyy-MM-dd"
        default: formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        }
        panel.nameFieldStringValue = "Screenshot_\(formatter.string(from: document.screenshot.capturedAt)).png"
        let popup = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 140, height: 26), pullsDown: false)
        popup.addItems(withTitles: ["PNG", "JPEG", "PDF"])
        popup.target = selector
        popup.action = #selector(ExportFormatSelector.changed(_:))
        selector.panel = panel
        panel.accessoryView = popup
        let defaultFormat = UserDefaults.standard.string(forKey: "defaultImageFormat") ?? "PNG"
        popup.selectItem(withTitle: defaultFormat)
        if popup.indexOfSelectedItem < 0 { popup.selectItem(at: 0) }
        selector.changed(popup)
        guard panel.runModal() == .OK else { return nil }
        guard let url = panel.url else { throw ImageExportError.missingDestination }
        let revision = document.revision
        let image = try render(document: document)
        let format = selector.format
        let quality = UserDefaults.standard.object(forKey: "jpegQuality") as? Double ?? 0.9
        try await Task.detached(priority: .userInitiated) {
            let data = try encode(image, format: format, quality: quality)
            try data.write(to: url, options: .atomic)
        }.value
        document.markExported(ifRevisionMatches: revision)
        return url
    }

    nonisolated static func encode(_ image: CGImage, format: ScreenshotFormat, quality: Double = 0.9) throws -> Data {
        let data = NSMutableData()
        switch format {
        case .png, .jpeg:
            let type = format == .png ? UTType.png : UTType.jpeg
            guard let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else {
                throw ImageExportError.encodingFailed
            }
            let properties: CFDictionary? = format == .jpeg
                ? [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary : nil
            CGImageDestinationAddImage(destination, image, properties)
            guard CGImageDestinationFinalize(destination) else { throw ImageExportError.encodingFailed }
        case .pdf:
            var bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
            guard let consumer = CGDataConsumer(data: data),
                  let context = CGContext(consumer: consumer, mediaBox: &bounds, nil) else {
                throw ImageExportError.encodingFailed
            }
            context.beginPDFPage(nil)
            context.draw(image, in: bounds)
            context.endPDFPage()
            context.closePDF()
        }
        return data as Data
    }
}

private final class ExportFormatSelector: NSObject {
    var format: ScreenshotFormat = .png
    weak var panel: NSSavePanel?

    @objc func changed(_ sender: NSPopUpButton) {
        format = ScreenshotFormat(rawValue: sender.titleOfSelectedItem ?? "") ?? .png
        let type = format.contentType
        panel?.allowedContentTypes = [type]
        if let panel, let ext = type.preferredFilenameExtension {
            let base = (panel.nameFieldStringValue as NSString).deletingPathExtension
            panel.nameFieldStringValue = "\(base).\(ext)"
        }
    }
}
