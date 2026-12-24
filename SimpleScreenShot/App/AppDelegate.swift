import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Posted by a copy that starts while others run, with its process ID as the object; the others quit.
    /// Sandboxed builds can't quit other apps directly, so newer copies are asked to quit themselves.
    private static let quitRequest = Notification.Name("in.bluetext.app.simplescreenshot.quitOtherCopies")

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Set the Dock icon explicitly. macOS caches app icons by location and can keep showing a blank
        // generic icon for a copy it first saw without one (for example an Xcode build folder). The image
        // has the standard icon margins, so it sits in the Dock at the same size as other apps.
        NSApplication.shared.applicationIconImage = AppIconImage.current
        #if !APPSTORE
        AppState.shared.updates.startAutomaticChecks()
        #endif
        DistributedNotificationCenter.default().addObserver(forName: Self.quitRequest, object: nil,
                                                            queue: .main) { note in
            let sender = note.object as? String
            Task { @MainActor in
                guard let sender, sender != String(ProcessInfo.processInfo.processIdentifier) else { return }
                NSApplication.shared.terminate(nil)
            }
        }
        // After the main window is up, so the question appears in front of it.
        Task { @MainActor in await self.offerToQuitOtherCopies() }
    }

    /// A copy of this app that is still running (typically the previous version, left open after
    /// installing an update or while running a new build from Xcode) keeps its own menu bar icon and
    /// keyboard shortcuts, so the old icon and behaviour seem to remain. Offer to quit it.
    private func offerToQuitOtherCopies() async {
        guard let bundleID = Bundle.main.bundleIdentifier else { return }
        let ownProcess = ProcessInfo.processInfo.processIdentifier
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .filter { $0.processIdentifier != ownProcess && !$0.isTerminated }
        guard let first = others.first else { return }

        let alert = NSAlert()
        if others.count == 1 {
            alert.messageText = "Another copy of SimpleScreenShot is open"
            alert.informativeText = "\(Self.describe(first)) is still running. Its menu bar icon and keyboard shortcuts can get in the way of this copy."
            alert.addButton(withTitle: "Quit Other Copy")
        } else {
            alert.messageText = "Other copies of SimpleScreenShot are open"
            alert.informativeText = "\(others.count) other copies are still running. Their menu bar icons and keyboard shortcuts can get in the way of this copy."
            alert.addButton(withTitle: "Quit Other Copies")
        }
        alert.addButton(withTitle: "Keep Both")
        NSApplication.shared.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        // Copies from 1.2.0 on quit when asked. Unsandboxed builds can also quit older copies directly;
        // in sandboxed builds (Xcode runs, the App Store build) terminate() does nothing and returns false.
        DistributedNotificationCenter.default().postNotificationName(Self.quitRequest, object: String(ownProcess),
                                                                     userInfo: nil, deliverImmediately: true)
        for app in others { _ = app.terminate() }
        for _ in 0..<20 where others.contains(where: { !$0.isTerminated }) {
            try? await Task.sleep(for: .milliseconds(100))
        }

        let remaining = others.filter { !$0.isTerminated }
        guard let left = remaining.first else { return }
        let failure = NSAlert()
        if remaining.count == 1 {
            failure.messageText = "The other copy is still open"
            failure.informativeText = "\(Self.describe(left)) didn’t quit. Click Show Other Copy, then press ⌘Q to quit it."
        } else {
            failure.messageText = "\(remaining.count) other copies are still open"
            failure.informativeText = "They didn’t quit. Click Show Other Copy, press ⌘Q to quit it, and repeat for the rest."
        }
        failure.addButton(withTitle: "Show Other Copy")
        failure.addButton(withTitle: "Keep Both")
        guard failure.runModal() == .alertFirstButtonReturn else { return }
        NSApplication.shared.yieldActivation(to: left)
        left.activate(from: .current, options: [])
    }

    /// For example "Version 1.1.1 in “Applications”".
    private static func describe(_ app: NSRunningApplication) -> String {
        guard let url = app.bundleURL else { return "Another copy" }
        let version = Bundle(url: url)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let folder = FileManager.default.displayName(atPath: url.deletingLastPathComponent().path)
        if let version {
            return "Version \(version) in “\(folder)”"
        }
        return "The copy in “\(folder)”"
    }
}
