import SwiftUI

struct ScreenshotEditorView: View {
    @Bindable var document: AnnotationDocument
    @Environment(\.dismiss) private var dismiss
    @State private var message: String?
    @State private var error: String?
    @State private var isSaving = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(document.screenshot.source).font(.headline)
                Spacer()
                Button("Undo", systemImage: "arrow.uturn.backward") { document.undo() }
                    .keyboardShortcut("z", modifiers: .command)
                    .disabled(!document.canUndo)
                Button("Redo", systemImage: "arrow.uturn.forward") { document.redo() }
                    .keyboardShortcut("z", modifiers: [.command, .shift])
                    .disabled(!document.canRedo)
                Button("Copy", systemImage: "doc.on.doc") { copy() }
                    .keyboardShortcut("c", modifiers: .command)
                Button("Save", systemImage: "square.and.arrow.down") { Task { await save() } }
                    .keyboardShortcut("s", modifiers: .command)
                    .disabled(isSaving)
                Button("Done") { dismiss() }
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
                                    Image(systemName: tool.symbol)
                                        .frame(width: 34, height: 32)
                                        .background(document.tool == tool ? Color.accentColor.opacity(0.20) : Color.primary.opacity(0.06),
                                                    in: RoundedRectangle(cornerRadius: 7))
                                }
                                .buttonStyle(.plain)
                                .help(tool.title)
                                .accessibilityLabel(tool.title)
                            }
                        }
                        .padding(.horizontal, 2)
                    }
                    ColorPicker("Color", selection: Binding(
                        get: { Color(nsColor: document.color) },
                        set: { document.color = NSColor($0) }
                    ), supportsOpacity: false)
                    .labelsHidden()
                    .help("Annotation color")
                }
                .frame(height: 48)
                .padding(.horizontal, 10)
                Divider()
                AnnotationCanvas(document: document, onCopy: copy)
                    .clipped()
            }
            Divider()
            HStack {
                Text("\(Int(document.cropRect.width)) × \(Int(document.cropRect.height)) px")
                Spacer()
                Text(document.tool.title)
                if let message { Text(message).foregroundStyle(.secondary) }
                Button("Zoom Out", systemImage: "minus.magnifyingglass") {
                    document.zoom = max(1, document.zoom / 1.25)
                    document.pan = .zero
                }.labelStyle(.iconOnly)
                Text("\(Int(document.zoom * 100))%")
                Button("Zoom In", systemImage: "plus.magnifyingglass") {
                    document.zoom = min(8, document.zoom * 1.25)
                }.labelStyle(.iconOnly)
                Button("Fit") { document.zoom = 1; document.pan = .zero }
                    .help("Fit the image to the window. Scroll to pan when zoomed in.")
                Text("Stroke")
                Slider(value: $document.thickness, in: 1...20).frame(width: 100)
                Text("Text size")
                Slider(value: $document.fontSize, in: 10...100).frame(width: 100)
            }
            .font(.caption)
            .padding(10)
        }
        .frame(minWidth: 800, minHeight: 600)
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

    private func copy() {
        do {
            try ImageExportService.copy(document: document)
            message = "Copied to clipboard"
        } catch {
            self.error = error.localizedDescription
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
