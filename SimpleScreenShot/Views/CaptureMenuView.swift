import SwiftUI

struct CaptureMenuView: View {
    @Environment(AppState.self) private var state
    @Environment(\.openWindow) private var openWindow

    private var canCapture: Bool { state.hasScreenPermission && !state.isCapturing }

    var body: some View {
        Button("Open SimpleScreenShot") { openWindow(id: "main") }
        Divider()
        Button("Capture Region") {
            openWindow(id: "main")
            state.captureRegion()
        }
        .disabled(!canCapture)
        Menu("Capture Window") {
            if state.windows.isEmpty {
                Text("No windows available")
            }
            ForEach(state.windows) { window in
                Button(window.title) {
                    openWindow(id: "main")
                    state.captureWindow(id: window.id)
                }
            }
            Divider()
            Button("Refresh Windows") { Task { await state.refreshTargets() } }
        }
        .disabled(!canCapture)
        Button("Capture Full Screen") {
            openWindow(id: "main")
            state.captureFullScreen()
        }
        .disabled(!canCapture)
        if state.screenCount > 1 {
            Button("Capture All Displays") {
                openWindow(id: "main")
                state.captureAllDisplays()
            }
            .disabled(!canCapture)
        }
        if state.displays.count > 1 {
            Menu("Capture Display") {
                ForEach(state.displays) { display in
                    Button(display.name) {
                        openWindow(id: "main")
                        state.captureDisplay(id: display.id)
                    }
                }
            }
            .disabled(!canCapture)
        }
        Button("Full Screen to Clipboard") {
            openWindow(id: "main")
            state.captureFullScreenToClipboard()
        }
        .disabled(!canCapture)
        if !state.hasScreenPermission {
            Button("Screen Recording Permission…") { openWindow(id: "main") }
        }
        Divider()
        Button("Screenshot History") {
            openWindow(id: "history")
        }
        Button("Clipboard History") {
            openWindow(id: "clipboardHistory")
        }
        Divider()
        SettingsLink()
        Button("Quit SimpleScreenShot") { NSApplication.shared.terminate(nil) }
    }
}
