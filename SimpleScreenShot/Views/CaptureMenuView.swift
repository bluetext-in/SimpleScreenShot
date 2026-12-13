import SwiftUI

struct CaptureMenuView: View {
    @Environment(AppState.self) private var state
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Open SimpleScreenShot") { openWindow(id: "main") }
        Divider()
        Button("Capture Region") {
            openWindow(id: "main")
            state.captureRegion()
        }
        .disabled(!state.hasScreenPermission || state.isCapturing)
        Button("Capture Full Screen") {
            openWindow(id: "main")
            state.captureFullScreen()
        }
        .disabled(!state.hasScreenPermission || state.isCapturing)
        Button("Full Screen to Clipboard") {
            openWindow(id: "main")
            state.captureFullScreenToClipboard()
        }
        .disabled(!state.hasScreenPermission || state.isCapturing)
        Menu("Capture Window") {
            if state.windows.isEmpty {
                Text("No windows available")
            }
            ForEach(state.windows) { window in
                Button(window.title) {
                    state.selectedWindowID = window.id
                    openWindow(id: "main")
                    state.captureSelectedWindow()
                }
            }
            Divider()
            Button("Refresh Windows") { Task { await state.refreshTargets() } }
        }
        .disabled(!state.hasScreenPermission || state.isCapturing)
        if !state.hasScreenPermission {
            Button("Screen Recording Permission…") { openWindow(id: "main") }
        }
        Divider()
        Button("Open Screenshot History") {
            openWindow(id: "history")
        }
        Button("Open Clipboard History") {
            openWindow(id: "clipboardHistory")
        }
        SettingsLink()
        Button("Quit SimpleScreenShot") { NSApplication.shared.terminate(nil) }
    }
}
