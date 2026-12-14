import SwiftUI
import ServiceManagement

struct SettingsView: View {
    @Environment(AppState.self) private var state
    @Environment(\.openWindow) private var openWindow
    @AppStorage("showSelectionDimensions") private var showDimensions = true
    @AppStorage("selectionRed") private var selectionRed = 0.1
    @AppStorage("selectionGreen") private var selectionGreen = 0.5
    @AppStorage("selectionBlue") private var selectionBlue = 1.0
    @AppStorage("showMenuBarIcon") private var showMenuBarIcon = true
    @AppStorage(UpdateChecker.defaultsKey) private var checkForUpdates = true
    @AppStorage("defaultCaptureMode") private var defaultCaptureMode = "region"
    @AppStorage("captureBehavior") private var captureBehavior = "edit"
    @AppStorage("annotationRed") private var red = 1.0
    @AppStorage("annotationGreen") private var green = 0.23
    @AppStorage("annotationBlue") private var blue = 0.19
    @AppStorage("annotationThickness") private var thickness = 4.0
    @AppStorage("annotationFontSize") private var fontSize = 28.0
    @AppStorage("defaultImageFormat") private var imageFormat = "PNG"
    @AppStorage("jpegQuality") private var jpegQuality = 0.9
    @AppStorage("filenameFormat") private var filenameFormat = "timestamp"
    @AppStorage("historyEnabled") private var historyEnabled = true
    @AppStorage("historyLimit") private var historyLimit = 100
    @State private var confirmClear = false
    @State private var loginError: String?
    @State private var loginEnabled = SMAppService.mainApp.status == .enabled
    @State private var saveFolderName = SaveLocationService.folderName
    @State private var folderError: String?
    @State private var privacyError: String?

    var body: some View {
        TabView {
            Form {
                Toggle("Launch at login", isOn: Binding(
                    get: { loginEnabled },
                    set: { enabled in
                        do {
                            if enabled { try SMAppService.mainApp.register() }
                            else { try SMAppService.mainApp.unregister() }
                            loginEnabled = SMAppService.mainApp.status == .enabled
                            if enabled && !loginEnabled {
                                loginError = "Enable SimpleScreenShot in System Settings › General › Login Items."
                            } else {
                                loginError = nil
                            }
                        } catch {
                            loginEnabled = SMAppService.mainApp.status == .enabled
                            loginError = error.localizedDescription
                        }
                    }
                ))
                Text("Launch at login keeps SimpleScreenShot running so menu-bar and global shortcuts remain available after sign-in.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle("Show menu bar icon", isOn: $showMenuBarIcon)
                Toggle("Check for updates automatically", isOn: $checkForUpdates)
                HStack {
                    Button("Check Now") {
                        Task { await state.updates.check(manual: true) }
                    }
                    .disabled(state.updates.isChecking)
                    if let message = state.updates.statusMessage {
                        Text(message).font(.caption).foregroundStyle(.secondary)
                    }
                    if let update = state.updates.availableUpdate {
                        Button("View Release") { NSWorkspace.shared.open(update.url) }
                    }
                }
                Text("Update checks only read the latest version number from GitHub. Nothing is downloaded or installed automatically.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker("Default capture mode", selection: $defaultCaptureMode) {
                    Text("Region").tag("region")
                    Text("Full Screen").tag("fullScreen")
                    Text("Selected Window").tag("window")
                }
                if let loginError { Text(loginError).foregroundStyle(.red) }
            }
            .padding()
            .tabItem { Label("General", systemImage: "gearshape") }

            Form {
                Toggle("Show selection dimensions", isOn: $showDimensions)
                ColorPicker("Selection border", selection: Binding(
                    get: { Color(red: selectionRed, green: selectionGreen, blue: selectionBlue) },
                    set: { color in
                        guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return }
                        selectionRed = rgb.redComponent
                        selectionGreen = rgb.greenComponent
                        selectionBlue = rgb.blueComponent
                    }
                ), supportsOpacity: false)
                Picker("After capture", selection: $captureBehavior) {
                    Text("Open Editor").tag("edit")
                    Text("Copy Immediately").tag("copy")
                    Text("Show Save Dialog").tag("save")
                }
            }
            .padding()
            .tabItem { Label("Capture", systemImage: "viewfinder") }

            Form {
                ColorPicker("Default annotation color", selection: Binding(
                    get: { Color(red: red, green: green, blue: blue) },
                    set: { color in
                        guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return }
                        red = rgb.redComponent
                        green = rgb.greenComponent
                        blue = rgb.blueComponent
                    }
                ), supportsOpacity: false)
                HStack {
                    Text("Line thickness")
                    Slider(value: $thickness, in: 1...20)
                    Text(thickness.formatted(.number.precision(.fractionLength(0))))
                }
                HStack {
                    Text("Font size")
                    Slider(value: $fontSize, in: 10...100)
                    Text(fontSize.formatted(.number.precision(.fractionLength(0))))
                }
                Text("These defaults apply to new screenshots.")
                    .foregroundStyle(.secondary)
            }
            .padding()
            .tabItem { Label("Editor", systemImage: "pencil.tip") }

            Form {
                Picker("Default format", selection: $imageFormat) {
                    Text("PNG").tag("PNG")
                    Text("JPEG").tag("JPEG")
                    Text("PDF").tag("PDF")
                }
                HStack {
                    Text("JPEG quality")
                    Slider(value: $jpegQuality, in: 0.1...1)
                    Text(jpegQuality.formatted(.percent.precision(.fractionLength(0))))
                }
                Picker("Filename format", selection: $filenameFormat) {
                    Text("Date and time").tag("timestamp")
                    Text("Compact date and time").tag("compact")
                    Text("Date only").tag("dateOnly")
                }
                HStack {
                    Text("Default folder")
                    Text(saveFolderName ?? "System default").lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button("Choose…") {
                        do {
                            if try SaveLocationService.chooseFolder() {
                                saveFolderName = SaveLocationService.folderName
                            }
                            folderError = nil
                        } catch { folderError = error.localizedDescription }
                    }
                    if saveFolderName != nil {
                        Button("Reset") {
                            SaveLocationService.clearFolder()
                            saveFolderName = nil
                            folderError = nil
                        }
                    }
                }
                if let folderError { Text(folderError).foregroundStyle(.red) }
            }
            .padding()
            .tabItem { Label("Saving", systemImage: "square.and.arrow.down") }

            Form {
                Toggle("Keep local screenshot history", isOn: $historyEnabled)
                Stepper("Maximum screenshots: \(historyLimit)", value: $historyLimit, in: 1...1000)
                    .disabled(!historyEnabled)
                Text("History stores original captures in the app's local Application Support folder. The limit is applied when a capture is added.")
                    .foregroundStyle(.secondary)
                Button("Clear History…") { confirmClear = true }
                    .disabled(state.history.entries.isEmpty)
                if let error = state.history.errorMessage {
                    Text(error).foregroundStyle(.red)
                }
                Divider()
                Toggle("Record clipboard history", isOn: Binding(
                    get: { state.clipboardHistory.isEnabled },
                    set: { state.clipboardHistory.setEnabled($0) }
                ))
                if state.clipboardHistory.needsOnboarding {
                    Text("Complete the welcome guide before clipboard recording starts.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Text("Clipboard recording is optional and may save sensitive content locally until you delete it. Some formats and items marked confidential or temporary are skipped.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Open Clipboard History") { openWindow(id: "clipboardHistory") }
                if let error = state.clipboardHistory.errorMessage {
                    Text(error).foregroundStyle(.red)
                }
            }
            .padding()
            .tabItem { Label("History", systemImage: "clock") }

            VStack(alignment: .leading, spacing: 12) {
                Text("Shortcuts are disabled until you assign them. macOS shortcut conflicts are rejected.")
                ForEach(ShortcutAction.allCases) { action in
                    HStack {
                        Text(action.title).frame(width: 220, alignment: .leading)
                        ShortcutRecorder(action: action, manager: state.shortcuts)
                            .frame(width: 160, height: 26)
                        Button("Clear") { state.shortcuts.clear(action) }
                            .disabled(state.shortcuts.bindings[action] == nil)
                    }
                }
                Text("These shortcuts work while SimpleScreenShot is running. To launch a capture when it is closed, add a keyboard shortcut to a SimpleScreenShot action in Apple's Shortcuts app. Other apps may also respond to the same shortcut.")
                    .font(.caption).foregroundStyle(.secondary)
                if let error = state.shortcuts.errorMessage {
                    Text(error).font(.caption).foregroundStyle(.red)
                }
                Spacer()
            }
            .padding()
            .tabItem { Label("Shortcuts", systemImage: "keyboard") }

            VStack(alignment: .leading, spacing: 12) {
                Text("Screen Recording access is needed to capture the screen. macOS controls this permission.")
                Text("Screenshots are processed locally. Screenshot and optional clipboard history are stored in Application Support. Clipboard history may contain sensitive content. The app never uploads screenshots or clipboard content. Its only network request is the optional update check, which asks GitHub (api.github.com) for the latest release version; GitHub sees your IP address like any web request. Turn it off in General.")
                HStack {
                    Button("Privacy Policy") {
                        openPublishingURL("https://bluetext.in/assets/nav/privacy")
                    }
                    Button("Marketing") {
                        openPublishingURL("https://bluetext.in/assets/nav/marketing")
                    }
                    Button("Email Support") {
                        openPublishingURL("mailto:admin@bluetext.in")
                    }
                }
                Text("Support: admin@bluetext.in")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("Open Screen Recording Settings") {
                    if !PermissionManager.openScreenRecordingSettings() {
                        privacyError = "Could not open System Settings. Open Privacy & Security › Screen & System Audio Recording manually."
                    }
                }
                if let privacyError { Text(privacyError).foregroundStyle(.red) }
                Spacer()
            }
            .padding()
            .tabItem { Label("Privacy", systemImage: "hand.raised") }

            VStack(alignment: .leading, spacing: 14) {
                Label("Support BlueTEXT", systemImage: "heart")
                    .font(.title3.bold())
                Text("SimpleScreenShot is free and works fully offline. Donations help support development and new releases.")
                    .foregroundStyle(.secondary)
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 10) {
                    GridRow {
                        Button("Ko-fi") {
                            openPublishingURL("https://ko-fi.com/bluetextin")
                        }
                        Text("Verified")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    GridRow {
                        Button("Razorpay (UPI, cards)") {
                            openPublishingURL("https://razorpay.me/@bluetext")
                        }
                        Text("Opens in your browser")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    GridRow {
                        Button("BlueTEXT Support") {
                            openPublishingURL("https://bluetextin.stck.me")
                        }
                        Text("Verified")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    GridRow {
                        Button("GitHub") {
                            openPublishingURL("https://github.com/bluetext-in")
                        }
                        Text("Code and releases")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    GridRow {
                        Button("Email") {
                            openPublishingURL("mailto:codeon@bluetext.in")
                        }
                        Text("codeon@bluetext.in")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    GridRow {
                        Button("UPI") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString("Bluetext.in@UPI", forType: .string)
                            privacyError = "UPI ID copied: Bluetext.in@UPI"
                        }
                        Text("Bluetext.in@UPI")
                            .font(.caption).foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
                Text("Patreon, and any Buy Me a Coffee link that returns an automated block or error, are not advertised in the app until they are confirmed working.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let privacyError { Text(privacyError).foregroundStyle(.secondary) }
                Spacer()
            }
            .padding()
            .tabItem { Label("Support", systemImage: "heart") }
        }
        .frame(width: 620, height: 440)
        .confirmationDialog("Delete all app-managed history images?", isPresented: $confirmClear) {
            Button("Delete History", role: .destructive) { state.history.clear() }
        } message: {
            Text("Files you saved elsewhere will not be deleted.")
        }
    }

    private func openPublishingURL(_ string: String) {
        guard let url = URL(string: string) else {
            privacyError = "This publishing link could not be opened."
            return
        }
        if !NSWorkspace.shared.open(url) {
            privacyError = "Could not open that publishing link."
        }
    }
}
