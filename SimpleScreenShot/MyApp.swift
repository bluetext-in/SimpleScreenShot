import SwiftUI

@main
struct MyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var appState = AppState.shared
    @AppStorage("showMenuBarIcon") private var showMenuBarIcon = true

    var body: some Scene {
        Window("SimpleScreenShot", id: "main") {
            MainView()
                .environment(appState)
        }
        .defaultSize(width: 920, height: 620)
        .windowResizability(.contentMinSize)

        // Every window registers the window openers: macOS may restore one of these at launch without
        // the main window, and History's Edit, shortcuts and Shortcuts actions need to open it.
        Window("Screenshot History", id: "history") {
            HistoryView(history: appState.history)
                .environment(appState)
                .modifier(WindowOpenerRegistration(appState: appState))
        }
        .defaultSize(width: 980, height: 640)
        .windowResizability(.contentMinSize)

        Window("Clipboard History", id: "clipboardHistory") {
            ClipboardHistoryView(history: appState.clipboardHistory)
                .environment(appState)
                .modifier(WindowOpenerRegistration(appState: appState))
        }
        .defaultSize(width: 900, height: 600)
        .windowResizability(.contentMinSize)

        // The app icon in miniature and in colour, drawn at menu bar size (see MenuBarIcon).
        MenuBarExtra(isInserted: $showMenuBarIcon) {
            CaptureMenuView()
                .environment(appState)
        } label: {
            Image(nsImage: MenuBarIcon.image)
                .accessibilityLabel("SimpleScreenShot")
        }

        Settings {
            SettingsView()
                .environment(appState)
                .modifier(WindowOpenerRegistration(appState: appState))
        }
        .windowResizability(.contentMinSize)
    }
}
