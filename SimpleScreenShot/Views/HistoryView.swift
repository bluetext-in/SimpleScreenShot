import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// The Screenshot History window: a Finder-style thumbnail grid with multi-selection, a detail pane for the
/// selection, and bulk actions in the toolbar.
///
/// Selection follows Finder: click selects one, ⌘-click toggles, ⇧-click selects a range from the anchor,
/// ⌘A selects everything shown, Esc clears, Delete asks to delete, and Return or a double-click opens the editor.
struct HistoryView: View {
    let history: ScreenshotHistoryService
    @Environment(AppState.self) private var appState
    @AppStorage("historyEnabled") private var historyEnabled = true

    @State private var search = ""
    @State private var selection = HistoryGridSelection()
    @State private var lastClick: HistoryGridClick?
    @State private var pendingDeletion: Set<UUID> = []
    @State private var isConfirmingDelete = false
    @State private var isConfirmingClear = false
    @State private var notice: HistoryNotice?
    @State private var isSaving = false
    @State private var gridWidth: CGFloat = 0
    @FocusState private var isGridFocused: Bool
    @FocusState private var isSearchFocused: Bool

    private static let cellMinimumWidth: CGFloat = 160
    private static let cellMaximumWidth: CGFloat = 220
    private static let gridSpacing: CGFloat = 12

    /// History entries that match the search, newest first. Everything the window shows and acts on comes from here.
    private var visibleEntries: [HistoryEntry] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return history.entries }
        return history.entries.filter {
            $0.filename.localizedCaseInsensitiveContains(query) || $0.source.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        let entries = visibleEntries
        let selected = entries.filter { selection.contains($0.id) }
        VStack(spacing: 0) {
            if history.entries.isEmpty {
                emptyHistory
            } else {
                HSplitView {
                    grid(entries, selected: selected)
                        .frame(minWidth: 340, idealWidth: 640, maxWidth: .infinity, maxHeight: .infinity)
                    detail(selected)
                        .frame(minWidth: 280, idealWidth: 320, maxWidth: 460, maxHeight: .infinity)
                }
            }
            Divider()
            statusBar(visibleCount: entries.count, selectedCount: selected.count)
        }
        .frame(minWidth: 640, minHeight: 420)
        .toolbar { toolbarItems(entries, selected: selected) }
        .searchable(text: $search, placement: .toolbar, prompt: "Search screenshots")
        // Must wrap .searchable: applied inside it, the binding never reports the search field's focus.
        .searchFocused($isSearchFocused)
        .defaultFocus($isGridFocused, true)
        .onChange(of: entries.map(\.id)) { _, ids in
            // Searching or deleting never leaves hidden or removed screenshots selected.
            selection.keep(only: ids)
        }
        .confirmationDialog(deletionTitle, isPresented: $isConfirmingDelete) {
            Button("Delete", role: .destructive) { deletePending() }
        } message: {
            Text("Files saved elsewhere will not be deleted.")
        }
        .confirmationDialog("Clear screenshot history?", isPresented: $isConfirmingClear) {
            Button("Clear History", role: .destructive) { clearHistory() }
        } message: {
            Text(history.entries.count == 1
                 ? "The screenshot in the history will be deleted. Files saved elsewhere will not be deleted."
                 : "All \(history.entries.count) screenshots in the history will be deleted. Files saved elsewhere will not be deleted.")
        }
        .task(id: notice) { await hideNoticeAfterDelay() }
    }

    private var deletionTitle: String {
        pendingDeletion.count == 1 ? "Delete this screenshot?" : "Delete \(pendingDeletion.count) screenshots?"
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private func toolbarItems(_ entries: [HistoryEntry], selected: [HistoryEntry]) -> some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                if selected.count == 1, let entry = selected.first { openInEditor(entry) }
            } label: {
                Label("Edit", systemImage: "pencil.tip.crop.circle")
            }
            .help("Edit the selected screenshot")
            .disabled(selected.count != 1)

            Button {
                copy(selected)
            } label: {
                Label("Copy", systemImage: "doc.on.doc")
            }
            .help("Copy the selected screenshots")
            .disabled(selected.isEmpty)

            Button {
                saveToFolder(selected)
            } label: {
                Label("Save to Folder…", systemImage: "square.and.arrow.down")
            }
            .help("Save copies of the selected screenshots to a folder")
            .disabled(selected.isEmpty || isSaving)

            Button {
                showInFinder(selected)
            } label: {
                Label("Show in Finder", systemImage: "folder")
            }
            .help("Show the selected screenshots in Finder")
            .disabled(selected.isEmpty)

            Button(role: .destructive) {
                requestDelete(selected)
            } label: {
                Label("Delete…", systemImage: "trash")
            }
            .help("Delete the selected screenshots (⌘⌫)")
            // Shortcuts step aside while the search field is focused, so its own text editing keeps working.
            // The Delete key sends U+007F; KeyEquivalent.delete (U+0008) never matches it outside a menu.
            .keyboardShortcut(isSearchFocused ? nil : KeyboardShortcut(KeyEquivalent("\u{7F}"), modifiers: .command))
            .disabled(selected.isEmpty)

            // Shortcuts on buttons inside a toolbar menu only label the items; SwiftUI doesn't match them
            // as key equivalents. The focused grid handles ⌘A and ⌥⌘A itself (see `selectionKeys`).
            Menu {
                Button("Select All") { selectAll(entries) }
                    .keyboardShortcut(isSearchFocused ? nil : KeyboardShortcut("a"))
                    .disabled(entries.isEmpty)
                Button("Deselect All") { selection.clear() }
                    .keyboardShortcut(isSearchFocused ? nil : KeyboardShortcut("a", modifiers: [.command, .option]))
                    .disabled(selected.isEmpty)
                Divider()
                Button("Clear History…", role: .destructive) { isConfirmingClear = true }
                    .disabled(history.entries.isEmpty)
            } label: {
                Label("More", systemImage: "ellipsis.circle")
            }
            .help("Selection and history options")
        }
    }

    // MARK: - Grid

    private func grid(_ entries: [HistoryEntry], selected: [HistoryEntry]) -> some View {
        ScrollViewReader { proxy in
            GeometryReader { geometry in
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: Self.cellMinimumWidth, maximum: Self.cellMaximumWidth),
                                                 spacing: Self.gridSpacing)],
                              alignment: .leading, spacing: Self.gridSpacing) {
                        ForEach(entries) { entry in
                            cell(for: entry, in: entries, selected: selected)
                        }
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { gridWidth = $0 }
                    .padding(16)
                    // Fill the visible area, so clicking anywhere outside a thumbnail clears the selection.
                    .frame(maxWidth: .infinity, minHeight: geometry.size.height, alignment: .topLeading)
                    .contentShape(Rectangle())
                    .onTapGesture { clickEmptySpace() }
                }
                .overlay {
                    if entries.isEmpty { ContentUnavailableView.search(text: search) }
                }
            }
            .background(Color(nsColor: .controlBackgroundColor))
            .focusable(interactions: .edit)
            .focused($isGridFocused)
            .focusEffectDisabled()
            .onKeyPress(.return) { openFromKeyboard(selected) }
            // onMoveCommand never receives ⇧-arrows, so those come through onKeyPress and extend the selection.
            .onKeyPress(keys: [.upArrow, .downArrow, .leftArrow, .rightArrow]) { press in
                extend(with: press, in: entries, proxy: proxy)
            }
            .onMoveCommand { move($0, extending: false, in: entries, proxy: proxy) }
            .onKeyPress(keys: ["a"]) { selectionKeys($0, entries: entries) }
            .onDeleteCommand(perform: selected.isEmpty ? nil : { requestDelete(selected) })
            .onExitCommand { selection.clear() }
            // Edit ▸ Select All (⌘A) and Edit ▸ Copy (⌘C) act on the grid while it has focus.
            .onCommand(#selector(NSText.selectAll(_:)), perform: entries.isEmpty ? nil : { selectAll(entries) })
            .onCommand(#selector(NSText.copy(_:)), perform: selected.isEmpty ? nil : { copy(selected) })
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Screenshots")
        }
    }

    private func cell(for entry: HistoryEntry, in entries: [HistoryEntry], selected: [HistoryEntry]) -> some View {
        let isSelected = selection.contains(entry.id)
        return HistoryGridCell(entry: entry, url: history.fileURL(for: entry), isSelected: isSelected)
            .onTapGesture { click(entry, in: entries) }
            .contextMenu { contextMenu(for: entry, selected: selected) }
            .accessibilityAction { selectOnly(entry) }
            .accessibilityAction(named: isSelected ? "Remove from Selection" : "Add to Selection") {
                toggle(entry, in: entries)
            }
            .accessibilityAction(named: "Open in Editor") { openInEditor(entry) }
    }

    /// Like Finder, right-clicking a selected thumbnail acts on the whole selection; any other thumbnail acts on itself.
    @ViewBuilder
    private func contextMenu(for entry: HistoryEntry, selected: [HistoryEntry]) -> some View {
        let targets = selection.contains(entry.id) ? selected : [entry]
        if targets.count == 1 {
            Button("Edit") { openInEditor(entry) }
            Button("Open in Preview") { openInPreview(entry) }
            Divider()
        }
        Button("Copy") { copy(targets) }
        Button("Save to Folder…") { saveToFolder(targets) }
        Button("Show in Finder") { showInFinder(targets) }
        Divider()
        Button(targets.count == 1 ? "Delete…" : "Delete \(targets.count) Screenshots…", role: .destructive) {
            requestDelete(targets)
        }
    }

    // MARK: - Detail pane

    @ViewBuilder
    private func detail(_ selected: [HistoryEntry]) -> some View {
        if selected.count == 1, let entry = selected.first {
            HistoryDetailView(entry: entry, url: history.fileURL(for: entry),
                              edit: { openInEditor(entry) },
                              openInPreview: { openInPreview(entry) },
                              copy: { copy([entry]) },
                              showInFinder: { showInFinder([entry]) },
                              delete: { requestDelete([entry]) })
        } else if selected.count > 1 {
            HistorySelectionSummary(entries: selected,
                                    previewURLs: selected.prefix(3).map { history.fileURL(for: $0) },
                                    isSaving: isSaving,
                                    copy: { copy(selected) },
                                    saveToFolder: { saveToFolder(selected) },
                                    showInFinder: { showInFinder(selected) },
                                    delete: { requestDelete(selected) })
        } else {
            ContentUnavailableView {
                Label("Select a Screenshot", systemImage: "photo.on.rectangle")
            } description: {
                Text("Click to select. ⌘-click or ⇧-click to select several.")
            }
        }
    }

    private var emptyHistory: some View {
        ContentUnavailableView {
            Label("No Screenshots Yet", systemImage: "photo.on.rectangle.angled")
        } description: {
            Text(historyEnabled
                 ? "Screenshots you capture will appear here."
                 : "Screenshot history is turned off. Turn it on in Settings to keep your recent captures here.")
        } actions: {
            if !historyEnabled {
                SettingsLink { Text("Open Settings…") }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Status line

    private func statusBar(visibleCount: Int, selectedCount: Int) -> some View {
        HStack(spacing: 8) {
            statusMessage
            Spacer(minLength: 12)
            if let summary = summary(visibleCount: visibleCount, selectedCount: selectedCount) {
                Text(summary)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .layoutPriority(1)
            }
        }
        .font(.callout)
        .lineLimit(1)
        .padding(.horizontal, 12)
        .frame(height: 26)
    }

    @ViewBuilder
    private var statusMessage: some View {
        if isSaving {
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini)
                Text("Saving…")
            }
            .foregroundStyle(.secondary)
        } else if let notice {
            Text(notice.text)
                .foregroundStyle(notice.isError ? Color.red : Color.secondary)
                .help(notice.text)
        } else if let error = history.errorMessage {
            Text(error)
                .foregroundStyle(Color.red)
                .help(error)
        } else if !historyEnabled, !history.entries.isEmpty {
            // Otherwise the window looks stuck: older screenshots stay, new captures never appear.
            Text("History is off. New screenshots aren’t added.")
                .foregroundStyle(.secondary)
                .help("Turn on screenshot history in Settings.")
        }
    }

    /// Finder-style counts, such as "3 of 12 selected" or "5 of 12 screenshots" while searching.
    private func summary(visibleCount: Int, selectedCount: Int) -> String? {
        let total = history.entries.count
        guard total > 0 else { return nil }
        if selectedCount > 0 { return "\(selectedCount) of \(visibleCount) selected" }
        return visibleCount == total ? Self.count(total) : "\(visibleCount) of \(Self.count(total))"
    }

    private static func count(_ number: Int) -> String {
        number == 1 ? "1 screenshot" : "\(number) screenshots"
    }

    // MARK: - Selection

    private func click(_ entry: HistoryEntry, in entries: [HistoryEntry]) {
        isGridFocused = true
        let modifiers = NSEvent.modifierFlags
        let command = modifiers.contains(.command)
        let shift = modifiers.contains(.shift)
        // Double-clicks are recognised here rather than with a second tap gesture, which would delay every single click.
        // ⌘- and ⇧-clicks only change the selection: quickly ⌘-clicking an item twice toggles it back instead of
        // opening the editor and dropping the rest of the selection.
        let now = ProcessInfo.processInfo.systemUptime
        if !command, !shift, let lastClick, lastClick.id == entry.id, now - lastClick.time <= NSEvent.doubleClickInterval {
            self.lastClick = nil
            selection.select(entry.id)
            openInEditor(entry)
            return
        }
        lastClick = (command || shift) ? nil : HistoryGridClick(id: entry.id, time: now)
        selection.click(entry.id, in: entries.map(\.id), command: command, shift: shift)
    }

    private func clickEmptySpace() {
        isGridFocused = true
        lastClick = nil
        // As in Finder, ⌘- or ⇧-clicking the background keeps the selection.
        if NSEvent.modifierFlags.isDisjoint(with: [.command, .shift]) { selection.clear() }
    }

    private func selectOnly(_ entry: HistoryEntry) {
        selection.select(entry.id)
        isGridFocused = true
    }

    private func toggle(_ entry: HistoryEntry, in entries: [HistoryEntry]) {
        selection.click(entry.id, in: entries.map(\.id), command: true, shift: false)
    }

    private func selectAll(_ entries: [HistoryEntry]) {
        selection.selectAll(entries.map(\.id))
        isGridFocused = true
    }

    /// Arrow keys move the selection through the grid; with ⇧ they extend it from the anchor.
    private func move(_ direction: MoveCommandDirection, extending: Bool, in entries: [HistoryEntry], proxy: ScrollViewProxy) {
        let columns = max(1, Int((gridWidth + Self.gridSpacing) / (Self.cellMinimumWidth + Self.gridSpacing)))
        let step: Int
        switch direction {
        case .left: step = -1
        case .right: step = 1
        case .up: step = -columns
        case .down: step = columns
        @unknown default: return
        }
        selection.move(by: step, in: entries.map(\.id), extending: extending)
        if let cursor = selection.cursor { proxy.scrollTo(cursor) }
    }

    /// ⇧-arrow keys, which never reach onMoveCommand. Plain arrows are left to onMoveCommand.
    private func extend(with press: KeyPress, in entries: [HistoryEntry], proxy: ScrollViewProxy) -> KeyPress.Result {
        guard press.modifiers.contains(.shift), press.modifiers.isDisjoint(with: [.command, .option, .control]) else {
            return .ignored
        }
        let direction: MoveCommandDirection
        switch press.key {
        case .upArrow: direction = .up
        case .downArrow: direction = .down
        case .leftArrow: direction = .left
        case .rightArrow: direction = .right
        default: return .ignored
        }
        move(direction, extending: true, in: entries, proxy: proxy)
        return .handled
    }

    /// ⌥⌘A deselects everything. ⌘A normally arrives as Edit ▸ Select All (`onCommand`); this catches it otherwise.
    private func selectionKeys(_ press: KeyPress, entries: [HistoryEntry]) -> KeyPress.Result {
        guard press.modifiers.contains(.command), press.modifiers.isDisjoint(with: [.shift, .control]) else {
            return .ignored
        }
        if press.modifiers.contains(.option) {
            selection.clear()
        } else {
            guard !entries.isEmpty else { return .ignored }
            selectAll(entries)
        }
        return .handled
    }

    private func openFromKeyboard(_ selected: [HistoryEntry]) -> KeyPress.Result {
        guard selected.count == 1, let entry = selected.first else { return .ignored }
        openInEditor(entry)
        return .handled
    }

    // MARK: - Actions

    private func openInEditor(_ entry: HistoryEntry) {
        guard let url = existingFile(for: entry) else { return }
        do {
            try appState.openInEditor(imageAt: url, source: entry.source, capturedAt: entry.capturedAt,
                                      historyEntryID: entry.id)
        } catch {
            show(.error(error.localizedDescription))
        }
    }

    private func openInPreview(_ entry: HistoryEntry) {
        guard let url = existingFile(for: entry) else { return }
        let workspace = NSWorkspace.shared
        guard let preview = workspace.urlForApplication(withBundleIdentifier: "com.apple.Preview") else {
            if !workspace.open(url) { show(.error("“\(entry.filename)” could not be opened.")) }
            return
        }
        Task {
            do {
                _ = try await workspace.open([url], withApplicationAt: preview, configuration: NSWorkspace.OpenConfiguration())
            } catch {
                show(.error("“\(entry.filename)” could not be opened in Preview. \(error.localizedDescription)"))
            }
        }
    }

    /// The most image data that Copy puts on the clipboard for several screenshots at once. Every image is
    /// held in memory and on the clipboard together, so larger selections go through Save to Folder instead.
    private static let copyByteLimit = 128 * 1024 * 1024

    /// Puts every selected image on the clipboard as a separate PNG item. The files are read off the main actor.
    private func copy(_ entries: [HistoryEntry]) {
        guard !entries.isEmpty else { return }
        let urls = existingFiles(for: entries)
        guard !urls.isEmpty else {
            show(.error(entries.count == 1 ? "This screenshot’s image is missing." : "The selected screenshots’ images are missing."))
            return
        }
        if urls.count > 1 {
            let totalBytes = urls.reduce(0) { total, url in
                total + ((try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
            }
            guard totalBytes <= Self.copyByteLimit else {
                let size = ByteCountFormatter.string(fromByteCount: Int64(totalBytes), countStyle: .file)
                show(.error("\(Self.count(urls.count)) (\(size)) are too much to copy at once. Select fewer, or use Save to Folder."))
                return
            }
        }
        Task {
            let images = await HistoryFiles.pngData(at: urls)
            guard !images.isEmpty else {
                show(.error("The selected screenshots could not be read."))
                return
            }
            let items = images.map { data in
                let item = NSPasteboardItem()
                item.setData(data, forType: .png)
                return item
            }
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            guard pasteboard.writeObjects(items) else {
                show(.error("The screenshots could not be copied to the clipboard."))
                return
            }
            let failed = entries.count - images.count
            show(failed == 0
                 ? .info("Copied \(Self.count(images.count))")
                 : .error("Copied \(Self.count(images.count)). \(failed) could not be read."))
        }
    }

    /// Asks for a folder and copies the selected images into it without replacing any existing file.
    private func saveToFolder(_ entries: [HistoryEntry]) {
        guard !entries.isEmpty, !isSaving else { return }
        let panel = NSOpenPanel()
        panel.message = entries.count == 1
            ? "Choose a folder for “\(entries[0].filename)”."
            : "Choose a folder for \(Self.count(entries.count))."
        panel.prompt = "Save Here"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        isSaving = true
        Task {
            let result = await history.export(entries, to: folder)
            isSaving = false
            report(result, folder: folder, requested: entries.count)
        }
    }

    private func report(_ result: HistoryExportResult, folder: URL, requested: Int) {
        let name = FileManager.default.displayName(atPath: folder.path)
        if result.failures.isEmpty {
            show(.info("Saved \(Self.count(result.saved.count)) to “\(name)”"))
        } else if result.saved.isEmpty {
            show(.error("Nothing was saved to “\(name)”. \(result.failures[0])"))
        } else {
            show(.error("Saved \(result.saved.count) of \(Self.count(requested)) to “\(name)”; \(result.failures.count) failed. \(result.failures[0])"))
        }
    }

    private func showInFinder(_ entries: [HistoryEntry]) {
        guard !entries.isEmpty else { return }
        let urls = existingFiles(for: entries)
        guard !urls.isEmpty else {
            show(.error(entries.count == 1 ? "This screenshot’s image is missing." : "The selected screenshots’ images are missing."))
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
        if urls.count < entries.count {
            show(.error("\(entries.count - urls.count) of the selected screenshots are missing."))
        }
    }

    private func requestDelete(_ entries: [HistoryEntry]) {
        guard !entries.isEmpty else { return }
        pendingDeletion = Set(entries.map(\.id))
        isConfirmingDelete = true
    }

    private func deletePending() {
        let before = history.entries.count
        history.delete(pendingDeletion)
        let deleted = before - history.entries.count
        // pendingDeletion is left as is: the dialog title reads it while the sheet animates away.
        selection.keep(only: visibleEntries.map(\.id))
        lastClick = nil
        notice = nil
        // On failure the service's own message shows in the status line instead.
        if history.errorMessage == nil, deleted > 0 { show(.info("Deleted \(Self.count(deleted))")) }
    }

    private func clearHistory() {
        history.clear()
        selection.clear()
        lastClick = nil
        notice = nil
        if history.errorMessage == nil { show(.info("Screenshot history cleared")) }
    }

    /// The image file of `entry`, or nil, with an explanation in the status line, when it is missing.
    private func existingFile(for entry: HistoryEntry) -> URL? {
        guard let url = history.fileURL(for: entry), FileManager.default.fileExists(atPath: url.path) else {
            show(.error("The image of “\(entry.filename)” is missing. You can delete it from the history."))
            return nil
        }
        return url
    }

    private func existingFiles(for entries: [HistoryEntry]) -> [URL] {
        entries.compactMap { history.fileURL(for: $0) }.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    private func show(_ notice: HistoryNotice) {
        self.notice = notice
        AccessibilityNotification.Announcement(notice.text).post()
    }

    /// Confirmations fade after a few seconds; errors stay until the next action replaces them.
    private func hideNoticeAfterDelay() async {
        guard let shown = notice, !shown.isError else { return }
        try? await Task.sleep(for: .seconds(4))
        if notice == shown { notice = nil }
    }
}

// MARK: - Selection model

/// Finder-style multi-selection for the grid, independent of any view.
private struct HistoryGridSelection {
    private(set) var ids: Set<UUID> = []
    /// Where ⇧-click and ⇧-arrow ranges start.
    private(set) var anchor: UUID?
    /// The thumbnail last clicked or reached with the arrow keys.
    private(set) var cursor: UUID?
    /// What was selected before the current ⇧ range began, so the range can grow and shrink.
    private var base: Set<UUID> = []

    func contains(_ id: UUID) -> Bool { ids.contains(id) }

    /// A plain click selects only `id`; ⌘ toggles it; ⇧ selects the range from the anchor, in `order`.
    /// ⇧-click without a usable anchor (none yet, or filtered out) acts as a plain click.
    mutating func click(_ id: UUID, in order: [UUID], command: Bool, shift: Bool) {
        if shift, anchor != nil {
            extend(to: id, in: order)
        } else if command {
            if ids.contains(id) { ids.remove(id) } else { ids.insert(id) }
            base = ids.subtracting([id])
            anchor = id
            cursor = id
        } else {
            select(id)
        }
    }

    mutating func select(_ id: UUID) {
        ids = [id]
        base = []
        anchor = id
        cursor = id
    }

    mutating func selectAll(_ order: [UUID]) {
        ids = Set(order)
        base = []
        if anchor == nil { anchor = order.first }
        if cursor == nil { cursor = order.first }
    }

    mutating func clear() {
        self = HistoryGridSelection()
    }

    /// Drops everything that is no longer shown, for example after a search or a deletion.
    mutating func keep(only visible: [UUID]) {
        let visible = Set(visible)
        ids.formIntersection(visible)
        base.formIntersection(visible)
        if let anchor, !visible.contains(anchor) { self.anchor = nil }
        if let cursor, !visible.contains(cursor) { self.cursor = nil }
    }

    /// Moves the cursor by `step` places in `order` (±1 for left and right, ± a row for up and down).
    mutating func move(by step: Int, in order: [UUID], extending: Bool) {
        guard !order.isEmpty, step != 0 else { return }
        guard let cursor, let current = order.firstIndex(of: cursor) else {
            select(step > 0 ? order[0] : order[order.count - 1])
            return
        }
        let last = order.count - 1
        var target = current + step
        if target < 0 {
            target = current
        } else if target > last {
            // Down from a row above the last one lands on the last thumbnail, as in Finder.
            target = step > 1 && current / step < last / step ? last : current
        }
        if extending {
            extend(to: order[target], in: order)
        } else {
            select(order[target])
        }
    }

    private mutating func extend(to id: UUID, in order: [UUID]) {
        guard let anchor, let start = order.firstIndex(of: anchor), let end = order.firstIndex(of: id) else {
            select(id)
            return
        }
        ids = base.union(order[min(start, end)...max(start, end)])
        cursor = id
    }
}

/// The last click on a thumbnail, used to recognise a double-click.
private struct HistoryGridClick {
    let id: UUID
    let time: TimeInterval
}

/// A message for the status line. Every notice is distinct, so repeating an action restarts its timer.
nonisolated private struct HistoryNotice: Equatable, Sendable {
    let id = UUID()
    let text: String
    let isError: Bool

    static func info(_ text: String) -> HistoryNotice { HistoryNotice(text: text, isError: false) }
    static func error(_ text: String) -> HistoryNotice { HistoryNotice(text: text, isError: true) }
}

// MARK: - Grid cell

/// One thumbnail in the grid, with its file name and capture date, and hover and selection states.
private struct HistoryGridCell: View {
    let entry: HistoryEntry
    let url: URL?
    let isSelected: Bool
    @Environment(\.displayScale) private var displayScale
    @State private var isHovered = false

    /// The decoded size of grid thumbnails. The selection stack and the detail placeholder reuse it,
    /// so they hit the same cache entries.
    static func thumbnailPixelSize(scale: CGFloat) -> Int {
        Int((220 * max(scale, 1)).rounded())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HistoryImage(url: url, maxPixelSize: Self.thumbnailPixelSize(scale: displayScale))
                .frame(maxWidth: .infinity)
                .frame(height: 108)
                .background(Color(nsColor: .quaternarySystemFill))
                .clipShape(.rect(cornerRadius: 8, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(0.08),
                                      lineWidth: isSelected ? 3 : 1)
                }
                .overlay(alignment: .bottomTrailing) {
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, Color.accentColor)
                            .font(.title2)
                            .shadow(color: .black.opacity(0.25), radius: 1.5, y: 0.5)
                            .padding(6)
                    }
                }
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.filename)
                    .font(.callout)
                    .truncationMode(.middle)
                Text(entry.capturedAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .padding(.horizontal, 2)
        }
        .padding(6)
        .background(highlight, in: .rect(cornerRadius: 10, style: .continuous))
        .contentShape(.rect(cornerRadius: 10, style: .continuous))
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(entry.filename), \(entry.capturedAt.formatted(date: .abbreviated, time: .shortened))")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private var highlight: Color {
        if isSelected { return Color.accentColor.opacity(0.14) }
        return isHovered ? Color.primary.opacity(0.06) : .clear
    }
}

// MARK: - Detail views

/// The detail pane for one screenshot: a large preview, its details and actions.
/// When the window is short the preview shrinks first, then the pane scrolls, so no button is ever clipped.
private struct HistoryDetailView: View {
    let entry: HistoryEntry
    let url: URL?
    let edit: () -> Void
    let openInPreview: () -> Void
    let copy: () -> Void
    let showInFinder: () -> Void
    let delete: () -> Void

    @Environment(\.displayScale) private var displayScale
    @State private var footerHeight: CGFloat = 240
    @State private var loadedInfo: LoadedInfo?

    private struct LoadedInfo {
        let url: URL
        let info: HistoryImageInfo?
    }

    private static let padding: CGFloat = 16

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(alignment: .leading, spacing: Self.padding) {
                    HistoryImage(url: url, maxPixelSize: 1600, isFramed: true,
                                 fallbackPixelSize: HistoryGridCell.thumbnailPixelSize(scale: displayScale))
                        .frame(maxWidth: .infinity)
                        // The floor is low enough that every button still fits at the window's minimum height.
                        .frame(height: max(120, geometry.size.height - footerHeight - Self.padding * 3))
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Preview of \(entry.filename)")
                        .accessibilityAddTraits(.isImage)
                    footer
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { footerHeight = $0 }
                }
                .padding(Self.padding)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .task(id: url) { await loadInfo() }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text(entry.filename)
                    .font(.headline)
                    .lineLimit(3)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 10, verticalSpacing: 4) {
                    detailRow("Source", entry.source)
                    detailRow("Captured", entry.capturedAt.formatted(date: .long, time: .shortened))
                    // Always present, so the layout doesn't shift while the file header is read.
                    detailRow("Dimensions", currentInfo.map { "\($0.pixelWidth) × \($0.pixelHeight)" } ?? "—")
                    detailRow("Size", currentInfo?.fileSize?.formatted(.byteCount(style: .file)) ?? "—")
                }
                .font(.callout)
            }
            VStack(spacing: 8) {
                Button(action: edit) {
                    Text("Edit").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .help("Annotate this screenshot in the editor (Return)")
                HistoryButtonGrid {
                    Button(action: openInPreview) { Text("Open in Preview").frame(maxWidth: .infinity) }
                    Button(action: copy) { Text("Copy").frame(maxWidth: .infinity) }
                    Button(action: showInFinder) { Text("Show in Finder").frame(maxWidth: .infinity) }
                    Button(role: .destructive, action: delete) { Text("Delete…").frame(maxWidth: .infinity) }
                }
            }
        }
    }

    private func detailRow(_ title: String, _ value: String) -> some View {
        GridRow {
            Text(title)
                .foregroundStyle(.secondary)
                .gridColumnAlignment(.trailing)
            Text(value)
                .monospacedDigit()
                .lineLimit(2)
        }
    }

    private var currentInfo: HistoryImageInfo? {
        guard let loadedInfo, loadedInfo.url == url else { return nil }
        return loadedInfo.info
    }

    private func loadInfo() async {
        guard let url else { return }
        let info = await HistoryFiles.info(of: url)
        guard !Task.isCancelled else { return }
        loadedInfo = LoadedInfo(url: url, info: info)
    }
}

/// The detail pane for several screenshots: a small fanned stack, a count, and bulk actions.
private struct HistorySelectionSummary: View {
    let entries: [HistoryEntry]
    let previewURLs: [URL?]
    let isSaving: Bool
    let copy: () -> Void
    let saveToFolder: () -> Void
    let showInFinder: () -> Void
    let delete: () -> Void

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 16) {
                    HistoryStackedThumbnails(urls: previewURLs)
                    VStack(spacing: 4) {
                        Text("\(entries.count) Screenshots Selected")
                            .font(.title3.weight(.semibold))
                        if let dateRange {
                            Text(dateRange)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .multilineTextAlignment(.center)
                    HistoryButtonGrid {
                        Button(action: copy) { Text("Copy").frame(maxWidth: .infinity) }
                        Button(action: saveToFolder) { Text("Save to Folder…").frame(maxWidth: .infinity) }
                            .disabled(isSaving)
                        Button(action: showInFinder) { Text("Show in Finder").frame(maxWidth: .infinity) }
                        Button(role: .destructive, action: delete) {
                            Text("Delete \(entries.count)…").frame(maxWidth: .infinity)
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, minHeight: geometry.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    /// When the selected screenshots were taken, for example "Dec 20 – 24, 2026".
    private var dateRange: String? {
        let dates = entries.map(\.capturedAt)
        guard let first = dates.min(), let last = dates.max() else { return nil }
        return (first..<last).formatted(.interval.day().month(.abbreviated).year())
    }
}

/// Up to three thumbnails fanned out like a small stack of photos.
private struct HistoryStackedThumbnails: View {
    let urls: [URL?]
    @Environment(\.displayScale) private var displayScale

    private static let angles: [Double] = [0, -7, 7]
    private static let offsets: [CGFloat] = [0, -18, 18]

    var body: some View {
        ZStack {
            ForEach(Array(urls.prefix(3).enumerated()).reversed(), id: \.offset) { index, url in
                HistoryImage(url: url, maxPixelSize: HistoryGridCell.thumbnailPixelSize(scale: displayScale),
                             contentMode: .fill)
                    .frame(width: 150, height: 100)
                    .background(Color(nsColor: .controlBackgroundColor))
                    .clipShape(.rect(cornerRadius: 8, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                    }
                    .shadow(color: .black.opacity(0.18), radius: 4, y: 2)
                    .rotationEffect(.degrees(Self.angles[index]))
                    .offset(x: Self.offsets[index])
            }
        }
        .frame(width: 220, height: 140)
        .accessibilityHidden(true)
    }
}

/// Buttons in two equal columns when every label fits, otherwise in one column, so nothing truncates in a narrow pane.
nonisolated private struct HistoryButtonGrid: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let ideal = idealCellSize(subviews)
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? ideal.width * 2 + spacing
        let rows = rowCount(subviews.count, columns: columnCount(for: width, cellWidth: ideal.width))
        return CGSize(width: width, height: CGFloat(rows) * ideal.height + CGFloat(rows - 1) * spacing)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let ideal = idealCellSize(subviews)
        let columns = columnCount(for: bounds.width, cellWidth: ideal.width)
        let columnWidth = (bounds.width - CGFloat(columns - 1) * spacing) / CGFloat(columns)
        for (index, subview) in subviews.enumerated() {
            let origin = CGPoint(x: bounds.minX + CGFloat(index % columns) * (columnWidth + spacing),
                                 y: bounds.minY + CGFloat(index / columns) * (ideal.height + spacing))
            subview.place(at: origin, proposal: ProposedViewSize(width: columnWidth, height: ideal.height))
        }
    }

    private func idealCellSize(_ subviews: Subviews) -> CGSize {
        subviews.reduce(CGSize.zero) { size, subview in
            let ideal = subview.sizeThatFits(.unspecified)
            return CGSize(width: max(size.width, ideal.width), height: max(size.height, ideal.height))
        }
    }

    private func columnCount(for width: CGFloat, cellWidth: CGFloat) -> Int {
        cellWidth * 2 + spacing <= width ? 2 : 1
    }

    private func rowCount(_ count: Int, columns: Int) -> Int {
        (count + columns - 1) / columns
    }
}

// MARK: - Images

/// A history image decoded at `maxPixelSize` off the main actor and cached, with a light placeholder meanwhile.
private struct HistoryImage: View {
    let url: URL?
    let maxPixelSize: Int
    var contentMode: ContentMode = .fit
    /// Rounds the corners and adds a hairline border and a soft shadow, for the large preview.
    var isFramed = false
    /// A smaller size that is probably cached already (the grid thumbnail), shown until this size is ready.
    var fallbackPixelSize: Int?

    @State private var loaded: Loaded?

    private struct Loaded {
        let key: String
        let image: CGImage?
    }

    private var key: String? {
        url.map { HistoryThumbnailCache.key(for: $0, maxPixelSize: maxPixelSize) }
    }

    var body: some View {
        content
            .task(id: key) { await load() }
    }

    @ViewBuilder
    private var content: some View {
        if let image = displayedImage {
            let picture = Image(decorative: image, scale: 1)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: contentMode)
            if isFramed {
                picture
                    .clipShape(.rect(cornerRadius: 6, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                    }
                    .shadow(color: .black.opacity(0.15), radius: 8, y: 3)
            } else {
                picture
            }
        } else if isMissing {
            Image(systemName: "photo.badge.exclamationmark")
                .font(.title2)
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityLabel("Image unavailable")
        } else if isFramed {
            ProgressView()
                .controlSize(.small)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Color.clear
        }
    }

    private var displayedImage: CGImage? {
        guard let url, let key else { return nil }
        if let loaded, loaded.key == key { return loaded.image }
        if let cached = HistoryThumbnailCache.image(for: key) { return cached }
        guard let fallbackPixelSize else { return nil }
        return HistoryThumbnailCache.image(for: HistoryThumbnailCache.key(for: url, maxPixelSize: fallbackPixelSize))
    }

    private var isMissing: Bool {
        guard url != nil else { return true }
        guard let loaded, loaded.key == key else { return false }
        return loaded.image == nil
    }

    private func load() async {
        guard let url, let key else { return }
        if let cached = HistoryThumbnailCache.image(for: key) {
            loaded = Loaded(key: key, image: cached)
            return
        }
        let image = await HistoryFiles.thumbnail(of: url, maxPixelSize: maxPixelSize)
        // Keep a finished decode even if this view went away; it will likely be shown again soon.
        if let image { HistoryThumbnailCache.insert(image, for: key) }
        guard !Task.isCancelled else { return }
        loaded = Loaded(key: key, image: image)
    }
}

/// Recently decoded history images, keyed by file and decoded size. History files get unique names and are
/// never rewritten, so cached images never go stale.
private enum HistoryThumbnailCache {
    private static let images: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.countLimit = 400
        cache.totalCostLimit = 96 * 1024 * 1024
        return cache
    }()

    static func key(for url: URL, maxPixelSize: Int) -> String {
        "\(maxPixelSize):\(url.path)"
    }

    static func image(for key: String) -> CGImage? {
        images.object(forKey: key as NSString)
    }

    static func insert(_ image: CGImage, for key: String) {
        images.setObject(image, forKey: key as NSString, cost: image.bytesPerRow * image.height)
    }
}

/// Pixel dimensions and file size of a history image.
nonisolated private struct HistoryImageInfo: Sendable {
    let pixelWidth: Int
    let pixelHeight: Int
    let fileSize: Int64?
}

/// File reading and decoding for the history window. Everything here runs off the main actor.
nonisolated private enum HistoryFiles {
    private static let decodeLimiter = HistoryDecodeLimiter(limit: 3)

    /// A downscaled, fully decoded copy of the image at `url`, or nil when it cannot be read.
    @concurrent
    static func thumbnail(of url: URL, maxPixelSize: Int) async -> CGImage? {
        await decodeLimiter.acquire()
        let image = Task.isCancelled ? nil : makeThumbnail(of: url, maxPixelSize: maxPixelSize)
        await decodeLimiter.release()
        return image
    }

    /// Pixel dimensions, read from the file header without decoding the image, and the file size.
    @concurrent
    static func info(of url: URL) async -> HistoryImageInfo? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else { return nil }
        let fileSize = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize.map(Int64.init)
        return HistoryImageInfo(pixelWidth: width, pixelHeight: height, fileSize: fileSize)
    }

    /// The bytes of every readable PNG in `urls`, skipping files that are missing or damaged.
    @concurrent
    static func pngData(at urls: [URL]) async -> [Data] {
        urls.compactMap { url in
            guard let data = try? Data(contentsOf: url),
                  let source = CGImageSourceCreateWithData(data as CFData, nil),
                  CGImageSourceGetCount(source) > 0,
                  CGImageSourceGetType(source) as String? == UTType.png.identifier else { return nil }
            return data
        }
    }

    private static func makeThumbnail(of url: URL, maxPixelSize: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            return nil
        }
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            // Decode now, on this background thread, rather than lazily when the image is first drawn.
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ] as CFDictionary
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options)
    }
}

/// Lets only a few large PNGs decode at once, so opening a long history neither spikes memory
/// nor occupies every thread.
private actor HistoryDecodeLimiter {
    private let limit: Int
    private var running = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(limit: Int) {
        self.limit = limit
    }

    func acquire() async {
        guard running >= limit else {
            running += 1
            return
        }
        await withCheckedContinuation { waiting.append($0) }
    }

    func release() {
        if waiting.isEmpty {
            running -= 1
        } else {
            // Hand the slot straight to the next waiting decode.
            waiting.removeFirst().resume()
        }
    }
}
