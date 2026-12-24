import SwiftUI

struct RegionAnnotationToolbar: View {
    @Bindable var document: AnnotationDocument
    /// False when the selection spans displays: drawing happens in one display's overlay, so those
    /// selections are annotated in the editor after capturing.
    var allowsAnnotation = true
    let beginEditing: () -> Void
    let copy: () -> Void
    let capture: () -> Void
    let cancel: () -> Void
    var textPanelChanged: (Bool) -> Void = { _ in }
    @State private var showText = false
    @State private var recognizedText = ""
    @State private var isRecognizing = false
    @State private var note: String?
    private let colors: [NSColor] = [.systemRed, .systemOrange, .systemYellow, .systemGreen, .systemBlue, .black, .white]
    private let colorNames = ["Red", "Orange", "Yellow", "Green", "Blue", "Black", "White"]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if allowsAnnotation {
                annotationTools
            } else {
                HStack(spacing: 8) {
                    Label("This selection spans displays. Capture it to annotate it in the editor.",
                          systemImage: "display.2")
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button {
                        showText.toggle()
                        textPanelChanged(showText)
                        if showText { Task { await recognize() } }
                    } label: {
                        ToolIconLabel(symbol: "text.viewfinder", caption: "OCR", selected: showText)
                    }
                    .buttonStyle(.plain)
                    .help("OCR: read the text in the selected area so you can copy it")
                    .accessibilityLabel("Text recognition")
                }
            }
            bottomRow
            if showText { textPanel }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
    }

    @ViewBuilder
    private var annotationTools: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 3) {
                ForEach(AnnotationTool.allCases) { tool in
                    Button {
                        beginEditing()
                        document.tool = tool
                    } label: {
                        ToolIconLabel(symbol: tool.symbol, caption: tool.caption, selected: document.tool == tool)
                    }
                    .buttonStyle(.plain)
                    .help(tool.hint)
                    .accessibilityLabel(tool.title)
                }
                Divider().frame(height: 20)
                Button {
                    ScreenColorPicker.pick { color in
                        guard let color, let hex = ScreenColorPicker.hexString(for: color) else { return }
                        document.color = color
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(hex, forType: .string)
                        note = "Picked \(hex) (copied)"
                    }
                } label: {
                    ToolIconLabel(symbol: "eyedropper", caption: "Color")
                }
                .buttonStyle(.plain)
                .help("Color picker: click, then click any pixel on screen to use that color and copy its hex value")
                .accessibilityLabel("Color picker")
                Button {
                    beginEditing()
                    showText.toggle()
                    textPanelChanged(showText)
                    if showText { Task { await recognize() } }
                } label: {
                    ToolIconLabel(symbol: "text.viewfinder", caption: "OCR", selected: showText)
                }
                .buttonStyle(.plain)
                .help("OCR: read the text in the selected area so you can copy it")
                .accessibilityLabel("Text recognition")
            }
        }
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(colors.indices, id: \.self) { index in
                    Button {
                        document.color = colors[index]
                    } label: {
                        Circle().fill(Color(nsColor: colors[index])).frame(width: 15, height: 15)
                            .overlay(Circle().strokeBorder(.secondary, lineWidth: 0.5))
                    }
                    .buttonStyle(.plain)
                    .help("\(colorNames[index]) annotation color")
                    .accessibilityLabel("\(colorNames[index]) annotation color")
                }
                Text("Stroke").font(.caption).help("Line thickness")
                Slider(value: $document.thickness, in: 1...20).frame(width: 65)
                Text("Text").font(.caption).help("Text size for the Text tool")
                Slider(value: $document.fontSize, in: 10...100).frame(width: 65)
                Button("Undo", systemImage: "arrow.uturn.backward") { document.undo() }
                    .labelStyle(.iconOnly).disabled(!document.canUndo)
                    .help("Undo the last change (⌘Z)")
                    .keyboardShortcut("z", modifiers: .command)
                Button("Redo", systemImage: "arrow.uturn.forward") { document.redo() }
                    .labelStyle(.iconOnly).disabled(!document.canRedo)
                    .help("Redo (⇧⌘Z)")
                    .keyboardShortcut("z", modifiers: [.command, .shift])
            }
            .fixedSize(horizontal: true, vertical: false)
        }
    }

    private var bottomRow: some View {
        HStack(spacing: 6) {
            if let error = document.renderError {
                Text(error).font(.caption).foregroundStyle(.red).lineLimit(1)
                    .layoutPriority(-1)
                Button {
                    document.renderError = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.plain)
                .help("Dismiss error")
                .accessibilityLabel("Dismiss error")
            } else if let note {
                Text(note).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    .layoutPriority(-1)
            } else if let feedback = document.feedback {
                Text(feedback).font(.caption)
                    .foregroundStyle(document.feedbackIsError ? .red : .secondary)
                    .lineLimit(1)
                    .layoutPriority(-1)
            }
            Spacer(minLength: 0)
            Button("Cancel", action: cancel)
                .fixedSize()
            Button("Copy", systemImage: "doc.on.doc", action: copy)
                .fixedSize()
                .keyboardShortcut("c", modifiers: .command)
            Button("Capture", systemImage: "checkmark", action: capture)
                .fixedSize()
                .keyboardShortcut(.return, modifiers: [])
                .buttonStyle(.borderedProminent)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var textPanel: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Text in selection").font(.caption.bold()).foregroundStyle(.secondary)
                if isRecognizing { ProgressView().controlSize(.mini) }
                Spacer()
                Button("Copy Text") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(recognizedText, forType: .string)
                    note = "Copied \(recognizedText.count) characters"
                }
                .disabled(recognizedText.isEmpty)
                .controlSize(.small)
                Button("Re-scan") { Task { await recognize() } }
                    .disabled(isRecognizing).controlSize(.small)
            }
            ScrollView {
                Text(recognizedText.isEmpty ? (isRecognizing ? "Reading..." : "No text found.") : recognizedText)
                    .font(.caption.monospaced())
                    .foregroundStyle(recognizedText.isEmpty ? .secondary : .primary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .padding(6)
            }
            .frame(maxHeight: .infinity)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))
        }
    }

    private func recognize() async {
        isRecognizing = true
        defer { isRecognizing = false }
        do {
            recognizedText = try await TextRecognitionService.recognizeText(in: document.screenshot.image)
        } catch {
            recognizedText = ""
        }
    }
}
