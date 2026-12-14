import SwiftUI

struct MainView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        @Bindable var state = appState

        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(nsImage: AppIconImage.current)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 42, height: 42)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 2) {
                    Text("SimpleScreenShot").font(.title2.bold())
                    Text("Capture and annotate, entirely on your Mac.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                SettingsLink {
                    Label("Settings", systemImage: "gearshape")
                }
            }

            if !state.hasScreenPermission {
                permissionBanner
            }

            #if !APPSTORE
            if let update = state.updates.availableUpdate {
                HStack {
                    Label("SimpleScreenShot \(update.version) is available.", systemImage: "arrow.down.circle")
                        .font(.callout)
                    Button("View Release") { NSWorkspace.shared.open(update.url) }
                }
            }
            #endif

            if let error = state.errorMessage {
                Label(error, systemImage: "xmark.octagon.fill")
                    .foregroundStyle(.red)
                    .font(.callout)
                    .accessibilityLabel("Error: \(error)")
            } else if let status = state.statusMessage {
                Text(status)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            if let error = state.history.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                    .font(.callout)
            }
            if let error = state.clipboardHistory.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                    .font(.callout)
            }
            if let error = state.shortcuts.errorMessage {
                Label(error, systemImage: "keyboard")
                    .foregroundStyle(.orange)
                    .font(.callout)
            }

            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 16) {
                    captureControls(state: state).frame(width: 330)
                    preview(state: state).frame(minWidth: 300, maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(minWidth: 660, maxHeight: .infinity)

                ScrollView {
                    VStack(spacing: 16) {
                        captureControls(state: state)
                        preview(state: state).frame(minHeight: 230)
                    }
                }
            }
        }
        .padding(20)
        .frame(minWidth: 520, minHeight: 560)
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
            WelcomeView { enabled in
                state.clipboardHistory.finishOnboarding(enabled: enabled)
            }
            .interactiveDismissDisabled()
        }
        .sheet(item: $state.editor) { document in
            ScreenshotEditorView(document: document)
        }
    }

    private struct WelcomeView: View {
        let finish: (Bool) -> Void
        @State private var recordClipboard = true

        var body: some View {
            VStack(alignment: .leading, spacing: 16) {
                Label("Welcome to SimpleScreenShot", systemImage: "viewfinder")
                    .font(.title2.bold())
                Text("A quick way to capture and edit screenshots on your Mac.")
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 10) {
                    Label("Click Request Access to allow Screen Recording.", systemImage: "lock.shield")
                    Label("Choose Capture Region, then drag to select an area.", systemImage: "selection.pin.in.out")
                    Label("Add annotations, then press Command-C to copy.", systemImage: "doc.on.doc")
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
                    Link("Marketing", destination: URL(string: "https://bluetext.in/assets/nav/marketing")!)
                    Link("Support", destination: URL(string: "mailto:admin@bluetext.in")!)
                }
                .font(.callout)
                HStack {
                    Spacer()
                    Button("Get Started") { finish(recordClipboard) }
                        .keyboardShortcut(.defaultAction)
                        .buttonStyle(.borderedProminent)
                }
            }
            .padding(24)
            .frame(width: 520)
        }
    }

    private var permissionBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Screen Recording permission is required", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .font(.headline)
            Text("Enable SimpleScreenShot in System Settings › Privacy & Security › Screen & System Audio Recording. If you just granted access, quit and reopen the app.")
                .font(.callout)
                .foregroundStyle(.secondary)
            HStack {
                Button("Request Access") {
                    PermissionManager.requestScreenRecordingPermissionIfNeeded()
                    Task { await appState.refreshTargets() }
                }
                Button("Open System Settings") {
                    if !PermissionManager.openScreenRecordingSettings() {
                        appState.errorMessage = "Could not open System Settings. Open Privacy & Security › Screen & System Audio Recording manually."
                    }
                }
                Button("Check Again") {
                    Task { await appState.refreshTargets() }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }

    private func captureControls(state: AppState) -> some View {
        VStack(spacing: 12) {
            captureGroup(state: state)
            #if APPSTORE
            TipJarView()
            #else
            donationBox
            #endif
        }
    }

    #if !APPSTORE
    private var donationBox: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                Text("SimpleScreenShot is free and works offline. If it saves you time, a small donation helps fund new features.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    donationButton("Ko-fi", url: "https://ko-fi.com/bluetextin")
                    donationButton("Razorpay", url: "https://razorpay.me/@bluetext")
                }
                HStack {
                    donationButton("More ways", url: "https://bluetextin.stck.me")
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString("Bluetext.in@UPI", forType: .string)
                        appState.statusMessage = "UPI ID copied: Bluetext.in@UPI"
                    } label: {
                        Label("Copy UPI", systemImage: "indianrupeesign")
                            .frame(maxWidth: .infinity)
                    }
                    .help("Copies the UPI ID Bluetext.in@UPI")
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            Label("Support SimpleScreenShot", systemImage: "heart.fill")
                .font(.headline)
                .foregroundStyle(.pink)
        }
    }

    private func donationButton(_ title: String, url: String) -> some View {
        Button {
            if let link = URL(string: url) { NSWorkspace.shared.open(link) }
        } label: {
            Text(title).frame(maxWidth: .infinity)
        }
        .help(url)
    }
    #endif

    private func captureGroup(state: AppState) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 14) {
                Button {
                    state.captureRegion()
                } label: {
                    Label("Capture Region", systemImage: "viewfinder")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!state.hasScreenPermission || state.isCapturing)

                HStack {
                    Button {
                        state.captureFullScreen()
                    } label: {
                        Label("Full Screen", systemImage: "display")
                            .frame(maxWidth: .infinity)
                    }
                    .accessibilityHint("Captures the display under the mouse cursor")
                    Button {
                        state.captureDefault()
                    } label: {
                        Label("Default", systemImage: "camera")
                            .frame(maxWidth: .infinity)
                    }
                }
                .disabled(!state.hasScreenPermission || state.isCapturing)

                Label("The capture toolbar also has a color picker (eyedropper) and OCR (text icon) to read and copy text from your selection. Both work in the editor for older captures from History too.", systemImage: "text.viewfinder")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Divider()

                VStack(alignment: .leading, spacing: 6) {
                    Text("DISPLAY").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    HStack {
                        Picker("Display", selection: Bindable(state).selectedDisplayID) {
                            if state.selectedDisplayID == nil {
                                Text("No display").tag(CGDirectDisplayID?.none)
                            }
                            ForEach(state.displays) { display in
                                Text(display.name).tag(display.id as CGDirectDisplayID?)
                            }
                        }
                        .labelsHidden()
                        .disabled(state.displays.isEmpty || state.isCapturing)
                        Button("Capture") { state.captureSelectedDisplay() }
                            .disabled(state.selectedDisplayID == nil || state.isCapturing)
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("WINDOW").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    HStack {
                        Picker("Window", selection: Bindable(state).selectedWindowID) {
                            ForEach(state.windows) { window in
                                Text(window.title).tag(window.id as CGWindowID?)
                            }
                        }
                        .labelsHidden()
                        .disabled(state.windows.isEmpty || state.isCapturing)
                        Button("Capture") { state.captureSelectedWindow() }
                            .disabled(state.selectedWindowID == nil || state.isCapturing)
                    }
                }

                Divider()
                HStack {
                    Button {
                        openWindow(id: "history")
                    } label: {
                        Label("History", systemImage: "clock")
                            .frame(maxWidth: .infinity)
                    }
                    Button {
                        openWindow(id: "clipboardHistory")
                    } label: {
                        Label("Clipboard", systemImage: "doc.on.clipboard")
                            .frame(maxWidth: .infinity)
                    }
                }
                Button {
                    Task { await state.refreshTargets() }
                } label: {
                    Label("Refresh Capture Lists", systemImage: "arrow.clockwise")
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            Label("New Capture", systemImage: "camera.viewfinder")
                .font(.headline)
        }
    }

    @ViewBuilder
    private func preview(state: AppState) -> some View {
        if let shot = state.lastCapture {
            VStack(alignment: .leading, spacing: 10) {
                Label("Latest Capture", systemImage: "photo").font(.headline)
                Image(nsImage: shot.nsImage)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.black.opacity(0.05))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .accessibilityLabel("Last screenshot of \(shot.source)")
                Text("\(shot.pixelWidth) × \(shot.pixelHeight) px · \(shot.capturedAt.formatted(date: .abbreviated, time: .standard))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button {
                    state.editor = state.lastEditor
                } label: {
                    Label("Edit Screenshot", systemImage: "pencil.and.outline")
                }
            }
            .padding(14)
            .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 10))
        } else {
            ContentUnavailableView("No Screenshot Yet", systemImage: "photo",
                                   description: Text("Capture a screen, display, or window to see it here."))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 10))
        }
    }
}
