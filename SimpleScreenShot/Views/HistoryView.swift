import SwiftUI
import ImageIO

struct HistoryView: View {
    let history: ScreenshotHistoryService
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var selectedID: UUID?
    @State private var deleteEntry: HistoryEntry?
    @State private var clearRequested = false
    @State private var actionError: String?
    @State private var status: String?

    private var filteredEntries: [HistoryEntry] {
        history.entries.filter { search.isEmpty || $0.filename.localizedCaseInsensitiveContains(search) }
    }
    private var selected: HistoryEntry? {
        history.entries.first { $0.id == selectedID }
    }

    var body: some View {
        VStack {
            HStack {
                Text("Screenshot History").font(.title2.bold())
                Spacer()
                Button("Clear History…") { clearRequested = true }
                    .disabled(history.entries.isEmpty)
                Button("Done") { dismiss() }
            }
            TextField("Search filenames", text: $search)
                .textFieldStyle(.roundedBorder)
            HSplitView {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150))], spacing: 12) {
                        ForEach(filteredEntries) { entry in
                            Button {
                                selectedID = entry.id
                            } label: {
                                VStack(alignment: .leading) {
                                    HistoryThumbnail(url: history.fileURL(for: entry))
                                        .frame(height: 95)
                                    Text(entry.filename).lineLimit(1)
                                    Text(entry.capturedAt.formatted(date: .abbreviated, time: .shortened))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                .padding(6)
                                .background(selectedID == entry.id ? Color.accentColor.opacity(0.2) : .clear,
                                            in: RoundedRectangle(cornerRadius: 6))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(6)
                }
                .frame(minWidth: 350)

                VStack(alignment: .leading, spacing: 10) {
                    if let selected {
                        HistoryThumbnail(url: history.fileURL(for: selected))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        Text(selected.filename).textSelection(.enabled)
                        Text(selected.source).foregroundStyle(.secondary)
                        HStack {
                            Button("Open") {
                                withFile(selected) { url in
                                    if !NSWorkspace.shared.open(url) {
                                        actionError = "The history image could not be opened."
                                    }
                                }
                            }
                            Button("Copy") { copy(selected) }
                            Button("Reveal") { withFile(selected) { NSWorkspace.shared.activateFileViewerSelecting([$0]) } }
                            Button("Delete…") { deleteEntry = selected }
                        }
                    } else {
                        ContentUnavailableView("Select a Screenshot", systemImage: "photo")
                    }
                }
                .padding()
                .frame(minWidth: 300)
            }
            if let message = actionError ?? history.errorMessage ?? status {
                Text(message).font(.callout).foregroundStyle(actionError != nil || history.errorMessage != nil ? .red : .secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding()
        .frame(minWidth: 800, minHeight: 550)
        .confirmationDialog("Delete this history image?", isPresented: Binding(
            get: { deleteEntry != nil },
            set: { if !$0 { deleteEntry = nil } }
        )) {
            Button("Delete", role: .destructive) {
                if let entry = deleteEntry {
                    history.delete(entry)
                    if selectedID == entry.id { selectedID = nil }
                }
                deleteEntry = nil
            }
        } message: { Text("Files saved elsewhere will not be deleted.") }
        .confirmationDialog("Delete all app-managed history images?", isPresented: $clearRequested) {
            Button("Delete History", role: .destructive) { history.clear(); selectedID = nil }
        } message: { Text("Files saved elsewhere will not be deleted.") }
    }

    private func withFile(_ entry: HistoryEntry, action: (URL) -> Void) {
        guard let url = history.fileURL(for: entry), FileManager.default.fileExists(atPath: url.path) else {
            actionError = "This history image is missing. You can remove its history entry."
            return
        }
        actionError = nil
        action(url)
    }

    private func copy(_ entry: HistoryEntry) {
        withFile(entry) { url in
            guard let image = NSImage(contentsOf: url) else {
                actionError = "The history image could not be opened."
                return
            }
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            guard pasteboard.writeObjects([image]) else {
                actionError = "The image could not be copied to the clipboard."
                return
            }
            status = "Copied to clipboard"
        }
    }
}

private struct HistoryThumbnail: View {
    let url: URL?
    var body: some View {
        if let url,
           let source = CGImageSourceCreateWithURL(url as CFURL, nil),
           let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 600,
            kCGImageSourceCreateThumbnailWithTransform: true
           ] as CFDictionary) {
            Image(decorative: image, scale: 1)
                .resizable().scaledToFit()
                .accessibilityLabel("Screenshot preview")
        } else {
            ContentUnavailableView("Image unavailable", systemImage: "photo.badge.exclamationmark")
        }
    }
}
