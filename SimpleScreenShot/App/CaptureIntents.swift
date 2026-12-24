import AppIntents

struct CaptureRegionIntent: AppIntent {
    static let title: LocalizedStringResource = "Capture Region"
    static let description = IntentDescription("Open SimpleScreenShot and select a region to capture.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        AppState.shared.requestIntentAction(.region)
        return .result()
    }
}

struct CaptureScreenToClipboardIntent: AppIntent {
    static let title: LocalizedStringResource = "Capture Screen to Clipboard"
    static let description = IntentDescription("Open SimpleScreenShot and copy the current display.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        AppState.shared.requestIntentAction(.fullScreenToClipboard)
        return .result()
    }
}

struct CaptureAllDisplaysIntent: AppIntent {
    static let title: LocalizedStringResource = "Capture All Displays"
    static let description = IntentDescription("Open SimpleScreenShot and capture every connected display in one image.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        AppState.shared.requestIntentAction(.allDisplays)
        return .result()
    }
}

struct SimpleScreenShotShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: CaptureRegionIntent(),
            phrases: ["Capture a region with \(.applicationName)"],
            shortTitle: "Capture Region",
            systemImageName: "viewfinder"
        )
        AppShortcut(
            intent: CaptureAllDisplaysIntent(),
            phrases: ["Capture all displays with \(.applicationName)"],
            shortTitle: "Capture All Displays",
            systemImageName: "display.2"
        )
        AppShortcut(
            intent: CaptureScreenToClipboardIntent(),
            phrases: ["Copy the screen with \(.applicationName)"],
            shortTitle: "Screen to Clipboard",
            systemImageName: "doc.on.clipboard"
        )
    }
}
