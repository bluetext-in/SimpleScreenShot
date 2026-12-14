import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.applicationIconImage = AppIconImage.current
        NSApplication.shared.dockTile.contentView = NSImageView(image: AppIconImage.current)
        NSApplication.shared.dockTile.display()
        #if !APPSTORE
        AppState.shared.updates.startAutomaticChecks()
        #endif
    }
}
