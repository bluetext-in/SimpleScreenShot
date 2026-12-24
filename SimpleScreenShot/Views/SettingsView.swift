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
    #if !APPSTORE
    @AppStorage(UpdateChecker.defaultsKey) private var checkForUpdates = true
    #endif
    @AppStorage("defaultCaptureMode") private var defaultCaptureMode = "region"
    @AppStorage("captureBehavior") private var captureBehavior = "edit"
    @AppStorage(RegionReturnBehavior.key) private var regionCaptureBehavior = "copy"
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
    /// Problems opening a website or email link (Privacy › Links and the Support tab).
    @State private var linkError: String?
    #if !APPSTORE
    @State private var upiCopied = false
    #endif

    var body: some View {
        TabView {
            tab("General", symbol: "gearshape") {
                Section {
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
                    note("Keeps SimpleScreenShot running so the menu bar and global shortcuts work after you sign in.")
                    Toggle("Show menu bar icon", isOn: $showMenuBarIcon)
                    Picker("Default capture mode", selection: $defaultCaptureMode) {
                        Text("Region").tag("region")
                        Text("Window").tag("window")
                        Text("Full Screen").tag("fullScreen")
                        Text("All Displays").tag("allDisplays")
                    }
                    note("Highlighted in the main window, where Return starts it. With a single display, All Displays works like Full Screen.")
                    if let loginError { errorText(loginError) }
                }
                #if !APPSTORE
                Section("Updates") {
                    Toggle("Check for updates automatically", isOn: $checkForUpdates)
                    LabeledContent("Latest version") {
                        HStack {
                            if let message = state.updates.statusMessage {
                                Text(message).foregroundStyle(.secondary)
                            }
                            if let update = state.updates.availableUpdate {
                                Button("View Release") { NSWorkspace.shared.open(update.url) }
                            }
                            Button("Check Now") {
                                Task { await state.updates.check(manual: true) }
                            }
                            .disabled(state.updates.isChecking)
                        }
                    }
                    note("Update checks only read the latest version number from GitHub. Nothing is downloaded or installed automatically.")
                }
                #endif
            }

            tab("Capture", symbol: "viewfinder") {
                Section {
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
                    Picker("Return in a region selection", selection: $regionCaptureBehavior) {
                        Text("Copy and Close").tag("copy")
                        Text("Open Editor").tag("edit")
                        Text("Show Save Dialog").tag("save")
                    }
                    note("Annotations you add in the selection are included. ⌘C copies without closing the selection.")
                    Picker("After other captures", selection: $captureBehavior) {
                        Text("Open Editor").tag("edit")
                        Text("Copy Immediately").tag("copy")
                        Text("Show Save Dialog").tag("save")
                    }
                    note("Window, Full Screen and All Displays. Full Screen to Clipboard always copies.")
                }
            }

            tab("Editor", symbol: "pencil.tip") {
                Section("Annotation defaults") {
                    ColorPicker("Color", selection: Binding(
                        get: { Color(red: red, green: green, blue: blue) },
                        set: { color in
                            guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return }
                            red = rgb.redComponent
                            green = rgb.greenComponent
                            blue = rgb.blueComponent
                        }
                    ), supportsOpacity: false)
                    sliderRow("Line thickness", value: $thickness, range: 1...20,
                              display: thickness.formatted(.number.precision(.fractionLength(0))))
                    sliderRow("Font size", value: $fontSize, range: 10...100,
                              display: fontSize.formatted(.number.precision(.fractionLength(0))))
                    note("These defaults apply to new screenshots.")
                }
            }

            tab("Saving", symbol: "square.and.arrow.down") {
                Section("Format") {
                    Picker("Default format", selection: $imageFormat) {
                        Text("PNG").tag("PNG")
                        Text("JPEG").tag("JPEG")
                        Text("PDF").tag("PDF")
                    }
                    sliderRow("JPEG quality", value: $jpegQuality, range: 0.1...1,
                              display: jpegQuality.formatted(.percent.precision(.fractionLength(0))))
                    Picker("Filename format", selection: $filenameFormat) {
                        Text("Date and time").tag("timestamp")
                        Text("Compact date and time").tag("compact")
                        Text("Date only").tag("dateOnly")
                    }
                }
                Section("Location") {
                    LabeledContent("Default folder") {
                        HStack {
                            Text(saveFolderName ?? "System default")
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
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
                    }
                    if let folderError { errorText(folderError) }
                }
            }

            tab("History", symbol: "clock") {
                Section("Screenshot history") {
                    Toggle("Keep local screenshot history", isOn: $historyEnabled)
                    Stepper("Maximum screenshots: \(historyLimit)", value: $historyLimit, in: 1...1000)
                        .disabled(!historyEnabled)
                    note("History stores original captures in the app's local Application Support folder. The limit is applied when a capture is added.")
                    Button("Clear History…") { confirmClear = true }
                        .disabled(state.history.entries.isEmpty)
                    if let error = state.history.errorMessage { errorText(error) }
                }
                Section("Clipboard history") {
                    Toggle("Record clipboard history", isOn: Binding(
                        get: { state.clipboardHistory.isEnabled },
                        set: { state.clipboardHistory.setEnabled($0) }
                    ))
                    if state.clipboardHistory.needsOnboarding {
                        note("Complete the welcome guide before clipboard recording starts.")
                    }
                    note("Clipboard recording is optional and may save sensitive content locally until you delete it. Some formats and items marked confidential or temporary are skipped.")
                    Button("Open Clipboard History") { openWindow(id: "clipboardHistory") }
                    if let error = state.clipboardHistory.errorMessage { errorText(error) }
                }
            }

            tab("Shortcuts", symbol: "keyboard") {
                Section {
                    ForEach(ShortcutAction.allCases) { action in
                        LabeledContent(action.title) {
                            HStack {
                                ShortcutRecorder(action: action, manager: state.shortcuts)
                                    .frame(width: 160, height: 26)
                                Button("Clear") { state.shortcuts.clear(action) }
                                    .disabled(state.shortcuts.bindings[action] == nil)
                            }
                        }
                    }
                    if let error = state.shortcuts.errorMessage { errorText(error) }
                } header: {
                    Text("Shortcuts are disabled until you assign them. macOS shortcut conflicts are rejected.")
                        .textCase(nil)
                } footer: {
                    Text("These shortcuts work while SimpleScreenShot is running. To launch a capture when it is closed, add a keyboard shortcut to a SimpleScreenShot action in Apple's Shortcuts app. Other apps may also respond to the same shortcut.")
                }
            }

            tab("Privacy", symbol: "hand.raised") {
                Section("Permission") {
                    note("Screen Recording access is needed to capture the screen. macOS controls this permission.")
                    Button("Open Screen Recording Settings") {
                        if !PermissionManager.openScreenRecordingSettings() {
                            privacyError = "Could not open System Settings. Open Privacy & Security › Screen & System Audio Recording manually."
                        }
                    }
                    if let privacyError { errorText(privacyError) }
                }
                Section("Your data") {
                    #if APPSTORE
                    note("Screenshots are processed locally. Screenshot and optional clipboard history are stored in Application Support. Clipboard history may contain sensitive content. The app has no network access: nothing is uploaded and no data is collected.")
                    #else
                    note("Screenshots are processed locally. Screenshot and optional clipboard history are stored in Application Support. Clipboard history may contain sensitive content. The app never uploads screenshots or clipboard content. Its only network requests are the optional update check: about once a day it asks GitHub (api.github.com, or the github.com releases page if that fails) for the latest version number, and while GitHub can't be reached it tries again every hour. GitHub sees your IP address like any web request. Turn it off in General.")
                    #endif
                }
                Section("Links") {
                    LabeledContent("Privacy policy") {
                        Button("Open") { openPublishingURL("https://bluetext.in/assets/nav/privacy") }
                    }
                    LabeledContent("Website") {
                        Button("Open") { openPublishingURL("https://bluetext.in/assets/nav/marketing") }
                    }
                    LabeledContent("Support") {
                        Button("admin@bluetext.in") { openPublishingURL("mailto:admin@bluetext.in") }
                    }
                    if let linkError { errorText(linkError) }
                }
            }

            tab("Support", symbol: "heart") {
                #if APPSTORE
                Section { TipJarView() }
                #else
                Section {
                    note("SimpleScreenShot is free and works fully offline. Donations help support development and new releases.")
                    LabeledContent("Ko-fi") {
                        Button("Open") { openPublishingURL("https://ko-fi.com/bluetextin") }
                    }
                    LabeledContent("Razorpay (UPI, cards)") {
                        Button("Open") { openPublishingURL("https://razorpay.me/@bluetext") }
                    }
                    LabeledContent("BlueTEXT Support") {
                        Button("Open") { openPublishingURL("https://bluetextin.stck.me") }
                    }
                    LabeledContent("UPI") {
                        HStack {
                            Text("Bluetext.in@UPI").foregroundStyle(.secondary).textSelection(.enabled)
                            Button("Copy") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString("Bluetext.in@UPI", forType: .string)
                                upiCopied = true
                            }
                        }
                    }
                    if upiCopied { note("UPI ID copied: Bluetext.in@UPI") }
                } header: {
                    Label("Support BlueTEXT", systemImage: "heart.fill")
                        .font(.headline)
                        .textCase(nil)
                }
                #endif
                Section("Project") {
                    LabeledContent("GitHub") {
                        Button("Open") { openPublishingURL("https://github.com/bluetext-in") }
                    }
                    LabeledContent("Email") {
                        Button("codeon@bluetext.in") { openPublishingURL("mailto:codeon@bluetext.in") }
                    }
                    if let linkError { errorText(linkError) }
                }
            }
        }
        .frame(minWidth: 580, idealWidth: 640, maxWidth: 900,
               minHeight: 440, idealHeight: 540, maxHeight: 900)
        .confirmationDialog("Delete all app-managed history images?", isPresented: $confirmClear) {
            Button("Delete History", role: .destructive) { state.history.clear() }
        } message: {
            Text("Files you saved elsewhere will not be deleted.")
        }
    }

    private func tab<Content: View>(_ title: String, symbol: String,
                                    @ViewBuilder content: () -> Content) -> some View {
        Form { content() }
            .formStyle(.grouped)
            .tabItem { Label(title, systemImage: symbol) }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func errorText(_ text: String) -> some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.red)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func sliderRow(_ title: String, value: Binding<Double>,
                           range: ClosedRange<Double>, display: String) -> some View {
        LabeledContent(title) {
            HStack {
                Slider(value: value, in: range).frame(minWidth: 160)
                Text(display)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 44, alignment: .trailing)
            }
        }
    }

    private func openPublishingURL(_ string: String) {
        guard let url = URL(string: string) else {
            linkError = "This link could not be opened."
            return
        }
        linkError = NSWorkspace.shared.open(url) ? nil : "Could not open that link. Check that a browser or mail app is set up."
    }
}
