import SwiftUI

struct ScreenshotEditorView: View {
    @Bindable var document: AnnotationDocument
    /// False for an older screenshot (for example one opened from History). Its annotations only
    /// live in this editor, so closing it with unexported changes asks first.
    var isLatestCapture = true
    /// Whether the original is still in Screenshot History, asked when closing with unexported changes.
    var isKeptInHistory: () -> Bool = { true }
    @Environment(\.dismiss) private var dismiss
    @State private var confirmsClose = false
    @State private var keepsOriginal = true
    @State private var message: String?
    @State private var error: String?
    @State private var isSaving = false
    @State private var showText = false
    @State private var recognizedText = ""
    @State private var isRecognizing = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(document.screenshot.source).font(.headline)
                Spacer()
                Button("Undo", systemImage: "arrow.uturn.backward") { document.undo() }
                    .help("Undo the last change (⌘Z)")
                    .keyboardShortcut("z", modifiers: .command)
                    .disabled(!document.canUndo)
                Button("Redo", systemImage: "arrow.uturn.forward") { document.redo() }
                    .help("Redo the change you undid (⇧⌘Z)")
                    .keyboardShortcut("z", modifiers: [.command, .shift])
                    .disabled(!document.canRedo)
                Button("Copy", systemImage: "doc.on.doc") { copy() }
                    .help("Copy the image with its annotations to the clipboard (⌘C)")
                    .keyboardShortcut("c", modifiers: .command)
                Button("Save", systemImage: "square.and.arrow.down") { Task { await save() } }
                    .help("Save the image as a file (⌘S)")
                    .keyboardShortcut("s", modifiers: .command)
                    .disabled(isSaving)
                Button("Done") { close() }
                    .help("Close the editor")
                    .confirmationDialog("Close without copying or saving?", isPresented: $confirmsClose) {
                        Button("Close", role: .destructive) { dismiss() }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text(keepsOriginal
                             ? "Your annotations on this screenshot will be lost. The original stays in History."
                             : "Your annotations will be lost. This screenshot isn’t in History, so copy or save it first if you want to keep it.")
                    }
            }
            .padding(12)
            Divider()
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    Text("Tools").font(.caption.bold()).foregroundStyle(.secondary)
                    ScrollView(.horizontal, showsIndicators: true) {
                        HStack(spacing: 4) {
                            ForEach(AnnotationTool.allCases) { tool in
                                Button {
                                    document.tool = tool
                                } label: {
                                    ToolIconLabel(symbol: tool.symbol, caption: tool.caption, selected: document.tool == tool, width: 48)
                                }
                                .buttonStyle(.plain)
                                .help(tool.hint)
                                .accessibilityLabel(tool.title)
                            }
                        }
                        .padding(.horizontal, 2)
                    }
                    Button {
                        pickScreenColor()
                    } label: {
                        ToolIconLabel(symbol: "eyedropper", caption: "Color", width: 48)
                    }
                    .buttonStyle(.plain)
                    .help("Color picker: click, then click any pixel on screen. It becomes the annotation color and its hex value is copied.")
                    .accessibilityLabel("Pick color")
                    Button {
                        showText.toggle()
                        if showText { Task { await recognize() } }
                    } label: {
                        ToolIconLabel(symbol: "text.viewfinder", caption: "OCR", selected: showText, width: 48)
                    }
                    .buttonStyle(.plain)
                    .help("OCR: show the text found in this screenshot so you can copy it")
                    .accessibilityLabel("Recognize text")
                    ColorPicker("Color", selection: Binding(
                        get: { Color(nsColor: document.color) },
                        set: { document.color = NSColor($0) }
                    ), supportsOpacity: false)
                    .labelsHidden()
                    .help("Annotation color: click to choose any color")
                }
                .frame(height: 52)
                .padding(.horizontal, 10)
                Divider()
                if showText { textPanel; Divider() }
                AnnotationCanvas(document: document, onCopy: copy)
                    .clipped()
            }
            Divider()
            HStack {
                // Verbatim, so sizes read "2880 × 1800" like the main window (no thousands separators).
                Text(verbatim: "\(Int(document.cropRect.width)) × \(Int(document.cropRect.height)) px")
                Spacer()
                Text(document.tool.title)
                if let message { Text(message).foregroundStyle(.secondary) }
                Button("Zoom Out", systemImage: "minus.magnifyingglass") {
                    document.zoom = max(1, document.zoom / 1.25)
                    document.pan = .zero
                }.labelStyle(.iconOnly).help("Zoom out")
                Text("\(Int(document.zoom * 100))%")
                Button("Zoom In", systemImage: "plus.magnifyingglass") {
                    document.zoom = min(8, document.zoom * 1.25)
                }.labelStyle(.iconOnly).help("Zoom in")
                Button("Fit") { document.zoom = 1; document.pan = .zero }
                    .help("Fit the image to the window. Scroll to pan when zoomed in.")
                Text("Stroke").help("Line thickness")
                Slider(value: $document.thickness, in: 1...20).frame(width: 100)
                Text("Text size").help("Text size for the Text tool")
                Slider(value: $document.fontSize, in: 10...100).frame(width: 100)
            }
            .font(.caption)
            .padding(10)
        }
        .frame(minWidth: 800, minHeight: 600)
        // Escape closes the sheet like Done, so it asks first too; without these it would close at once.
        .interactiveDismissDisabled(!isLatestCapture && document.hasUnexportedChanges)
        .onExitCommand { close() }
        .alert("Export Failed", isPresented: Binding(
            get: { error != nil },
            set: { if !$0 { error = nil } }
        )) {
            Button("OK") { error = nil }
        } message: {
            Text(error ?? "")
        }
        .alert("Preview Failed", isPresented: Binding(
            get: { document.renderError != nil },
            set: { if !$0 { document.renderError = nil } }
        )) {
            Button("OK") { document.renderError = nil }
        } message: {
            Text(document.renderError ?? "")
        }
    }

    private func close() {
        if !isLatestCapture && document.hasUnexportedChanges {
            keepsOriginal = isKeptInHistory()
            confirmsClose = true
        } else {
            dismiss()
        }
    }

    private func copy() {
        do {
            try ImageExportService.copy(document: document)
            message = "Copied to clipboard"
        } catch {
            self.error = error.localizedDescription
        }
    }

    private var textPanel: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("Text in this screenshot", systemImage: "text.viewfinder")
                    .font(.caption.bold()).foregroundStyle(.secondary)
                Spacer()
                if isRecognizing { ProgressView().controlSize(.small) }
                Button("Copy Text") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(recognizedText, forType: .string)
                    message = "Copied \(recognizedText.count) characters"
                }
                .disabled(recognizedText.isEmpty)
                Button("Re-scan") { Task { await recognize() } }.disabled(isRecognizing)
            }
            TextEditor(text: $recognizedText)
                .font(.body.monospaced())
                .frame(height: 110)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.15)))
        }
        .padding(10)
    }

    private func recognize() async {
        isRecognizing = true
        defer { isRecognizing = false }
        do {
            recognizedText = try await TextRecognitionService.recognizeText(in: document.screenshot.image)
        } catch TextRecognitionError.noTextFound {
            recognizedText = ""
            message = "No text found in this screenshot"
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func pickScreenColor() {
        ScreenColorPicker.pick { color in
            guard let color, let hex = ScreenColorPicker.hexString(for: color) else { return }
            document.color = color
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(hex, forType: .string)
            message = "Picked \(hex) (copied)"
        }
    }

    private func save() async {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            if let url = try await ImageExportService.save(document: document) {
                message = "Saved \(url.lastPathComponent)"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
