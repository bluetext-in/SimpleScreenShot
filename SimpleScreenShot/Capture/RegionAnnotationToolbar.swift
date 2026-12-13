import SwiftUI

struct RegionAnnotationToolbar: View {
    @Bindable var document: AnnotationDocument
    let beginEditing: () -> Void
    let copy: () -> Void
    let capture: () -> Void
    let cancel: () -> Void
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
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
    }
}
