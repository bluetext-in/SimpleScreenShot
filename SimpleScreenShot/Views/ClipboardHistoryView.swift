import AppKit
import SwiftUI

/// The "Clipboard History" window: a searchable list of saved clipboard items beside a detail pane.
/// Selection follows Finder: click selects one, ⌘-click toggles, ⇧-click selects a range, ⌘A selects all,
/// Esc clears, Delete asks to delete, Return or double-click copies, ⌘C copies.
struct ClipboardHistoryView: View {
    let history: ClipboardHistoryService

    @AppStorage("clipboardHistorySort") private var sort: ClipboardHistorySort = .newest
    @State private var search = ""
    @State private var selection: Set<UUID> = []
    /// The items the delete confirmation applies to, captured when it was requested.
    @State private var pendingDeletion: Set<UUID> = []
    @State private var isConfirmingDelete = false
    @State private var isConfirmingClear = false
    @State private var showsPrivacyNote = false

    private var query: String {
        search.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The items the list shows, filtered by the search and in the chosen order.
    private var visibleEntries: [ClipboardHistoryEntry] {
        let query = query
        let matches = query.isEmpty ? history.entries : history.entries.filter {
            $0.preview.localizedStandardContains(query) || $0.kind.title.localizedStandardContains(query)
        }
        return sort.sorted(matches)
    }

    var body: some View {
        let visible = visibleEntries
        let selected = visible.filter { selection.contains($0.id) }

        VStack(spacing: 0) {
            HSplitView {
                itemList(visible)
                    .frame(minWidth: 260, idealWidth: 320, maxWidth: .infinity, maxHeight: .infinity)
                ClipboardHistoryDetail(history: history, entries: selected, hasItems: !visible.isEmpty) { ids in
                    requestDelete(ids)
                }
                .frame(minWidth: 300, idealWidth: 520, maxWidth: .infinity, maxHeight: .infinity)
            }
            Divider()
            statusBar
        }
        .frame(minWidth: 640, minHeight: 420)
        .navigationSubtitle(subtitle(visibleCount: visible.count))
        .searchable(text: $search, prompt: "Search clipboard")
        .toolbar { toolbarContent(visible: visible) }
        // A search, a deletion or Clear History can remove items from the list; never keep those selected.
        .onChange(of: visible.map(\.id)) { _, ids in
            let valid = selection.intersection(ids)
            if valid != selection { selection = valid }
        }
        .confirmationDialog(deleteTitle, isPresented: $isConfirmingDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                history.delete(pendingDeletion)
                keepExistingSelection()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Only the saved copies are removed. Original files and what is on the clipboard now are not affected.")
        }
        .confirmationDialog("Clear clipboard history?", isPresented: $isConfirmingClear, titleVisibility: .visible) {
            Button("Clear History", role: .destructive) {
                history.clear()
                keepExistingSelection()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Every saved item will be deleted. Original files and what is on the clipboard now are not affected.")
        }
    }

    // MARK: - List

    private func itemList(_ visible: [ClipboardHistoryEntry]) -> some View {
        List(selection: $selection) {
            ForEach(visible) { entry in
                ClipboardHistoryRow(entry: entry)
                    .tag(entry.id)
            }
        }
        .listStyle(.inset)
        .contextMenu(forSelectionType: UUID.self) { ids in
            contextMenu(for: ids)
        } primaryAction: { ids in
            copy(entries(with: ids))
        }
        .onDeleteCommand(perform: selection.isEmpty ? nil : { requestDelete(selection) })
        .onExitCommand { selection.removeAll() }
        .onCommand(#selector(NSText.copy(_:)), perform: selection.isEmpty ? nil : { copy(entries(with: selection)) })
        .overlay { emptyState(hasVisibleItems: !visible.isEmpty) }
    }

    /// Context menu for the clicked row, or for the whole selection when the clicked row is part of it.
    @ViewBuilder
    private func contextMenu(for ids: Set<UUID>) -> some View {
        let targets = entries(with: ids)
        if !targets.isEmpty {
            Button(targets.count == 1 ? "Copy" : "Copy \(targets.count) Items") { copy(targets) }
            if targets.count > 1 {
                Button("Copy Combined Text") {
                    Task { await history.copyCombinedText(of: targets) }
                }
                .disabled(!targets.contains { $0.kind == .text })
            }
            Divider()
            Button(targets.count == 1 ? "Delete…" : "Delete \(targets.count) Items…", role: .destructive) {
                requestDelete(Set(targets.map(\.id)))
            }
        }
    }

    @ViewBuilder
    private func emptyState(hasVisibleItems: Bool) -> some View {
        if history.entries.isEmpty {
            ContentUnavailableView {
                Label("No Clipboard History", systemImage: "doc.on.clipboard")
            } description: {
                Text(emptyHistoryHint)
            }
        } else if !hasVisibleItems {
            ContentUnavailableView.search(text: query)
        }
    }

    private var emptyHistoryHint: String {
        if history.needsOnboarding { return "Recording starts after you finish the welcome guide." }
        if !history.isEnabled { return "Recording is off. Turn on Record to save what you copy." }
        return "Text, images and files you copy will appear here."
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private func toolbarContent(visible: [ClipboardHistoryEntry]) -> some ToolbarContent {
        ToolbarItem {
            // Toolbars hide a toggle's own text label, which left a bare switch; show the word beside it.
            HStack(spacing: 6) {
                Text("Record")
                    .padding(.leading, 8)
                    .accessibilityHidden(true)
                Toggle("Record Clipboard History",
                       isOn: Binding(get: { history.isEnabled }, set: { history.setEnabled($0) }))
                    .toggleStyle(.switch)
                    .labelsHidden()
            }
            .help(recordHelp)
        }
        ToolbarItem {
            Menu {
                Picker("Sort By", selection: $sort) {
                    ForEach(ClipboardHistorySort.allCases) { option in
                        Text(option.rawValue).tag(option)
                    }
                }
                .pickerStyle(.inline)
            } label: {
                Label("Sort", systemImage: "arrow.up.arrow.down")
            }
            .help("Sort items")
        }
        ToolbarItem {
            Menu {
                Button("Select All") { selection = Set(visible.map(\.id)) }
                    .disabled(visible.isEmpty)
                Divider()
                Button("Clear History…", role: .destructive) { isConfirmingClear = true }
                    .disabled(history.entries.isEmpty)
            } label: {
                Label("More", systemImage: "ellipsis.circle")
            }
            .menuIndicator(.hidden)
            .help("More actions")
        }
    }

    private var recordHelp: String {
        if history.needsOnboarding {
            return "Record Clipboard History. Recording starts after you finish the welcome guide."
        }
        return history.isEnabled
            ? "Record Clipboard History is on. New copies are saved on this Mac."
            : "Record Clipboard History is off. New copies are not saved."
    }

    // MARK: - Status bar

    private var statusBar: some View {
        HStack(spacing: 8) {
            // The line limit is applied here only: set on the whole bar, it would also reach the
            // popover below (presentations inherit the environment) and cut the privacy note to one line.
            statusText
                .lineLimit(1)
            Spacer(minLength: 8)
            Button {
                showsPrivacyNote.toggle()
            } label: {
                Image(systemName: "info.circle")
            }
            .buttonStyle(.borderless)
            .help("How clipboard history is stored")
            .accessibilityLabel("About Clipboard History")
            .popover(isPresented: $showsPrivacyNote, arrowEdge: .top) {
                ClipboardPrivacyNote(needsOnboarding: history.needsOnboarding)
            }
        }
        .font(.caption)
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
    }

    @ViewBuilder
    private var statusText: some View {
        if let error = history.errorMessage {
            Label(error, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
                .help(error)
        } else if let status = history.statusMessage {
            Text(status)
                .foregroundStyle(.secondary)
                .help(status)
        } else if history.needsOnboarding {
            Text("Recording starts after you finish the welcome guide.")
                .foregroundStyle(.secondary)
        }
    }

    private func subtitle(visibleCount: Int) -> String {
        let total = history.entries.count
        let noun = total == 1 ? "item" : "items"
        if total == 0 { return "" }
        if visibleCount != total { return "\(visibleCount) of \(total) \(noun)" }
        return "\(total) \(noun)"
    }

    // MARK: - Actions

    /// The given items in the order the list shows them, ignoring any that are no longer shown.
    private func entries(with ids: Set<UUID>) -> [ClipboardHistoryEntry] {
        visibleEntries.filter { ids.contains($0.id) }
    }

    private func copy(_ entries: [ClipboardHistoryEntry]) {
        guard let first = entries.first else { return }
        Task {
            if entries.count == 1 {
                await history.copy(first)
            } else {
                await history.copy(entries)
            }
        }
    }

    private func requestDelete(_ ids: Set<UUID>) {
        let targets = Set(entries(with: ids).map(\.id))
        guard !targets.isEmpty else { return }
        pendingDeletion = targets
        isConfirmingDelete = true
    }

    /// After deleting, items that could not be deleted stay selected so they are easy to spot.
    private func keepExistingSelection() {
        selection.formIntersection(history.entries.map(\.id))
    }

    private var deleteTitle: String {
        pendingDeletion.count == 1 ? "Delete this clipboard item?" : "Delete \(pendingDeletion.count) clipboard items?"
    }
}

// MARK: - Row

private struct ClipboardHistoryRow: View {
    let entry: ClipboardHistoryEntry

    var body: some View {
        let title = Self.title(for: entry)
        let date = entry.capturedAt.formatted(date: .abbreviated, time: .shortened)
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: entry.kind.symbol)
                .foregroundStyle(.secondary)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .lineLimit(2)
                Text(date)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(entry.kind.title), \(title), \(date)"))
    }

    /// One readable line: text with its line breaks collapsed, or the kind when there is nothing to show.
    private static func title(for entry: ClipboardHistoryEntry) -> String {
        let collapsed = entry.preview
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return collapsed.isEmpty ? entry.kind.title : collapsed
    }
}

// MARK: - Detail

/// A loaded preview, tagged with the item it belongs to so a stale preview is never shown for another item.
private struct LoadedClipboardPreview {
    enum Content {
        case image(NSImage, pixelSize: CGSize)
        case text(String, characterCount: Int, isTruncated: Bool)
        case unavailable
    }

    let id: UUID
    let content: Content
}

/// The right-hand pane: a preview of one item, a summary with bulk actions for several, or a hint for none.
private struct ClipboardHistoryDetail: View {
    let history: ClipboardHistoryService
    /// The selected items, in the order the list shows them.
    let entries: [ClipboardHistoryEntry]
    let hasItems: Bool
    let requestDelete: (Set<UUID>) -> Void

    @State private var preview: LoadedClipboardPreview?

    /// Long text is cut for the preview only; copying always uses the full saved item.
    private static let previewCharacterLimit = 50_000

    private var single: ClipboardHistoryEntry? {
        entries.count == 1 ? entries.first : nil
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .task(id: single?.id) { await loadPreview(for: single) }
    }

    @ViewBuilder
    private var content: some View {
        if let entry = single {
            singleItem(entry)
        } else if entries.count > 1 {
            multipleItems
        } else if hasItems {
            ContentUnavailableView {
                Label("Select an Item", systemImage: "doc.on.clipboard")
            } description: {
                Text("Click to select. ⌘-click or ⇧-click to select several.")
            }
        } else {
            // Always render something: an empty branch drops this pane (and its frames) from the
            // split view, so the layout would jump whenever the history or the search results are empty.
            Color.clear
        }
    }

    // MARK: One item

    private func singleItem(_ entry: ClipboardHistoryEntry) -> some View {
        let loaded = preview?.id == entry.id ? preview?.content : nil
        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Label(entry.kind.title, systemImage: entry.kind.symbol)
                    .font(.headline)
                Text(details(for: entry, loaded: loaded))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            if entry.hasUnsupportedRepresentations == true {
                Label("Some original formats were not saved.", systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            previewArea(for: entry, loaded: loaded)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.fill.quaternary, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            HStack(spacing: 8) {
                Spacer()
                Button("Delete…", role: .destructive) { requestDelete([entry.id]) }
                    .help("Delete this item from clipboard history")
                Button("Copy") {
                    Task { await history.copy(entry) }
                }
                .buttonStyle(.borderedProminent)
                .help("Put this item back on the clipboard")
            }
        }
        .padding(16)
    }

    @ViewBuilder
    private func previewArea(for entry: ClipboardHistoryEntry, loaded: LoadedClipboardPreview.Content?) -> some View {
        switch entry.kind {
        case .image, .text:
            switch loaded {
            case .image(let image, _)?:
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
                    // Never enlarge small images beyond their natural size.
                    .frame(maxWidth: max(image.size.width, 1), maxHeight: max(image.size.height, 1))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(12)
                    .accessibilityLabel("Clipboard image preview")
            case .text(let text, _, let isTruncated)?:
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(text)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if isTruncated {
                            Text("The preview shows the first \(Self.previewCharacterLimit.formatted()) characters. Copy the item to get all of it.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(12)
                }
            case .unavailable?:
                ContentUnavailableView("Preview Unavailable", systemImage: "eye.slash",
                                       description: Text("The saved copy could not be opened."))
            case nil:
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel("Loading preview")
            }
        case .file, .other:
            VStack(spacing: 8) {
                Image(systemName: entry.kind.symbol)
                    .font(.system(size: 40, weight: .light))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text(entry.preview)
                    .multilineTextAlignment(.center)
                    .textSelection(.enabled)
            }
            .padding(16)
        }
    }

    private func details(for entry: ClipboardHistoryEntry, loaded: LoadedClipboardPreview.Content?) -> String {
        var parts = [entry.capturedAt.formatted(date: .abbreviated, time: .standard)]
        switch loaded {
        case .image(_, let size)?:
            parts.append("\(Int(size.width)) × \(Int(size.height)) pixels")
        case .text(_, let count, _)?:
            parts.append(count == 1 ? "1 character" : "\(count.formatted()) characters")
        default:
            break
        }
        return parts.joined(separator: " · ")
    }

    // MARK: Several items

    private var multipleItems: some View {
        let hasText = entries.contains { $0.kind == .text }
        return GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 16) {
                    Image(systemName: "square.stack")
                        .font(.system(size: 44, weight: .light))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    VStack(spacing: 4) {
                        Text("\(entries.count) Items Selected")
                            .font(.title3.weight(.semibold))
                            .monospacedDigit()
                        Text(Self.kindSummary(of: entries))
                            .foregroundStyle(.secondary)
                    }
                    .multilineTextAlignment(.center)
                    VStack(spacing: 8) {
                        Button {
                            Task { await history.copy(entries) }
                        } label: {
                            Text("Copy All").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .help("Put every selected item back on the clipboard as separate items")
                        Button {
                            Task { await history.copyCombinedText(of: entries) }
                        } label: {
                            Text("Copy Combined Text").frame(maxWidth: .infinity)
                        }
                        .disabled(!hasText)
                        .help(hasText
                              ? "Copy the text of the selected text items as one block, one item per line"
                              : "None of the selected items contain text")
                        Button(role: .destructive) {
                            requestDelete(Set(entries.map(\.id)))
                        } label: {
                            Text("Delete \(entries.count)…").frame(maxWidth: .infinity)
                        }
                        .help("Delete the selected items from clipboard history")
                    }
                    // Equal-width buttons, as wide as the widest label.
                    .fixedSize(horizontal: true, vertical: false)
                }
                .padding(16)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    /// For example "3 text, 2 images, 1 file".
    private static func kindSummary(of entries: [ClipboardHistoryEntry]) -> String {
        ClipboardHistoryEntry.Kind.allCases.compactMap { kind -> String? in
            let count = entries.filter { $0.kind == kind }.count
            guard count > 0 else { return nil }
            switch kind {
            case .text: return "\(count) text"
            case .image: return count == 1 ? "1 image" : "\(count) images"
            case .file: return count == 1 ? "1 file" : "\(count) files"
            case .other: return count == 1 ? "1 other item" : "\(count) other items"
            }
        }
        .joined(separator: ", ")
    }

    // MARK: Loading

    private func loadPreview(for entry: ClipboardHistoryEntry?) async {
        guard let entry, entry.kind == .image || entry.kind == .text else {
            preview = nil
            return
        }
        if preview?.id == entry.id { return }
        preview = nil
        let content: LoadedClipboardPreview.Content
        if entry.kind == .image {
            if let image = await history.image(for: entry) {
                content = .image(image, pixelSize: Self.pixelSize(of: image))
            } else {
                content = .unavailable
            }
        } else if let text = await history.text(for: entry) {
            let count = text.count
            let isTruncated = count > Self.previewCharacterLimit
            content = .text(isTruncated ? String(text.prefix(Self.previewCharacterLimit)) : text,
                            characterCount: count, isTruncated: isTruncated)
        } else {
            content = .unavailable
        }
        guard !Task.isCancelled else { return }
        preview = LoadedClipboardPreview(id: entry.id, content: content)
    }

    private static func pixelSize(of image: NSImage) -> CGSize {
        if let rep = image.representations.max(by: { $0.pixelsWide < $1.pixelsWide }),
           rep.pixelsWide > 0, rep.pixelsHigh > 0 {
            return CGSize(width: rep.pixelsWide, height: rep.pixelsHigh)
        }
        return image.size
    }
}

// MARK: - Privacy note

private struct ClipboardPrivacyNote: View {
    let needsOnboarding: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Stored Only on This Mac", systemImage: "lock")
                .font(.headline)
            Group {
                Text("Clipboard history is optional. While Record is on, copied text, images and file references are saved on this Mac until you delete them. This can include sensitive content, such as passwords.")
                Text("Items that apps mark as confidential or temporary, unsupported formats and items over 128 MB are skipped.")
                if needsOnboarding {
                    Text("Recording starts after you finish the welcome guide.")
                }
            }
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .font(.callout)
        .frame(width: 300, alignment: .leading)
        .padding(16)
    }
}
