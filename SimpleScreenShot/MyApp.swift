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
        .windowResizability(.contentMinSize)

        Window("Screenshot History", id: "history") {
            HistoryView(history: appState.history)
        }
        .windowResizability(.contentMinSize)

        Window("Clipboard History", id: "clipboardHistory") {
            ClipboardHistoryView(history: appState.clipboardHistory)
        }
        .windowResizability(.contentMinSize)

        MenuBarExtra(isInserted: $showMenuBarIcon) {
            CaptureMenuView()
                .environment(appState)
        } label: {
            Image(nsImage: AppIconImage.current)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 18, height: 18)
        }

        Settings {
            SettingsView()
                .environment(appState)
        }
        .windowResizability(.contentMinSize)
    }
}
