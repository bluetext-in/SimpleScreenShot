import SwiftUI

struct ClipboardHistoryView: View {
    let history: ClipboardHistoryService
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var sort: ClipboardHistorySort = .newest
    @State private var selectedID: UUID?
    @State private var entryToDelete: ClipboardHistoryEntry?
    @State private var clearRequested = false
    @State private var selectedImage: NSImage?
    @State private var selectedText: String?

    private var selected: ClipboardHistoryEntry? {
        history.entries.first { $0.id == selectedID }
    }

    private var filteredEntries: [ClipboardHistoryEntry] {
        sort.sorted(history.entries.filter {
            search.isEmpty || $0.preview.localizedCaseInsensitiveContains(search)
                || $0.kind.title.localizedCaseInsensitiveContains(search)
        })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Clipboard History", systemImage: "doc.on.clipboard")
                    .font(.title2.bold())
                Spacer()
                Button("Clear History…") { clearRequested = true }
                    .disabled(history.entries.isEmpty)
                Button("Done") { dismiss() }
            }

            Toggle("Record clipboard history", isOn: Binding(
                get: { history.isEnabled },
                set: { history.setEnabled($0) }
            ))
            if history.needsOnboarding {
                Text("Complete the welcome guide before clipboard recording starts.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Text("Optional: copied text, images and file references are stored locally until you delete them. Sensitive content may be saved. Some formats, confidential or temporary items, and items over 128 MB are skipped.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                TextField("Search clipboard history", text: $search)
                    .textFieldStyle(.roundedBorder)
                Picker("Sort", selection: $sort) {
                    ForEach(ClipboardHistorySort.allCases) { option in
                        Text(option.rawValue).tag(option)
                    }
                }
                .frame(width: 180)
            }

            HSplitView {
                List(selection: $selectedID) {
                    ForEach(filteredEntries) { entry in
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: entry.kind.symbol)
                                .foregroundStyle(.tint)
                                .frame(width: 24)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(entry.preview).lineLimit(2)
                                Text("\(entry.kind.title) · \(entry.capturedAt.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 3)
                        .tag(entry.id)
                    }
                }
                .frame(minWidth: 250)

                VStack(alignment: .leading, spacing: 12) {
                    if let selected {
                        Label(selected.kind.title, systemImage: selected.kind.symbol)
                            .font(.headline)
                        Text(selected.capturedAt.formatted(date: .abbreviated, time: .standard))
                            .font(.caption).foregroundStyle(.secondary)
                        if selected.hasUnsupportedRepresentations == true {
                            Label("Some original formats were not saved.", systemImage: "exclamationmark.triangle")
                                .font(.caption).foregroundStyle(.orange)
                        }
                        if let selectedImage {
                            Image(nsImage: selectedImage)
                                .resizable().scaledToFit()
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .accessibilityLabel("Clipboard image preview")
                        } else if selected.kind == .text {
                            ScrollView {
                                Text(selectedText ?? "Loading…")
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .frame(maxHeight: .infinity)
                        } else {
                            Text(selected.preview)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        }
                        HStack {
                            Button {
                                Task { await history.copy(selected) }
                            } label: {
                                Label("Copy", systemImage: "doc.on.doc")
                            }
                            .buttonStyle(.borderedProminent)
                            Button(role: .destructive) {
                                entryToDelete = selected
                            } label: {
                                Label("Delete…", systemImage: "trash")
                            }
                        }
                    } else {
                        ContentUnavailableView("Select an Item", systemImage: "doc.on.clipboard",
                                               description: Text("Choose an item to preview or copy it again."))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .padding()
                .frame(minWidth: 270)
            }
            .background(.quaternary.opacity(0.25), in: RoundedRectangle(cornerRadius: 8))

            if let message = history.errorMessage ?? history.statusMessage {
                Text(message)
                    .font(.callout)
                    .foregroundStyle(history.errorMessage == nil ? Color.secondary : Color.red)
            }
        }
        .padding()
        .frame(minWidth: 750, minHeight: 520)
        .task(id: selectedID) {
            selectedImage = nil
            selectedText = nil
            guard let selected else { return }
            if selected.kind == .image {
                let image = await history.image(for: selected)
                if !Task.isCancelled { selectedImage = image }
            } else if selected.kind == .text {
                let text = await history.text(for: selected)
                if !Task.isCancelled { selectedText = text }
            }
        }
        .confirmationDialog("Delete this clipboard item?", isPresented: Binding(
            get: { entryToDelete != nil },
            set: { if !$0 { entryToDelete = nil } }
        )) {
            Button("Delete", role: .destructive) {
                if let entryToDelete {
                    history.delete(entryToDelete)
                    if selectedID == entryToDelete.id { selectedID = nil }
                }
                entryToDelete = nil
            }
        } message: {
            Text("This deletes the saved copy, not the original file or the current clipboard.")
        }
        .confirmationDialog("Delete all clipboard history?", isPresented: $clearRequested) {
            Button("Delete History", role: .destructive) {
                history.clear()
                selectedID = nil
            }
        } message: {
            Text("This deletes saved clipboard items, not original files or the current clipboard.")
        }
    }
}
