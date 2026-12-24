import SwiftUI
#if APPSTORE
import StoreKit
#endif

/// The main window: capture panel on the left (scrolls on its own), latest capture on the right,
/// and a slim ad / support bar at the bottom. Narrow windows stack the two panes in one scroll view.
struct MainView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.openWindow) private var openWindow
    @AppStorage("defaultCaptureMode") private var defaultCaptureModeRaw = "region"
    @State private var isWide = true
    @State private var showsAdInfo = false

    /// All Displays only appears with two or more screens; with one it would match Full Screen.
    private var captureModes: [CaptureMode] {
        appState.screenCount > 1 ? CaptureMode.allCases : [.region, .window, .fullScreen]
    }

    /// The highlighted tile that Return triggers (All Displays falls back to Full Screen on one screen).
    private var defaultMode: CaptureMode {
        let mode = CaptureMode(rawValue: defaultCaptureModeRaw) ?? .region
        return mode == .allDisplays && appState.screenCount < 2 ? .fullScreen : mode
    }

    /// While a popover or sheet is up, Return and the ⌘ shortcuts belong to it, not to this window.
    private var isPresentingSomething: Bool {
        appState.showsWindowPicker || showsAdInfo || appState.editor != nil
            || appState.clipboardHistory.needsOnboarding
    }

    var body: some View {
        @Bindable var state = appState

        VStack(spacing: 0) {
            notices
            Group {
                if isWide {
                    HStack(spacing: 0) {
                        ScrollView {
                            capturePanel.padding(16)
                        }
                        .frame(width: 300)
                        Divider()
                        previewPane
                            .padding(20)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 24) {
                            capturePanel
                            previewPane.frame(height: 320)
                        }
                        .padding(16)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            footer
        }
        // Pick the layout from the real window width (ViewThatFits would measure the screenshot's
        // full pixel size and wrongly fall back to the stacked layout).
        .onGeometryChange(for: Bool.self) { $0.size.width >= 700 } action: { isWide = $0 }
        .frame(minWidth: 460, minHeight: 400)
        .toolbar { toolbarContent }
        .task { await state.refreshTargets() }
        .onAppear {
            state.openMainWindow = { openWindow(id: "main") }
            state.openClipboardHistory = { openWindow(id: "clipboardHistory") }
            state.runPendingIntentAction()
        }
        .onChange(of: state.clipboardHistory.needsOnboarding) { _, needsOnboarding in
            if !needsOnboarding { state.runPendingIntentAction() }
        }
        .sheet(isPresented: Binding(
            get: { state.clipboardHistory.needsOnboarding },
            set: { _ in }
        )) {
            WelcomeView(showsAllDisplays: state.screenCount > 1) { enabled in
                state.clipboardHistory.finishOnboarding(enabled: enabled)
            }
            .interactiveDismissDisabled()
        }
        .sheet(item: $state.editor, onDismiss: { appState.editorDidClose() }) { document in
            ScreenshotEditorView(document: document, isLatestCapture: document === appState.lastEditor,
                                 isKeptInHistory: { appState.isKeptInHistory(document) })
        }
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        // A small, quiet brand mark next to the window title.
        ToolbarItem(placement: .navigation) {
            Image(systemName: "dot.viewfinder")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
        }
        .sharedBackgroundVisibility(.hidden)
        ToolbarItem(placement: .primaryAction) {
            SettingsLink {
                Label("Settings", systemImage: "gearshape")
            }
            .help("Settings (⌘,)")
        }
    }

    // MARK: - Notices

    private var serviceWarnings: [String] {
        [appState.history.errorMessage, appState.clipboardHistory.errorMessage, appState.shortcuts.errorMessage]
            .compactMap { $0 }
    }

    private var hasNotices: Bool {
        #if APPSTORE
        let update = false
        #else
        let update = appState.updates.availableUpdate != nil
        #endif
        return !appState.hasScreenPermission || appState.errorMessage != nil || !serviceWarnings.isEmpty || update
    }

    @ViewBuilder
    private var notices: some View {
        if hasNotices {
            VStack(spacing: 8) {
                if !appState.hasScreenPermission {
                    permissionNotice
                }
                #if !APPSTORE
                if let update = appState.updates.availableUpdate {
                    NoticeView(style: .info, message: "SimpleScreenShot \(update.version) is available.") {
                        Button("View Release") { NSWorkspace.shared.open(update.url) }
                    }
                }
                #endif
                if let error = appState.errorMessage {
                    NoticeView(style: .error, message: error, onDismiss: { appState.errorMessage = nil })
                }
                ForEach(serviceWarnings, id: \.self) { warning in
                    NoticeView(style: .warning, message: warning)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            Divider()
        }
    }

    private var permissionMessage: String {
        var message = "Screen Recording permission is needed. Turn on SimpleScreenShot in System Settings › Privacy & Security › Screen & System Audio Recording. If you just allowed it, quit and reopen the app."
        #if !APPSTORE
        // Each GitHub release is signed on its own, so macOS can keep showing an older copy as allowed.
        message += " After an update, if it already looks turned on, select it, remove it with −, then add it again with +."
        #endif
        return message
    }

    private var permissionNotice: some View {
        NoticeView(style: .warning, message: permissionMessage) {
            Button("Request Access") {
                // macOS shows its prompt only once; after that, the switch is in System Settings.
                if PermissionManager.hasRequestedPermission {
                    openScreenRecordingSettings()
                } else {
                    PermissionManager.requestScreenRecordingPermissionIfNeeded()
                }
                Task { await appState.refreshTargets() }
            }
            Button("Open System Settings") { openScreenRecordingSettings() }
            Button("Check Again") {
                Task { await appState.refreshTargets() }
            }
        }
    }

    private func openScreenRecordingSettings() {
        if !PermissionManager.openScreenRecordingSettings() {
            appState.errorMessage = "Could not open System Settings. Open Privacy & Security › Screen & System Audio Recording manually."
        }
    }

    // MARK: - Capture panel

    private var capturePanel: some View {
        @Bindable var state = appState
        let modes = captureModes
        return VStack(alignment: .leading, spacing: 24) {
            section("Capture") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: modes.count == 3 ? 3 : 2),
                          spacing: 10) {
                    ForEach(modes) { mode in
                        if mode == .window {
                            tile(mode)
                                .popover(isPresented: $state.showsWindowPicker, arrowEdge: .trailing) { windowPicker }
                        } else {
                            tile(mode)
                        }
                    }
                }
                Group {
                    if defaultMode == .window {
                        Text("Return opens the window list. Change the default in Settings.")
                    } else {
                        Text("Return captures \(Text(defaultMode.title).fontWeight(.medium)). Change the default in Settings.")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }

            if appState.displays.count > 1 {
                section("Displays") { displaysContent }
            }

            section("Library") { libraryContent }

            #if APPSTORE
            TipJarView()
            #endif

            Label("While you select a region, the toolbar beside it can annotate, pick colors and copy text (OCR). The editor has the same tools for older screenshots.",
                  systemImage: "text.viewfinder")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            content()
        }
    }

    private func tile(_ mode: CaptureMode) -> some View {
        let isDefault = mode == defaultMode
        return Button {
            start(mode)
        } label: {
            VStack(spacing: 7) {
                Image(systemName: mode.symbol)
                    .font(.system(size: 22))
                    .frame(height: 26)
                Text(mode.title)
                    .font(.callout.weight(.medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .padding(.horizontal, 6)
        }
        .buttonStyle(CaptureTileStyle(isProminent: isDefault))
        .keyboardShortcut(isDefault && !isPresentingSomething ? .defaultAction : nil)
        .disabled(!appState.hasScreenPermission || appState.isCapturing)
        .help(mode.help + (isDefault ? " (Return)" : ""))
        .accessibilityLabel("Capture \(mode.title)")
        .accessibilityHint(mode.help)
    }

    private func start(_ mode: CaptureMode) {
        switch mode {
        case .region: appState.captureRegion()
        case .window: appState.showsWindowPicker = true
        case .fullScreen: appState.captureFullScreen()
        case .allDisplays: appState.captureAllDisplays()
        }
    }

    private var windowPicker: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Capture a Window").font(.headline)
                Spacer()
                Button {
                    Task { await appState.refreshTargets() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .help("Refresh the window list")
                .accessibilityLabel("Refresh window list")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            Divider()
            if appState.windows.isEmpty {
                ContentUnavailableView("No Windows", systemImage: "macwindow",
                                       description: Text("Open a window in another app, then refresh."))
                    .frame(height: 180)
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(appState.windows) { window in
                            Button {
                                appState.showsWindowPicker = false
                                appState.captureWindow(id: window.id)
                            } label: {
                                WindowRow(window: window)
                            }
                            .buttonStyle(RowButtonStyle())
                            .accessibilityLabel("Capture \(window.title)")
                        }
                    }
                    .padding(6)
                }
                .frame(height: min(CGFloat(appState.windows.count) * 44 + 12, 360))
            }
        }
        .frame(width: 360)
        .task { await appState.refreshTargets() }
    }

    private var displaysContent: some View {
        let count = appState.selectedDisplayIDs.count
        return VStack(alignment: .leading, spacing: 10) {
            DisplayArrangementView(displays: appState.displays, selection: appState.selectedDisplayIDs) { id in
                appState.setDisplay(id, included: !appState.selectedDisplayIDs.contains(id))
            }
            .frame(height: 100)
            Text("Click a display to include it or leave it out.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                appState.captureSelectedDisplays()
            } label: {
                Label(count == 1 ? "Capture 1 Display" : "Capture \(count) Displays",
                      systemImage: "rectangle.on.rectangle")
                    .frame(maxWidth: .infinity)
            }
            .controlSize(.large)
            .disabled(count == 0 || !appState.hasScreenPermission || appState.isCapturing)
            .help("Captures the highlighted displays together, in one image laid out like your real arrangement.")
        }
    }

    private var libraryContent: some View {
        VStack(spacing: 0) {
            LibraryRow(title: "Screenshot History", symbol: "clock",
                       count: appState.history.entries.count) {
                openWindow(id: "history")
            }
            Divider().padding(.leading, 40)
            LibraryRow(title: "Clipboard History", symbol: "doc.on.clipboard",
                       count: appState.clipboardHistory.entries.count) {
                openWindow(id: "clipboardHistory")
            }
        }
        .padding(4)
        .background(GroupBackground())
    }

    // MARK: - Preview

    @ViewBuilder
    private var previewPane: some View {
        if let shot = appState.lastCapture {
            // After a crop in the editor, show the size that Copy and Save produce.
            let size = appState.lastEditor?.cropRect.size
                ?? CGSize(width: shot.pixelWidth, height: shot.pixelHeight)
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Latest Capture").font(.headline)
                    // A plain String, so pixel sizes read "2880 × 1800" (no thousands separators).
                    Text("\(shot.source) · \(Int(size.width)) × \(Int(size.height)) px · \(shot.capturedAt.formatted(date: .omitted, time: .shortened))" as String)
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Image(nsImage: appState.lastPreview ?? shot.nsImage)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08)))
                    .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { appState.editLastCapture() }
                    .help("Double-click to edit")
                    .accessibilityLabel("Latest screenshot: \(shot.source)")
                    .accessibilityAddTraits(.isImage)
                    .accessibilityAction(named: "Edit") { appState.editLastCapture() }
                HStack(spacing: 8) {
                    Button {
                        appState.editLastCapture()
                    } label: {
                        Label("Edit", systemImage: "pencil.and.outline")
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(previewShortcut("e"))
                    .help("Annotate this screenshot (⌘E)")
                    Button {
                        appState.copyLastCapture()
                    } label: {
                        Label("Copy", systemImage: "doc.on.doc")
                    }
                    .keyboardShortcut(previewShortcut("c"))
                    .help("Copy it with its annotations (⌘C)")
                    Button {
                        appState.saveLastCapture()
                    } label: {
                        Label("Save…", systemImage: "square.and.arrow.down")
                    }
                    .keyboardShortcut(previewShortcut("s"))
                    .help("Save it as PNG, JPEG or PDF (⌘S)")
                    Spacer(minLength: 8)
                    statusLine
                }
                .controlSize(.large)
                .disabled(appState.isCapturing || appState.editor != nil)
            }
        } else {
            VStack(spacing: 10) {
                ContentUnavailableView {
                    Label("No Screenshot Yet", systemImage: "dot.viewfinder")
                } description: {
                    Text("Choose a capture mode to get started. Your latest screenshot appears here.")
                }
                statusLine
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// ⌘E, ⌘C and ⌘S for the latest capture. Off while a popover or sheet is up: SwiftUI also looks for
    /// shortcuts in the main window when the key window (the popover or sheet) doesn't handle them.
    private func previewShortcut(_ key: KeyEquivalent) -> KeyboardShortcut? {
        isPresentingSomething ? nil : KeyboardShortcut(key, modifiers: .command)
    }

    @ViewBuilder
    private var statusLine: some View {
        if appState.isCapturing {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Capturing…")
            }
            .font(.callout)
            .foregroundStyle(.secondary)
        } else if let status = appState.statusMessage {
            Text(status)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .truncationMode(.tail)
        }
    }

    // MARK: - Footer

    /// The ad bar. Supporters (App Store build) don't see it at all.
    @ViewBuilder
    private var footer: some View {
        #if APPSTORE
        if !appState.supporter.isSupporter { footerBar }
        #else
        footerBar
        #endif
    }

    private var footerBar: some View {
        HStack(spacing: 12) {
            #if APPSTORE
            AdBannerView(showsInfo: $showsAdInfo, removeAds: { removeAds() })
            Spacer(minLength: 8)
            removeAdsButton
            #else
            AdBannerView(showsInfo: $showsAdInfo)
            Spacer(minLength: 8)
            supportMenu
            #endif
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity)
        .frame(height: 34)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }

    #if APPSTORE
    private var removeAdsButton: some View {
        let supporter = appState.supporter
        return Button {
            removeAds()
        } label: {
            Label("Remove Ads", systemImage: "heart")
        }
        .buttonStyle(.borderless)
        .fixedSize()
        .disabled(supporter.isPurchasing)
        .help(supporter.product.map {
            "Become a Supporter for \($0.displayPrice): a one-time purchase that removes the ad bar and supports development."
        } ?? "Become a Supporter: a one-time purchase that removes the ad bar and supports development.")
        .task { await supporter.loadProduct() }
    }

    private func removeAds() {
        Task {
            await appState.supporter.purchase()
            if let message = appState.supporter.message { appState.statusMessage = message }
        }
    }
    #endif

    #if !APPSTORE
    private var supportMenu: some View {
        Menu {
            donationButton("Ko-fi", url: "https://ko-fi.com/bluetextin")
            donationButton("Razorpay (UPI, cards)", url: "https://razorpay.me/@bluetext")
            donationButton("BlueTEXT Support", url: "https://bluetextin.stck.me")
            Divider()
            Button("Copy UPI ID") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString("Bluetext.in@UPI", forType: .string)
                appState.statusMessage = "UPI ID copied: Bluetext.in@UPI"
            }
        } label: {
            Label("Donate", systemImage: "heart")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Support development of SimpleScreenShot with a donation")
    }

    private func donationButton(_ title: String, url: String) -> some View {
        Button(title) {
            if let link = URL(string: url) { NSWorkspace.shared.open(link) }
        }
    }
    #endif

    // MARK: - Welcome

    private struct WelcomeView: View {
        /// All Displays exists only with two or more displays connected.
        let showsAllDisplays: Bool
        let finish: (Bool) -> Void
        @State private var recordClipboard = true

        var body: some View {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    Image(nsImage: AppIconImage.current)
                        .resizable()
                        .frame(width: 56, height: 56)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Welcome to SimpleScreenShot").font(.title2.bold())
                        Text("Capture, annotate and share, all on your Mac.")
                            .foregroundStyle(.secondary)
                    }
                }
                VStack(alignment: .leading, spacing: 10) {
                    Label("Click Request Access to allow Screen Recording.", systemImage: "lock.shield")
                    Label("Choose Region, then drag to select an area.", systemImage: "rectangle.dashed")
                    if showsAllDisplays {
                        Label("Use All Displays to capture every screen at once.", systemImage: "display.2")
                    }
                    Label("Add annotations, then press ⌘C to copy.", systemImage: "doc.on.doc")
                    Label("Choose your own keyboard shortcuts in Settings.", systemImage: "keyboard")
                }
                Divider()
                Toggle("Save clipboard history on this Mac", isOn: $recordClipboard)
                Text("Clipboard history can include passwords or other sensitive information. Saved items stay on this Mac until you delete them. Recording starts after you continue and can be turned off in Settings.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 12) {
                    Link("Privacy Policy", destination: URL(string: "https://bluetext.in/assets/nav/privacy")!)
                    Link("Website", destination: URL(string: "https://bluetext.in/assets/nav/marketing")!)
                    Link("Support", destination: URL(string: "mailto:admin@bluetext.in")!)
                }
                .font(.callout)
                HStack {
                    Spacer()
                    Button("Get Started") { finish(recordClipboard) }
                        .keyboardShortcut(.defaultAction)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                }
            }
            .padding(24)
            .frame(width: 520)
        }
    }
}

// MARK: - Capture modes

/// The capture tiles. Raw values match the "defaultCaptureMode" preference.
private enum CaptureMode: String, CaseIterable, Identifiable {
    case region, window, fullScreen, allDisplays

    var id: String { rawValue }

    var title: String {
        switch self {
        case .region: "Region"
        case .window: "Window"
        case .fullScreen: "Full Screen"
        case .allDisplays: "All Displays"
        }
    }

    var symbol: String {
        switch self {
        case .region: "rectangle.dashed"
        case .window: "macwindow"
        case .fullScreen: "display"
        case .allDisplays: "display.2"
        }
    }

    var help: String {
        switch self {
        case .region: "Drag to select part of the screen."
        case .window: "Choose a window to capture."
        case .fullScreen: "Capture the display the pointer is on."
        case .allDisplays: "Capture every display at once, in one image."
        }
    }
}

// MARK: - Pieces

/// A miniature of the display arrangement (like System Settings › Displays).
/// Click a display to include it in "Capture N Displays" or leave it out.
private struct DisplayArrangementView: View {
    let displays: [DisplayOption]
    let selection: Set<CGDirectDisplayID>
    let toggle: (CGDirectDisplayID) -> Void

    private struct Item: Identifiable {
        let display: DisplayOption
        let number: Int
        let rect: CGRect
        var id: CGDirectDisplayID { display.id }
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                ForEach(items(in: proxy.size)) { item in
                    let isOn = selection.contains(item.id)
                    Button {
                        toggle(item.id)
                    } label: {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(isOn ? AnyShapeStyle(Color.accentColor.gradient) : AnyShapeStyle(Color.primary.opacity(0.07)))
                            .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .strokeBorder(isOn ? Color.accentColor : Color.primary.opacity(0.25), lineWidth: 1))
                            .overlay {
                                VStack(spacing: 1) {
                                    Text("\(item.number)")
                                        .font(.caption.weight(.semibold))
                                    if item.rect.width >= 44 && item.rect.height >= 34 {
                                        Text(item.display.name)
                                            .font(.caption2)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                            .minimumScaleFactor(0.8)
                                    }
                                }
                                .padding(.horizontal, 4)
                                .foregroundStyle(isOn ? Color.white : Color.secondary)
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .frame(width: item.rect.width, height: item.rect.height)
                    .position(x: item.rect.midX, y: item.rect.midY)
                    .help(item.display.name)
                    .accessibilityLabel("Display \(item.number), \(item.display.name)")
                    .accessibilityValue(isOn ? "Included" : "Not included")
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
        .padding(8)
        .background(GroupBackground())
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Display arrangement")
    }

    /// Scales the real display frames (bottom-left origin) into the view (top-left origin).
    private func items(in size: CGSize) -> [Item] {
        let frames: [(DisplayOption, CGRect)] = displays.compactMap { display in
            display.frame.isEmpty ? nil : (display, display.frame)
        }
        guard let first = frames.first, size.width > 0, size.height > 0 else { return [] }
        let union = frames.dropFirst().reduce(first.1) { $0.union($1.1) }
        guard union.width > 0, union.height > 0 else { return [] }
        let scale = min(size.width / union.width, size.height / union.height)
        let offsetX = (size.width - union.width * scale) / 2
        let offsetY = (size.height - union.height * scale) / 2
        return frames.enumerated().map { index, pair in
            let frame = pair.1
            let rect = CGRect(x: offsetX + (frame.minX - union.minX) * scale,
                              y: offsetY + (union.maxY - frame.maxY) * scale,
                              width: frame.width * scale,
                              height: frame.height * scale)
                .insetBy(dx: 1.5, dy: 1.5)
            return Item(display: pair.0, number: index + 1, rect: rect)
        }
    }
}

private struct WindowRow: View {
    let window: WindowOption

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: icon)
                .resizable()
                .frame(width: 24, height: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(window.windowTitle.isEmpty ? window.title : window.windowTitle)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if !window.appName.isEmpty {
                    Text(window.appName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .contentShape(Rectangle())
    }

    private var icon: NSImage {
        if window.processID > 0, let icon = NSRunningApplication(processIdentifier: window.processID)?.icon {
            return icon
        }
        return NSImage(systemSymbolName: "macwindow", accessibilityDescription: nil) ?? NSImage()
    }
}

private struct LibraryRow: View {
    let title: String
    let symbol: String
    let count: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .foregroundStyle(.tint)
                    .frame(width: 20)
                Text(title)
                Spacer(minLength: 4)
                Text(count, format: .number)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowButtonStyle())
        .accessibilityLabel("\(title), \(count) items")
        .help("Open \(title)")
    }
}

/// A one-line notice with an optional row of buttons and an optional close button.
private struct NoticeView<Actions: View>: View {
    enum Style {
        case info, warning, error

        var symbol: String {
            switch self {
            case .info: "info.circle.fill"
            case .warning: "exclamationmark.triangle.fill"
            case .error: "xmark.octagon.fill"
            }
        }

        var tint: Color {
            switch self {
            case .info: .accentColor
            case .warning: .orange
            case .error: .red
            }
        }
    }

    let style: Style
    let message: String
    var onDismiss: (() -> Void)?
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: style.symbol)
                .foregroundStyle(style.tint)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                Text(message)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                if Actions.self != EmptyView.self {
                    HStack(spacing: 8) { actions() }
                        .controlSize(.small)
                }
            }
            Spacer(minLength: 0)
            if let onDismiss {
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.borderless)
                .help("Dismiss")
                .accessibilityLabel("Dismiss")
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(style.tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

extension NoticeView where Actions == EmptyView {
    init(style: Style, message: String, onDismiss: (() -> Void)? = nil) {
        self.init(style: style, message: message, onDismiss: onDismiss, actions: { EmptyView() })
    }
}

/// The soft rounded background used for grouped rows (like System Settings).
private struct GroupBackground: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Color.primary.opacity(0.045))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06)))
    }
}

/// Square capture tile. The prominent one is the default capture mode (Return).
private struct CaptureTileStyle: ButtonStyle {
    var isProminent = false

    func makeBody(configuration: Configuration) -> some View {
        TileBody(configuration: configuration, isProminent: isProminent)
    }

    private struct TileBody: View {
        let configuration: ButtonStyleConfiguration
        let isProminent: Bool
        @Environment(\.isEnabled) private var isEnabled
        @State private var isHovering = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
            configuration.label
                .foregroundStyle(isProminent ? AnyShapeStyle(Color.white) : AnyShapeStyle(.primary))
                .background(shape.fill(fill))
                .overlay(shape.strokeBorder(isProminent ? Color.clear : Color.primary.opacity(0.08)))
                .contentShape(shape)
                .opacity(isEnabled ? 1 : 0.4)
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
                .animation(.easeOut(duration: 0.12), value: isHovering)
                .onHover { isHovering = $0 }
        }

        private var fill: Color {
            if isProminent {
                return Color.accentColor.opacity(configuration.isPressed ? 0.8 : (isHovering ? 0.9 : 1))
            }
            return Color.primary.opacity(configuration.isPressed ? 0.14 : (isHovering ? 0.09 : 0.05))
        }
    }
}

/// Plain row with a hover highlight, for lists of actions.
private struct RowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        RowBody(configuration: configuration)
    }

    private struct RowBody: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isEnabled) private var isEnabled
        @State private var isHovering = false

        var body: some View {
            configuration.label
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.12 : (isHovering ? 0.07 : 0))))
                .opacity(isEnabled ? 1 : 0.4)
                .onHover { isHovering = $0 }
        }
    }
}
