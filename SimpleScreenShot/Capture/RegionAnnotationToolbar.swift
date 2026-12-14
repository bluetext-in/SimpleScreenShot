import SwiftUI

struct RegionAnnotationToolbar: View {
    @Bindable var document: AnnotationDocument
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
            ScrollView(.horizontal) {
                HStack(spacing: 3) {
                    ForEach(AnnotationTool.allCases) { tool in
                        Button {
                            beginEditing()
                            document.tool = tool
                        } label: {
                            Image(systemName: tool.symbol)
                                .frame(width: 32, height: 28)
                                .background(document.tool == tool ? Color.accentColor.opacity(0.25) : Color.primary.opacity(0.07),
                                            in: RoundedRectangle(cornerRadius: 5))
                        }
                        .buttonStyle(.plain)
                        .help(tool.title)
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
                        Image(systemName: "eyedropper")
                            .frame(width: 32, height: 28)
                            .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 5))
                    }
                    .buttonStyle(.plain)
                    .help("Color picker: sample any color on screen and copy its hex value")
                    .accessibilityLabel("Color picker")
                    Button {
                        beginEditing()
                        showText.toggle()
                        textPanelChanged(showText)
                        if showText { Task { await recognize() } }
                    } label: {
                        Image(systemName: "text.viewfinder")
                            .frame(width: 32, height: 28)
                            .background(showText ? Color.accentColor.opacity(0.25) : Color.primary.opacity(0.07),
                                        in: RoundedRectangle(cornerRadius: 5))
                    }
                    .buttonStyle(.plain)
                    .help("Text recognition (OCR): show the text in the selected area")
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
                        .accessibilityLabel("\(colorNames[index]) annotation color")
                    }
                    Text("Stroke").font(.caption)
                    Slider(value: $document.thickness, in: 1...20).frame(width: 65)
                    Text("Text").font(.caption)
                    Slider(value: $document.fontSize, in: 10...100).frame(width: 65)
                    Button("Undo", systemImage: "arrow.uturn.backward") { document.undo() }
                        .labelStyle(.iconOnly).disabled(!document.canUndo)
                        .keyboardShortcut("z", modifiers: .command)
                    Button("Redo", systemImage: "arrow.uturn.forward") { document.redo() }
                        .labelStyle(.iconOnly).disabled(!document.canRedo)
                        .keyboardShortcut("z", modifiers: [.command, .shift])
                }
                .fixedSize(horizontal: true, vertical: false)
            }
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
            if showText { textPanel }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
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
