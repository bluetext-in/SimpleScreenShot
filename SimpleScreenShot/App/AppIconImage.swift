import AppKit

enum AppIconImage {
    static let current: NSImage = {
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let image = NSImage(contentsOf: url),
           image.isValid {
            image.isTemplate = false
            return image
        }
        if let image = NSImage(named: "AppIcon"), image.isValid {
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
