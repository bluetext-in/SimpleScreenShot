import AppKit

enum AppIconImage {
    /// The app icon with all its sizes. The asset catalog's icon set comes first: the bundled .icns holds
    /// a single size, which would look soft in a magnified Dock.
    static let current: NSImage = {
        if let image = NSImage(named: "AppIcon"), image.isValid {
            image.isTemplate = false
            return image
        }
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let image = NSImage(contentsOf: url),
           image.isValid {
            image.isTemplate = false
            return image
        }
        if let image = NSImage(named: NSImage.applicationIconName), image.isValid {
            image.isTemplate = false
            return image
        }
        let fallback = NSImage(systemSymbolName: "viewfinder", accessibilityDescription: "SimpleScreenShot")!
        fallback.isTemplate = false
        return fallback
    }()
}
