import AppKit
import Carbon
import PDFKit
import SwiftUI

@main
struct IntegrationChecks {
    @MainActor static func main() async throws {
        guard let pixelRect = CaptureGeometry.pixelRect(
            selection: CGRect(x: 0.1, y: 3.2, width: 10.3, height: 5.4),
            screenSize: CGSize(width: 100, height: 80),
            imageSize: CGSize(width: 200, height: 160)
        ), pixelRect == CGRect(x: 0, y: 6, width: 21, height: 12) else {
            fatalError("Retina selection conversion failed")
        }
        guard CaptureGeometry.pixelRect(selection: CGRect(x: 100, y: 0, width: 3, height: 2),
                                        screenSize: CGSize(width: 100, height: 80),
                                        imageSize: CGSize(width: 200, height: 160)) == nil else {
            fatalError("Out-of-display selection was not rejected")
        }
        guard CaptureGeometry.pixelRect(selection: CGRect(x: 0, y: 0, width: 0, height: 2),
                                        screenSize: CGSize(width: 100, height: 80),
                                        imageSize: CGSize(width: 200, height: 160)) == nil,
              CaptureGeometry.pixelRect(selection: CGRect(x: 0, y: 0, width: 2, height: 2),
                                        screenSize: .zero, imageSize: CGSize(width: 200, height: 160)) == nil else {
            fatalError("Invalid selection geometry was not rejected")
        }
        try checkStitchedDisplays()
        try checkSpanningSelection()
        let width = 80, height = 60
        let pixels = (0..<(width * height)).flatMap { pixel -> [UInt8] in
            let white = (pixel % width + pixel / width) % 2 == 0
            return [white ? 255 : 0, white ? 255 : 0, white ? 255 : 0, 255]
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else {
            fatalError("Could not create test image")
        }
        let shot = CapturedScreenshot(image: image, source: "Test", capturedAt: Date())
        _ = NSApplication.shared
        guard let screen = NSScreen.main else { fatalError("A display is required for overlay checks") }
        var overlayResult: CaptureOverlayController.Selection?
        var editingStarted = false
        var copiedFromSelection = false
        let overlayDisplay = RegionSelectionSession.Display(id: 1, frame: screen.frame, scale: 2)
        let session = RegionSelectionSession(
            displays: [overlayDisplay],
            editingStarted: { editingStarted = true },
            copyToClipboard: { _ in copiedFromSelection = true },
            completion: { selection in overlayResult = selection }
        )
        session.deliver(image, for: overlayDisplay.id)
        let overlay = session.makeView(for: overlayDisplay)
        let panel = NSPanel(contentRect: CGRect(origin: .zero, size: screen.frame.size),
                            styleMask: .borderless, backing: .buffered, defer: false)
        panel.contentView = overlay
        func mouseEvent(_ type: NSEvent.EventType, x: CGFloat, y: CGFloat) -> NSEvent {
            guard let event = NSEvent.mouseEvent(with: type,
                                                location: CGPoint(x: x, y: overlay.bounds.height - y),
                                                modifierFlags: [], timestamp: 0,
                                                windowNumber: panel.windowNumber, context: nil,
                                                eventNumber: 1, clickCount: 1, pressure: 1) else {
                fatalError("Could not create overlay event")
            }
            return event
        }
        overlay.mouseDown(with: mouseEvent(.leftMouseDown, x: 20, y: 20))
        overlay.mouseDragged(with: mouseEvent(.leftMouseDragged, x: screen.frame.width / 2, y: screen.frame.height / 2))
        overlay.mouseUp(with: mouseEvent(.leftMouseUp, x: screen.frame.width / 2, y: screen.frame.height / 2))
        overlay.mouseDown(with: mouseEvent(.leftMouseDown, x: 40, y: 40))
        overlay.mouseDragged(with: mouseEvent(.leftMouseDragged, x: 60, y: 50))
        overlay.mouseUp(with: mouseEvent(.leftMouseUp, x: 60, y: 50))
        let selectionEnd = CGPoint(x: screen.frame.width / 2 + 20, y: screen.frame.height / 2 + 10)
        overlay.mouseDown(with: mouseEvent(.leftMouseDown, x: selectionEnd.x, y: selectionEnd.y))
        overlay.mouseDragged(with: mouseEvent(.leftMouseDragged, x: selectionEnd.x + 15, y: selectionEnd.y + 12))
        overlay.mouseUp(with: mouseEvent(.leftMouseUp, x: selectionEnd.x + 15, y: selectionEnd.y + 12))
        guard let toolbar = overlay.subviews.compactMap({ $0 as? NSHostingView<RegionAnnotationToolbar> }).first else {
            fatalError("Region toolbar was not created")
        }
        guard let copyKey = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                                             timestamp: 0, windowNumber: panel.windowNumber, context: nil,
                                             characters: "c", charactersIgnoringModifiers: "c",
                                             isARepeat: false, keyCode: 8) else {
            fatalError("Could not create copy shortcut event")
        }
        overlay.keyDown(with: copyKey)
        guard copiedFromSelection, toolbar.rootView.document.feedback == "Copied to clipboard" else {
            fatalError("Command-C did not copy from the selection")
        }
        copiedFromSelection = false
        guard let capsCopy = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.command, .capsLock],
                                              timestamp: 0, windowNumber: panel.windowNumber, context: nil,
                                              characters: "C", charactersIgnoringModifiers: "C",
                                              isARepeat: false, keyCode: 8) else {
            fatalError("Could not create copy shortcut event with Caps Lock")
        }
        overlay.keyDown(with: capsCopy)
        guard copiedFromSelection else { fatalError("Command-C failed with Caps Lock") }
        toolbar.rootView.capture()
        let moved = session.localRect(session.rect, in: overlayDisplay)
        guard overlayResult != nil,
              abs(moved.minX - 40) < 0.1, abs(moved.minY - 30) < 0.1,
              abs(moved.maxX - selectionEnd.x - 15) < 0.1,
              abs(moved.maxY - selectionEnd.y - 12) < 0.1 else {
            fatalError("Selection movement or resizing failed")
        }
        overlayResult = nil
        toolbar.rootView.beginEditing()
        guard editingStarted, overlay.subviews.contains(where: { $0 is NSHostingView<AnnotationCanvas> }) else {
            fatalError("Inline editor was not started")
        }
        let inlineDocument = toolbar.rootView.document
        guard let canvasHost = overlay.subviews.compactMap({ $0 as? NSHostingView<AnnotationCanvas> }).first else {
            fatalError("Inline canvas host missing")
        }
        canvasHost.layoutSubtreeIfNeeded()
        func findCanvas(_ view: NSView) -> AnnotationCanvasView? {
            if let canvas = view as? AnnotationCanvasView { return canvas }
            return view.subviews.lazy.compactMap { findCanvas($0) }.first
        }
        guard let canvas = findCanvas(canvasHost), canvas.bounds.width > 10, canvas.bounds.height > 10 else {
            fatalError("Inline canvas was not laid out")
        }
        copiedFromSelection = false
        canvas.keyDown(with: copyKey)
        guard copiedFromSelection else { fatalError("Command-C did not copy from the annotation canvas") }
        func canvasEvent(_ type: NSEvent.EventType, x: CGFloat, y: CGFloat) -> NSEvent {
            let point = canvas.convert(CGPoint(x: x, y: y), to: nil)
            guard let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                                                timestamp: 0, windowNumber: panel.windowNumber,
                                                context: nil, eventNumber: 2, clickCount: 1, pressure: 1) else {
                fatalError("Could not create canvas event")
            }
            return event
        }
        inlineDocument.tool = .rectangle
        canvas.mouseDown(with: canvasEvent(.leftMouseDown, x: canvas.bounds.width / 4, y: canvas.bounds.height / 4))
        canvas.mouseDragged(with: canvasEvent(.leftMouseDragged, x: canvas.bounds.width * 3 / 4, y: canvas.bounds.height * 3 / 4))
        canvas.mouseUp(with: canvasEvent(.leftMouseUp, x: canvas.bounds.width * 3 / 4, y: canvas.bounds.height * 3 / 4))
        guard let rectangle = inlineDocument.annotations.first else { fatalError("Rectangle was not drawn") }
        inlineDocument.tool = .select
        canvas.mouseDown(with: canvasEvent(.leftMouseDown, x: canvas.bounds.width / 2, y: canvas.bounds.height / 2))
        canvas.mouseDragged(with: canvasEvent(.leftMouseDragged, x: canvas.bounds.width / 2 + 20, y: canvas.bounds.height / 2 + 10))
        canvas.mouseUp(with: canvasEvent(.leftMouseUp, x: canvas.bounds.width / 2 + 20, y: canvas.bounds.height / 2 + 10))
        guard inlineDocument.annotations.first?.points.first != rectangle.points.first else {
            fatalError("Annotation movement failed")
        }
        inlineDocument.undo()
        guard inlineDocument.annotations.first?.points.first == rectangle.points.first else {
            fatalError("Undo annotation movement failed")
        }
        inlineDocument.redo()
        guard inlineDocument.annotations.first?.points.first != rectangle.points.first else {
            fatalError("Redo annotation movement failed")
        }
        let line = Annotation(id: UUID(), tool: .line, points: [CGPoint(x: 5, y: 5), CGPoint(x: 15, y: 5)],
                              color: .red, thickness: 2, fontSize: 12, text: "")
        inlineDocument.commit(inlineDocument.annotations + [line])
        inlineDocument.selectedID = line.id
        inlineDocument.tool = .select
        let scale = min(canvas.bounds.width / inlineDocument.cropRect.width,
                        canvas.bounds.height / inlineDocument.cropRect.height)
        let origin = CGPoint(x: (canvas.bounds.width - inlineDocument.cropRect.width * scale) / 2,
                             y: (canvas.bounds.height - inlineDocument.cropRect.height * scale) / 2)
        let handle = CGPoint(x: origin.x + 15 * scale, y: origin.y + 5 * scale)
        canvas.mouseDown(with: canvasEvent(.leftMouseDown, x: handle.x, y: handle.y))
        canvas.mouseDragged(with: canvasEvent(.leftMouseDragged, x: handle.x, y: handle.y + 5 * scale))
        canvas.mouseUp(with: canvasEvent(.leftMouseUp, x: handle.x, y: handle.y + 5 * scale))
        guard let resized = inlineDocument.annotations.first(where: { $0.id == line.id }),
              resized.points[1].y > resized.points[0].y else { fatalError("Line resize failed") }
        func keyEvent(_ characters: String, keyCode: UInt16, flags: NSEvent.ModifierFlags = []) -> NSEvent {
            guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                                              timestamp: 0, windowNumber: panel.windowNumber, context: nil,
                                              characters: characters, charactersIgnoringModifiers: characters,
                                              isARepeat: false, keyCode: keyCode) else {
                fatalError("Could not create keyboard event")
            }
            return event
        }
        canvas.keyDown(with: keyEvent("z", keyCode: 6, flags: .command))
        guard inlineDocument.annotations.first(where: { $0.id == line.id })?.points[1].y == 5 else {
            fatalError("Keyboard undo failed")
        }
        canvas.keyDown(with: keyEvent("z", keyCode: 6, flags: [.command, .shift]))
        guard let redone = inlineDocument.annotations.first(where: { $0.id == line.id }),
              redone.points[1].y > redone.points[0].y else { fatalError("Keyboard redo failed") }
        canvas.keyDown(with: keyEvent("\r", keyCode: 36))
        guard let result = overlayResult, result.document === inlineDocument,
              result.document?.annotations.count == 2 else { fatalError("Inline annotations were not returned") }
        panel.close()
        let document = AnnotationDocument(screenshot: shot)
        let blur = Annotation(id: UUID(), tool: .blur, points: [CGPoint(x: 10, y: 10), CGPoint(x: 30, y: 30)],
                              color: .red, thickness: 4, fontSize: 20, text: "")
        let pixelate = Annotation(id: UUID(), tool: .pixelate, points: [CGPoint(x: 40, y: 10), CGPoint(x: 65, y: 35)],
                                  color: .red, thickness: 4, fontSize: 20, text: "")
        document.commit([blur, pixelate])
        guard document.hasUnexportedChanges else { fatalError("Edits were not marked as unexported") }
        let rendered = NSBitmapImageRep(cgImage: try ImageExportService.render(document: document))
        let original = NSBitmapImageRep(cgImage: image)
        func channel(_ rep: NSBitmapImageRep, _ x: Int, _ y: Int) -> CGFloat {
            guard let color = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else {
                fatalError("Could not read pixel")
            }
            return color.redComponent
        }
        guard abs(channel(rendered, 0, 0) - channel(original, 0, 0)) < 0.02 else { fatalError("Outside redaction changed") }
        guard abs(channel(rendered, 15, 15) - channel(original, 15, 15)) > 0.2 else { fatalError("Blur missing") }
        guard abs(channel(rendered, 45, 15) - channel(original, 45, 15)) > 0.2 else { fatalError("Pixelation missing") }
        document.crop(to: CGRect(x: 12, y: 8, width: 40, height: 30))
        let cropped = try ImageExportService.render(document: document)
        guard cropped.width == 40, cropped.height == 30 else { fatalError("Crop dimensions wrong") }
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("SimpleScreenShotTests.\(UUID().uuidString)"))
        try ImageExportService.copy(document: document, pasteboard: pasteboard)
        guard !document.hasUnexportedChanges else { fatalError("Clipboard export did not clear the edit warning") }
        guard let clipboardData = pasteboard.data(forType: .tiff),
              let clipboardImage = NSBitmapImageRep(data: clipboardData),
              clipboardImage.pixelsWide == 40, clipboardImage.pixelsHigh == 30 else {
            fatalError("Clipboard image failed")
        }
        pasteboard.releaseGlobally()
        let invalidDocument = AnnotationDocument(screenshot: shot)
        invalidDocument.commit([Annotation(id: UUID(), tool: .blur,
                                           points: [CGPoint(x: -20, y: -20), CGPoint(x: -5, y: -5)],
                                           color: .red, thickness: 4, fontSize: 20, text: "")])
        let failurePasteboard = NSPasteboard(name: NSPasteboard.Name("SimpleScreenShotTests.\(UUID().uuidString)"))
        failurePasteboard.clearContents()
        guard failurePasteboard.setString("existing", forType: .string) else {
            fatalError("Could not initialize isolated clipboard")
        }
        do {
            try ImageExportService.copy(document: invalidDocument, pasteboard: failurePasteboard)
            fatalError("Invalid redaction unexpectedly exported")
        } catch {
            guard failurePasteboard.string(forType: .string) == "existing",
                  invalidDocument.hasUnexportedChanges else { fatalError("Failed export modified clipboard or edit state") }
        }
        failurePasteboard.releaseGlobally()
        document.undo()
        guard document.hasUnexportedChanges else { fatalError("Undo after export was not marked as unexported") }
        let previousRevision = document.revision
        document.redo()
        document.markExported(ifRevisionMatches: previousRevision)
        guard document.hasUnexportedChanges else { fatalError("Newer edits were incorrectly marked exported") }
        document.undo()
        guard document.cropRect.width == 80, document.annotations.count == 2 else { fatalError("Undo crop failed") }
        document.redo()
        guard document.cropRect.width == 40 else { fatalError("Redo crop failed") }
        document.undo()
        var movedBlur = blur
        movedBlur.points = blur.points.map { CGPoint(x: $0.x + 2, y: $0.y) }
        document.commit([movedBlur, pixelate])
        guard !document.canRedo else { fatalError("New edits must clear redo history") }
        document.selectedID = movedBlur.id
        document.deleteSelected()
        guard document.annotations.count == 1 else { fatalError("Delete failed") }
        document.undo()
        guard document.annotations.count == 2, document.annotations[0].points[0].x == 12 else {
            fatalError("Undo delete failed")
        }
        for format in [ScreenshotFormat.png, .jpeg] {
            guard let bitmap = NSBitmapImageRep(data: try ImageExportService.encode(cropped, format: format)),
                  bitmap.pixelsWide == 40, bitmap.pixelsHigh == 30 else { fatalError("Encoding failed") }
        }
        let lowQuality = try ImageExportService.encode(image, format: .jpeg, quality: 0.1)
        let highQuality = try ImageExportService.encode(image, format: .jpeg, quality: 1.0)
        guard highQuality.count > lowQuality.count else { fatalError("JPEG quality setting had no effect") }
        guard PDFDocument(data: try ImageExportService.encode(cropped, format: .pdf))?.pageCount == 1 else {
            fatalError("PDF encoding failed")
        }
        let coloredHeight = 200
        let coloredPixels = (0..<(width * coloredHeight)).flatMap { pixel -> [UInt8] in
            let top = pixel / width < coloredHeight / 2
            let light = (pixel % width + pixel / width) % 2 == 0
            return [top && light ? 255 : 0, 0, !top && light ? 255 : 0, 255]
        }
        guard let coloredProvider = CGDataProvider(data: Data(coloredPixels) as CFData),
              let coloredImage = CGImage(width: width, height: coloredHeight, bitsPerComponent: 8, bitsPerPixel: 32,
                                         bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                         bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                         provider: coloredProvider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else {
            fatalError("Could not create orientation fixture")
        }
        let coloredShot = CapturedScreenshot(image: coloredImage, source: "Test", capturedAt: Date())
        let coloredDocument = AnnotationDocument(screenshot: coloredShot)
        coloredDocument.commit([blur])
        let coloredRender = NSBitmapImageRep(cgImage: try ImageExportService.render(document: coloredDocument))
        guard let redacted = coloredRender.colorAt(x: 15, y: 15)?.usingColorSpace(.deviceRGB) else {
            fatalError("Missing redacted pixel")
        }
        guard redacted.redComponent > 0.2, redacted.blueComponent < 0.1 else {
            fatalError("Blur sampled the wrong image region")
        }
        coloredDocument.commit([pixelate])
        let pixelatedRender = NSBitmapImageRep(cgImage: try ImageExportService.render(document: coloredDocument))
        guard let pixelated = pixelatedRender.colorAt(x: 45, y: 15)?.usingColorSpace(.deviceRGB),
              pixelated.redComponent > 0.2, pixelated.blueComponent < 0.1 else {
            fatalError("Pixelation sampled the wrong image region")
        }
        coloredDocument.crop(to: CGRect(x: 0, y: 0, width: 80, height: 160))
        let orientedImage = try ImageExportService.render(document: coloredDocument)
        let orientedRep = NSBitmapImageRep(cgImage: orientedImage)
        guard let top = orientedRep.colorAt(x: 0, y: 0)?.usingColorSpace(.deviceRGB),
              let bottom = orientedRep.colorAt(x: 0, y: 140)?.usingColorSpace(.deviceRGB),
              top.redComponent > 0.8, bottom.blueComponent > 0.8 else {
            fatalError("Rendered crop has incorrect orientation")
        }
        guard let pdf = PDFDocument(data: try ImageExportService.encode(orientedImage, format: .pdf)),
              let pdfPage = pdf.page(at: 0) else {
            fatalError("Could not render exported PDF")
        }
        let pdfImage = withExtendedLifetime(pdf) {
            pdfPage.thumbnail(of: CGSize(width: 80, height: 160), for: .mediaBox)
                .cgImage(forProposedRect: nil, context: nil, hints: nil)
        }
        guard let pdfImage else { fatalError("Could not render exported PDF") }
        let pdfRep = NSBitmapImageRep(cgImage: pdfImage)
        guard let pdfTop = pdfRep.colorAt(x: 0, y: 0)?.usingColorSpace(.deviceRGB),
              let pdfBottom = pdfRep.colorAt(x: 0, y: 140)?.usingColorSpace(.deviceRGB),
              pdfTop.redComponent > pdfTop.blueComponent, pdfBottom.blueComponent > pdfBottom.redComponent else {
            fatalError("PDF has incorrect orientation")
        }

        UserDefaults.standard.setVolatileDomain(["historyEnabled": true, "historyLimit": 1],
                                                forName: UserDefaults.argumentDomain)
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("SimpleScreenShotTests-\(UUID().uuidString)", isDirectory: true)
        let history = ScreenshotHistoryService(directory: folder)
        let sentinel = folder.appendingPathComponent("user-owned.txt")
        try Data("keep".utf8).write(to: sentinel)
        await history.add(shot)
        guard history.entries.count == 1, history.errorMessage == nil else { fatalError("History add failed") }
        guard let first = history.fileURL(for: history.entries[0]) else { fatalError("History path missing") }
        await history.add(shot)
        guard history.entries.count == 1, !FileManager.default.fileExists(atPath: first.path),
              ScreenshotHistoryService(directory: folder).entries.count == 1 else { fatalError("Retention or reload failed") }
        history.clear()
        guard history.entries.isEmpty, history.errorMessage == nil,
              FileManager.default.fileExists(atPath: sentinel.path) else { fatalError("History clear failed") }
        UserDefaults.standard.setVolatileDomain(["historyEnabled": false, "historyLimit": 1],
                                                forName: UserDefaults.argumentDomain)
        await history.add(shot)
        guard history.entries.isEmpty else { fatalError("Disabled history stored an image") }
        UserDefaults.standard.setVolatileDomain(["historyEnabled": true, "historyLimit": 1],
                                                forName: UserDefaults.argumentDomain)
        await history.add(shot)
        guard let missing = history.entries.first, let missingFile = history.fileURL(for: missing) else {
            fatalError("History add failed")
        }
        try FileManager.default.removeItem(at: missingFile)
        history.delete(missing)
        guard history.entries.isEmpty, history.errorMessage == nil else { fatalError("Missing entry deletion failed") }
        let index = folder.appendingPathComponent("history.json")
        let corruptData = Data("invalid history".utf8)
        try corruptData.write(to: index)
        let corruptHistory = ScreenshotHistoryService(directory: folder)
        guard corruptHistory.errorMessage != nil else { fatalError("Corrupt history was accepted") }
        await corruptHistory.add(shot)
        guard try Data(contentsOf: index) == corruptData else { fatalError("Corrupt history was overwritten") }
        try FileManager.default.removeItem(at: sentinel)
        try FileManager.default.removeItem(at: index)
        try FileManager.default.removeItem(at: folder)

        let clipboardFolder = FileManager.default.temporaryDirectory
            .appendingPathComponent("SimpleScreenShotClipboardTests-\(UUID().uuidString)", isDirectory: true)
        let clipboardBoard = NSPasteboard(name: NSPasteboard.Name("SimpleScreenShotClipboardTests.\(UUID().uuidString)"))
        let clipboardSuite = "SimpleScreenShotClipboardTests.\(UUID().uuidString)"
        guard let clipboardDefaults = UserDefaults(suiteName: clipboardSuite) else {
            fatalError("Could not create clipboard preferences")
        }
        defer {
            clipboardDefaults.removePersistentDomain(forName: clipboardSuite)
            clipboardBoard.releaseGlobally()
        }
        let optOutSuite = "SimpleScreenShotClipboardOptOut.\(UUID().uuidString)"
        guard let optOutDefaults = UserDefaults(suiteName: optOutSuite) else {
            fatalError("Could not create opt-out preferences")
        }
        defer { optOutDefaults.removePersistentDomain(forName: optOutSuite) }
        let optOutHistory = ClipboardHistoryService(directory: clipboardFolder, pasteboard: clipboardBoard,
                                                    defaults: optOutDefaults)
        optOutHistory.finishOnboarding(enabled: false)
        guard !optOutHistory.isEnabled, !optOutHistory.needsOnboarding,
              optOutDefaults.object(forKey: "clipboardHistoryEnabled") as? Bool == false else {
            fatalError("First-run clipboard opt-out was not persisted")
        }
        optOutHistory.setEnabled(true)
        guard optOutHistory.isEnabled, !optOutHistory.needsOnboarding else {
            fatalError("Clipboard recording could not be enabled later")
        }
        optOutHistory.setEnabled(false)
        let clipboardHistory = ClipboardHistoryService(directory: clipboardFolder, pasteboard: clipboardBoard,
                                                       defaults: clipboardDefaults)
        clipboardBoard.clearContents()
        guard clipboardBoard.setString("not saved", forType: .string) else { fatalError("Clipboard setup failed") }
        await clipboardHistory.checkForChanges()
        guard clipboardHistory.entries.isEmpty, clipboardHistory.isEnabled, clipboardHistory.needsOnboarding else {
            fatalError("Clipboard history should default to enabled but wait for the first-run guide")
        }
        clipboardHistory.finishOnboarding(enabled: true)
        await clipboardHistory.checkForChanges()
        guard clipboardHistory.entries.isEmpty, !clipboardHistory.needsOnboarding,
              clipboardDefaults.object(forKey: "clipboardHistoryEnabled") as? Bool == true else {
            fatalError("First-run choice was not persisted or copied earlier clipboard contents")
        }
        clipboardBoard.clearContents()
        guard clipboardBoard.setString("Zebra example", forType: .string) else { fatalError("Clipboard setup failed") }
        await clipboardHistory.checkForChanges()
        guard let firstClipboardEntry = clipboardHistory.entries.first, clipboardHistory.errorMessage == nil,
              firstClipboardEntry.kind == .text, await clipboardHistory.text(for: firstClipboardEntry) == "Zebra example" else {
            fatalError("Text clipboard history was not saved: \(clipboardHistory.errorMessage ?? "unknown")")
        }
        clipboardBoard.clearContents()
        let partialItem = NSPasteboardItem()
        guard partialItem.setString("Apple example", forType: .string),
              partialItem.setData(Data([1, 2]), forType: NSPasteboard.PasteboardType("test.custom-format")),
              clipboardBoard.writeObjects([partialItem]) else { fatalError("Clipboard setup failed") }
        await clipboardHistory.checkForChanges()
        guard clipboardHistory.entries.count == 2,
              clipboardHistory.entries.first?.hasUnsupportedRepresentations == true,
              clipboardHistory.statusMessage?.contains("some formats") == true,
              ClipboardHistorySort.alphabetical.sorted(clipboardHistory.entries).first?.preview == "Apple example",
              ClipboardHistorySort.oldest.sorted(clipboardHistory.entries).first?.id == firstClipboardEntry.id else {
            fatalError("Clipboard history sorting failed")
        }
        let protectedItem = NSPasteboardItem()
        guard protectedItem.setString("private", forType: .string),
              protectedItem.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")) else {
            fatalError("Protected clipboard setup failed")
        }
        clipboardBoard.clearContents()
        guard clipboardBoard.writeObjects([protectedItem]) else { fatalError("Protected clipboard setup failed") }
        await clipboardHistory.checkForChanges()
        guard clipboardHistory.entries.count == 2,
              clipboardHistory.statusMessage?.contains("confidential") == true else {
            fatalError("Protected clipboard content was stored")
        }
        let unsupportedItem = NSPasteboardItem()
        guard unsupportedItem.setData(Data([1, 2]), forType: NSPasteboard.PasteboardType("test.unsupported")) else {
            fatalError("Unsupported clipboard setup failed")
        }
        clipboardBoard.clearContents()
        guard clipboardBoard.writeObjects([unsupportedItem]) else { fatalError("Unsupported clipboard setup failed") }
        await clipboardHistory.checkForChanges()
        guard clipboardHistory.entries.count == 2,
              clipboardHistory.statusMessage?.contains("unsupported") == true else {
            fatalError("Unsupported clipboard content was not reported")
        }
        clipboardBoard.clearContents()
        guard clipboardBoard.writeObjects([NSImage(cgImage: image, size: NSSize(width: width, height: height))]) else {
            fatalError("Image clipboard setup failed")
        }
        await clipboardHistory.checkForChanges()
        guard let imageEntry = clipboardHistory.entries.first, imageEntry.kind == .image,
              await clipboardHistory.image(for: imageEntry) != nil else {
            fatalError("Image clipboard history failed: \(clipboardHistory.errorMessage ?? "unknown")")
        }
        let fileItem = NSPasteboardItem()
        guard fileItem.setString("file:///tmp/first-example.txt", forType: .fileURL) else {
            fatalError("File clipboard setup failed")
        }
        clipboardBoard.clearContents()
        guard clipboardBoard.writeObjects([fileItem]) else { fatalError("File clipboard setup failed") }
        await clipboardHistory.checkForChanges()
        guard let fileEntry = clipboardHistory.entries.first, fileEntry.kind == .file,
              fileEntry.preview == "first-example.txt" else { fatalError("File clipboard history failed") }
        await clipboardHistory.copy(fileEntry)
        guard clipboardBoard.string(forType: .fileURL) == "file:///tmp/first-example.txt" else {
            fatalError("File clipboard representation was not preserved")
        }
        let reloaded = ClipboardHistoryService(directory: clipboardFolder, pasteboard: clipboardBoard,
                                               defaults: clipboardDefaults)
        guard reloaded.entries.count == 4, reloaded.isEnabled, !reloaded.needsOnboarding else {
            fatalError("Clipboard history or first-run preference did not persist")
        }
        reloaded.setEnabled(false)
        let optedOut = ClipboardHistoryService(directory: clipboardFolder, pasteboard: clipboardBoard,
                                               defaults: clipboardDefaults)
        guard !optedOut.isEnabled, !optedOut.needsOnboarding else {
            fatalError("An existing disabled clipboard preference was not preserved")
        }
        await clipboardHistory.copy(firstClipboardEntry)
        guard clipboardBoard.string(forType: .string) == "Zebra example", clipboardHistory.errorMessage == nil else {
            fatalError("Clipboard history copy failed: \(clipboardHistory.errorMessage ?? "unknown")")
        }
        await clipboardHistory.checkForChanges()
        guard clipboardHistory.entries.count == 4 else { fatalError("Recopy created an unwanted duplicate") }
        let clipboardSentinel = clipboardFolder.appendingPathComponent("user-owned.txt")
        try Data("keep".utf8).write(to: clipboardSentinel)
        clipboardHistory.delete(firstClipboardEntry)
        guard clipboardHistory.entries.count == 3, clipboardHistory.errorMessage == nil else {
            fatalError("Clipboard history deletion failed")
        }
        clipboardHistory.clear()
        guard clipboardHistory.entries.isEmpty, clipboardHistory.errorMessage == nil,
              FileManager.default.fileExists(atPath: clipboardSentinel.path) else {
            fatalError("Clipboard history clear failed or deleted an unrelated file")
        }
        clipboardHistory.setEnabled(false)
        try FileManager.default.removeItem(at: clipboardSentinel)
        try FileManager.default.removeItem(at: clipboardFolder.appendingPathComponent("index.json"))
        try FileManager.default.removeItem(at: clipboardFolder)

        var hotkeys: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&hotkeys) == noErr,
              let entries = hotkeys?.takeRetainedValue() as? [[String: Any]],
              let systemShortcut = entries.first(where: { entry in
                  guard entry["kHISymbolicHotKeyEnabled"] as? Bool == true,
                        let modifiers = entry["kHISymbolicHotKeyModifiers"] as? UInt32 else { return false }
                  return modifiers & UInt32(cmdKey | controlKey | optionKey) != 0
              }),
              let code = systemShortcut["kHISymbolicHotKeyCode"] as? UInt32,
              let modifiers = systemShortcut["kHISymbolicHotKeyModifiers"] as? UInt32 else {
            fatalError("Could not load a system shortcut for conflict testing")
        }
        let suiteName = "SimpleScreenShotTests.\(UUID().uuidString)"
        guard let shortcutDefaults = UserDefaults(suiteName: suiteName) else {
            fatalError("Could not create isolated shortcut preferences")
        }
        defer { shortcutDefaults.removePersistentDomain(forName: suiteName) }
        var shortcuts: ShortcutManager? = ShortcutManager(defaults: shortcutDefaults)
        shortcuts?.configure(ShortcutBinding(keyCode: code, modifiers: modifiers, displayName: "Test"), for: .region)
        guard shortcuts?.bindings[.region] == nil, shortcuts?.errorMessage != nil else {
            fatalError("System shortcut conflict was not rejected")
        }
        let testModifiers = UInt32(cmdKey | controlKey | optionKey | shiftKey)
        for key in [kVK_F18, kVK_F19, kVK_F20] {
            shortcuts?.configure(ShortcutBinding(keyCode: UInt32(key), modifiers: testModifiers,
                                                 displayName: "Test"), for: .fullScreen)
            if shortcuts?.bindings[.fullScreen] != nil { break }
        }
        guard let binding = shortcuts?.bindings[.fullScreen] else {
            fatalError("Could not register a test shortcut: \(shortcuts?.errorMessage ?? "unknown error")")
        }
        shortcuts?.configure(binding, for: .window)
        guard shortcuts?.bindings[.window] == nil, shortcuts?.bindings[.fullScreen] == binding,
              shortcuts?.errorMessage != nil else { fatalError("Duplicate shortcut was accepted") }
        shortcuts?.configure(ShortcutBinding(keyCode: code, modifiers: modifiers, displayName: "System"),
                             for: .fullScreen)
        guard shortcuts?.bindings[.fullScreen] == binding, shortcuts?.errorMessage != nil else {
            fatalError("Conflicting shortcut replaced the existing binding")
        }
        shortcuts = nil
        let restored = ShortcutManager(defaults: shortcutDefaults)
        guard restored.bindings[.fullScreen] == binding else {
            fatalError("Shortcut cleanup or restoration failed: \(restored.errorMessage ?? "unknown error")")
        }
        restored.clear(.fullScreen)
        guard restored.bindings[.fullScreen] == nil, restored.errorMessage == nil else {
            fatalError("Shortcut removal failed")
        }
        for action in [ShortcutAction.fullScreenToClipboard, .clipboardHistory] {
            for key in [kVK_F17, kVK_F16, kVK_F15, kVK_F14] {
                restored.configure(ShortcutBinding(keyCode: UInt32(key), modifiers: testModifiers,
                                                   displayName: "Test"), for: action)
                if restored.bindings[action] != nil { break }
            }
            guard restored.bindings[action] != nil else {
                fatalError("Could not register \(action.title): \(restored.errorMessage ?? "unknown error")")
            }
        }
        guard restored.bindings[.fullScreenToClipboard] != restored.bindings[.clipboardHistory] else {
            fatalError("New shortcut actions must have distinct bindings")
        }
        restored.clear(.fullScreenToClipboard)
        restored.clear(.clipboardHistory)
        guard VersionComparison.isNewer("v1.0.2", than: "1.0.1"),
              VersionComparison.isNewer("1.1", than: "1.0.9"),
              VersionComparison.isNewer("2.0.0", than: "1.9.9"),
              !VersionComparison.isNewer("1.0.1", than: "1.0.1"),
              !VersionComparison.isNewer("v1.0", than: "1.0.0"),
              !VersionComparison.isNewer("1.0.0", than: "1.0.1"),
              !VersionComparison.isNewer("1.0.1-beta", than: "1.0.1") else {
            fatalError("Version comparison is wrong")
        }
        let goodJSON = Data(#"{"tag_name":"v1.2.0","html_url":"https://github.com/bluetext-in/SimpleScreenShot/releases/tag/v1.2.0"}"#.utf8)
        guard let parsed = UpdateChecker.parse(goodJSON), parsed.version == "1.2.0" else {
            fatalError("Release JSON was not parsed")
        }
        let badHost = Data(#"{"tag_name":"v9.0","html_url":"https://evil.example/download"}"#.utf8)
        guard UpdateChecker.parse(badHost) == nil, UpdateChecker.parse(Data("nope".utf8)) == nil else {
            fatalError("Untrusted release URLs must be rejected")
        }
        guard UpdateChecker.release(fromTagPage: URL(string: "https://github.com/bluetext-in/SimpleScreenShot/releases/tag/v1.0.2")!)?.version == "1.0.2",
              UpdateChecker.release(fromTagPage: URL(string: "https://github.com/bluetext-in/SimpleScreenShot/releases")!) == nil,
              UpdateChecker.release(fromTagPage: URL(string: "https://evil.example/releases/tag/v9.0")!) == nil else {
            fatalError("Release tag page parsing is wrong")
        }
        print("PASS: region overlay, Retina geometry, multi-display stitching, redaction, crop, undo/redo, export, screenshot and clipboard history, shortcuts")
    }

    /// Region selection across displays: one selection can cross from one display onto another, waits
    /// for the display images when finished early, and is cut from both and stitched in place. The
    /// toolbar sits on the display under the bottom-right corner, and annotating in place puts a canvas
    /// on each display, each showing its own part, so a shape can be drawn across them. Needs no real display.
    @MainActor static func checkSpanningSelection() throws {
        func solid(_ width: Int, _ height: Int, white: Bool) -> CGImage {
            guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
                fatalError("Could not create display image")
            }
            context.setFillColor(CGColor(gray: white ? 1 : 0, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            return context.makeImage()!
        }
        // Two 100 × 80 pt Retina displays side by side; the right one sits 20 pt higher.
        let left = RegionSelectionSession.Display(id: 1, frame: CGRect(x: 0, y: 0, width: 100, height: 80), scale: 2)
        let right = RegionSelectionSession.Display(id: 2, frame: CGRect(x: 100, y: 20, width: 100, height: 80), scale: 2)
        var result: CaptureOverlayController.Selection?
        let session = RegionSelectionSession(displays: [left, right], copyToClipboard: { _ in },
                                             completion: { result = $0 })
        _ = session.makeView(for: left)
        let rightView = session.makeView(for: right)
        // Drag (global coordinates) from the left display onto the right one.
        session.mouseDown(at: CGPoint(x: 60, y: 30), clickCount: 1)
        session.mouseDragged(to: CGPoint(x: 150, y: 70))
        session.mouseUp()
        guard session.rect == CGRect(x: 60, y: 30, width: 90, height: 40) else {
            fatalError("A region selection could not cross displays")
        }
        guard session.localRect(session.rect, in: right) == CGRect(x: -40, y: 30, width: 90, height: 40) else {
            fatalError("Spanning selection was placed wrongly on the second display")
        }
        // Return before the images arrive: it finishes once both displays under the selection have arrived.
        session.complete()
        guard result == nil else { fatalError("Finished before the display images arrived") }
        session.deliver(solid(200, 160, white: false), for: left.id)
        guard result == nil else { fatalError("Finished before every display under the selection arrived") }
        session.deliver(solid(200, 160, white: true), for: right.id)
        guard let image = result?.image, image.width == 180, image.height == 80 else {
            fatalError("Spanning selection image has the wrong size")
        }
        let pixels = NSBitmapImageRep(cgImage: image)
        func red(_ x: Int, _ y: Int) -> CGFloat {
            pixels.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB)?.redComponent ?? -1
        }
        guard red(10, 40) < 0.1, red(75, 40) < 0.1, red(85, 40) > 0.9, red(170, 40) > 0.9 else {
            fatalError("Spanning selection parts are misplaced")
        }

        // With the images there, releasing the mouse shows the toolbar on the right display.
        let second = RegionSelectionSession(displays: [left, right], copyToClipboard: { _ in }, completion: { _ in })
        let secondLeft = second.makeView(for: left)
        let secondRight = second.makeView(for: right)
        second.deliver(solid(200, 160, white: false), for: left.id)
        second.deliver(solid(200, 160, white: true), for: right.id)
        second.mouseDown(at: CGPoint(x: 60, y: 30), clickCount: 1)
        second.mouseDragged(to: CGPoint(x: 150, y: 70))
        second.mouseUp()
        func toolbar(in view: NSView) -> NSHostingView<RegionAnnotationToolbar>? {
            view.subviews.compactMap { $0 as? NSHostingView<RegionAnnotationToolbar> }.first
        }
        guard toolbar(in: secondLeft) == nil, let spanning = toolbar(in: secondRight),
              second.document?.screenshot.image.width == 180 else {
            fatalError("Spanning selection toolbar is wrong")
        }
        // Annotating in place: one canvas per display, each covering its part of the selection.
        spanning.rootView.beginEditing()
        func canvasHost(in view: NSView) -> NSHostingView<AnnotationCanvas>? {
            view.subviews.compactMap { $0 as? NSHostingView<AnnotationCanvas> }.first
        }
        guard let leftHost = canvasHost(in: secondLeft), let rightHost = canvasHost(in: secondRight),
              leftHost.frame == CGRect(x: 60, y: 10, width: 40, height: 40),
              rightHost.frame == CGRect(x: 0, y: 30, width: 50, height: 40),
              second.isEditing else {
            fatalError("Spanning selection canvases are wrong")
        }
        func findCanvas(_ view: NSView) -> AnnotationCanvasView? {
            if let canvas = view as? AnnotationCanvasView { return canvas }
            return view.subviews.lazy.compactMap { findCanvas($0) }.first
        }
        leftHost.layoutSubtreeIfNeeded()
        rightHost.layoutSubtreeIfNeeded()
        guard let leftCanvas = findCanvas(leftHost), let rightCanvas = findCanvas(rightHost),
              let editing = second.document else { fatalError("Spanning selection canvases missing") }
        // A rectangle from the left display's part (10, 10 pt into it) to the right display's part
        // (20, 30 pt into it): one drag on the left canvas that ends over the right one.
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 300, height: 200), styleMask: .borderless,
                              backing: .buffered, defer: false)
        let holder = NSView(frame: CGRect(x: 0, y: 0, width: 300, height: 200))
        window.contentView = holder
        leftCanvas.removeFromSuperview()
        leftCanvas.frame = CGRect(x: 0, y: 0, width: 40, height: 40)
        holder.addSubview(leftCanvas)
        func leftEvent(_ type: NSEvent.EventType, x: CGFloat, y: CGFloat) -> NSEvent {
            guard let event = NSEvent.mouseEvent(with: type, location: leftCanvas.convert(CGPoint(x: x, y: y), to: nil),
                                                modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                                context: nil, eventNumber: 3, clickCount: 1, pressure: 1) else {
                fatalError("Could not create canvas event")
            }
            return event
        }
        editing.tool = .rectangle
        leftCanvas.mouseDown(with: leftEvent(.leftMouseDown, x: 10, y: 10))
        leftCanvas.mouseDragged(with: leftEvent(.leftMouseDragged, x: 40 + 20, y: 30))
        leftCanvas.mouseUp(with: leftEvent(.leftMouseUp, x: 40 + 20, y: 30))
        // In the 180 × 80 px image: the left part is x 0–80, the right part x 80–180 (2 px per point).
        guard let box = editing.annotations.first, box.tool == .rectangle,
              abs(box.bounds.minX - 20) < 0.5, abs(box.bounds.minY - 20) < 0.5,
              abs(box.bounds.maxX - 120) < 0.5, abs(box.bounds.maxY - 60) < 0.5 else {
            fatalError("A shape could not be drawn across displays: \(editing.annotations.map(\.bounds))")
        }
        _ = rightCanvas
        second.cancel()
        // A selection on one display gets its toolbar on that display.
        let third = RegionSelectionSession(displays: [left, right], copyToClipboard: { _ in }, completion: { _ in })
        let thirdLeft = third.makeView(for: left)
        let thirdRight = third.makeView(for: right)
        third.deliver(solid(200, 160, white: false), for: left.id)
        third.deliver(solid(200, 160, white: true), for: right.id)
        third.mouseDown(at: CGPoint(x: 160, y: 75), clickCount: 1)
        third.mouseDragged(to: CGPoint(x: 190, y: 95))
        third.mouseUp()
        guard third.rect == CGRect(x: 160, y: 75, width: 30, height: 20),
              toolbar(in: thirdRight) != nil, toolbar(in: thirdLeft) == nil,
              third.document?.screenshot.image.width == 60 else {
            fatalError("Single-display selection toolbar is wrong")
        }
        // Going a few points past a display's edge stays on that display; further, it reaches the next one.
        let snapping = RegionSelectionSession(displays: [left, right], copyToClipboard: { _ in }, completion: { _ in })
        snapping.mouseDown(at: CGPoint(x: 40, y: 30), clickCount: 1)
        snapping.mouseDragged(to: CGPoint(x: 103, y: 60))
        guard snapping.rect == CGRect(x: 40, y: 30, width: 60, height: 30) else {
            fatalError("Selection did not stop at the display edge: \(snapping.rect)")
        }
        snapping.mouseDragged(to: CGPoint(x: 120, y: 60))
        guard snapping.rect == CGRect(x: 40, y: 30, width: 80, height: 30) else {
            fatalError("Selection did not reach onto the next display: \(snapping.rect)")
        }
        snapping.mouseUp()

        // A selection on one display stays on it while moved, and arrow keys never move it off the displays.
        let moving = RegionSelectionSession(displays: [left, right], copyToClipboard: { _ in }, completion: { _ in })
        moving.mouseDown(at: CGPoint(x: 10, y: 10), clickCount: 1)
        moving.mouseDragged(to: CGPoint(x: 30, y: 30))
        moving.mouseUp()
        moving.mouseDown(at: CGPoint(x: 20, y: 20), clickCount: 1)
        moving.mouseDragged(to: CGPoint(x: 20, y: 79))
        moving.mouseUp()
        guard moving.rect == CGRect(x: 10, y: 60, width: 20, height: 20) else {
            fatalError("Moved selection left its display: \(moving.rect)")
        }
        func arrow(_ keyCode: UInt16, shift: Bool = false) -> NSEvent {
            guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: shift ? .shift : [],
                                               timestamp: 0, windowNumber: 0, context: nil, characters: "",
                                               charactersIgnoringModifiers: "", isARepeat: false, keyCode: keyCode) else {
                fatalError("Could not create arrow key event")
            }
            return event
        }
        for _ in 0..<5 { _ = moving.keyDown(arrow(126, shift: true)) }
        guard moving.rect == CGRect(x: 10, y: 60, width: 20, height: 20) else {
            fatalError("Arrow keys moved the selection off its display: \(moving.rect)")
        }

        // A spanning selection with fractional edges is cut 1:1: the image matches its size on screen and the
        // seam has no blended pixels.
        let exact = RegionSelectionSession(displays: [left, right], copyToClipboard: { _ in }, completion: { _ in })
        exact.deliver(solid(200, 160, white: false), for: left.id)
        exact.deliver(solid(200, 160, white: true), for: right.id)
        exact.mouseDown(at: CGPoint(x: 60.3, y: 30.2), clickCount: 1)
        exact.mouseDragged(to: CGPoint(x: 150.7, y: 70.6))
        guard let cut = exact.selectionImage(), abs(cut.width - 181) <= 1, abs(cut.height - 81) <= 1,
              exact.pixelSize == CGSize(width: cut.width, height: cut.height) else {
            fatalError("Spanning selection image has the wrong size: \(String(describing: exact.selectionImage().map { ($0.width, $0.height) })), label \(exact.pixelSize)")
        }
        let cutPixels = NSBitmapImageRep(cgImage: cut)
        for x in 0..<cut.width {
            let value = cutPixels.colorAt(x: x, y: cut.height / 2)?.usingColorSpace(.deviceRGB)?.redComponent ?? -1
            guard value < 0.02 || value > 0.98 else { fatalError("Blended pixel at the seam (x \(x): \(value))") }
        }
        _ = rightView
    }

    /// "All Displays" capture: layout keeps the real arrangement, Retina stays sharp, no seams,
    /// gaps stay transparent, oversized desktops are scaled down. Needs no real display.
    @MainActor static func checkStitchedDisplays() throws {
        // Built-in Retina display, and a 1x external display to its right that sits 200 pt lower.
        let builtIn = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let external = CGRect(x: 1512, y: -200, width: 2560, height: 1440)
        guard let layout = CaptureGeometry.stitchedLayout(frames: [builtIn, external], scale: 2),
              layout.canvasSize == CGSize(width: 8144, height: 2880),
              layout.rects == [CGRect(x: 0, y: 400, width: 3024, height: 1964),
                               CGRect(x: 3024, y: 0, width: 5120, height: 2880)] else {
            fatalError("Side-by-side display layout is wrong")
        }
        // Fractional sizes and scales must not leave a seam between neighbouring displays.
        guard let fractional = CaptureGeometry.stitchedLayout(
            frames: [CGRect(x: 0, y: 0, width: 1000.5, height: 800), CGRect(x: 1000.5, y: 0, width: 1000, height: 800)],
            scale: 1.5), fractional.rects[0].maxX == fractional.rects[1].minX,
              fractional.rects[1].maxX == fractional.canvasSize.width else {
            fatalError("Stitched displays leave a seam")
        }
        // Very wide desktops are scaled down to the maximum image size.
        guard let huge = CaptureGeometry.stitchedLayout(
            frames: (0..<3).map { CGRect(x: CGFloat($0) * 6016, y: 0, width: 6016, height: 3384) }, scale: 2),
              huge.canvasSize.width == CaptureGeometry.maxStitchedDimension,
              huge.canvasSize.height < huge.canvasSize.width else {
            fatalError("Oversized desktops were not scaled down")
        }
        guard CaptureGeometry.stitchedLayout(frames: [], scale: 2) == nil,
              CaptureGeometry.stitchedLayout(frames: [builtIn], scale: 0) == nil,
              CaptureGeometry.stitchedLayout(frames: [CGRect(x: 0, y: 0, width: 0, height: 10)], scale: 1) == nil else {
            fatalError("Invalid display layouts were not rejected")
        }

        // Pixels: a red display stacked above a wider blue one (AppKit y grows upwards).
        func solid(_ rgba: [UInt8], width: Int, height: Int) -> CGImage {
            let data = Data((0..<(width * height)).flatMap { _ in rgba })
            return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                           space: CGColorSpace(name: CGColorSpace.sRGB)!,
                           bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                           provider: CGDataProvider(data: data as CFData)!, decode: nil,
                           shouldInterpolate: false, intent: .defaultIntent)!
        }
        func pixel(_ image: CGImage, x: Int, yFromTop: Int) -> [UInt8] {
            var buffer = [UInt8](repeating: 0, count: image.width * image.height * 4)
            buffer.withUnsafeMutableBytes { raw in
                let context = CGContext(data: raw.baseAddress, width: image.width, height: image.height,
                                        bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            }
            let offset = (yFromTop * image.width + x) * 4
            return Array(buffer[offset..<offset + 4])
        }
        let bottom = CGRect(x: 0, y: 0, width: 40, height: 20)
        let top = CGRect(x: 0, y: 20, width: 20, height: 10)
        guard let stacked = CaptureGeometry.stitchedLayout(frames: [bottom, top], scale: 1),
              let combined = CaptureGeometry.stitch([solid([0, 0, 255, 255], width: 40, height: 20),
                                                     solid([255, 0, 0, 255], width: 20, height: 10)],
                                                    layout: stacked),
              combined.width == 40, combined.height == 30 else {
            fatalError("Stacked displays could not be stitched")
        }
        guard pixel(combined, x: 5, yFromTop: 5) == [255, 0, 0, 255],     // upper display at the top
              pixel(combined, x: 5, yFromTop: 25) == [0, 0, 255, 255],    // lower display at the bottom
              pixel(combined, x: 35, yFromTop: 5)[3] == 0 else {          // gap beside the upper display
            fatalError("Stitched display pixels are in the wrong place")
        }
        guard CaptureGeometry.stitch([combined], layout: stacked) == nil else {
            fatalError("Image and layout counts must match")
        }
    }
}
