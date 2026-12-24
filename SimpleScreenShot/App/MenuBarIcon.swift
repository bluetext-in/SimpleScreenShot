import AppKit

/// The menu bar icon: the app icon in miniature (its blue rounded square and white viewfinder), in colour
/// like other apps' menu bar logos. It is drawn for the menu bar's size, because the menu bar shows an
/// image at its own size and a scaled-down app icon there came out oversized.
enum MenuBarIcon {
    static let image: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            // A 16 pt square with 1 pt of room around it, like other menu bar icons.
            let body = rect.insetBy(dx: 1, dy: 1)
            let square = NSBezierPath(roundedRect: body, xRadius: body.width * 0.26, yRadius: body.width * 0.26)
            // The app icon's gradient: lighter blue at the top, deeper blue at the bottom.
            NSGradient(starting: NSColor(srgbRed: 0.30, green: 0.66, blue: 1.0, alpha: 1),
                       ending: NSColor(srgbRed: 0.04, green: 0.36, blue: 0.92, alpha: 1))?
                .draw(in: square, angle: -90)

            // Viewfinder corners and centre dot, heavier than in the large icon so they read at this size.
            NSColor.white.setStroke()
            NSColor.white.setFill()
            let corners = NSBezierPath()
            corners.lineWidth = 1.5
            corners.lineCapStyle = .round
            corners.lineJoinStyle = .round
            let center = CGPoint(x: body.midX, y: body.midY)
            let half = body.width * 0.27, arm = body.width * 0.17
            for (sx, sy) in [(-1.0, 1.0), (1.0, 1.0), (-1.0, -1.0), (1.0, -1.0)] as [(CGFloat, CGFloat)] {
                let corner = CGPoint(x: center.x + sx * half, y: center.y + sy * half)
                corners.move(to: CGPoint(x: corner.x - sx * arm, y: corner.y))
                corners.line(to: corner)
                corners.line(to: CGPoint(x: corner.x, y: corner.y - sy * arm))
            }
            corners.stroke()
            let dot: CGFloat = 1.4
            NSBezierPath(ovalIn: CGRect(x: center.x - dot, y: center.y - dot, width: dot * 2, height: dot * 2)).fill()
            return true
        }
        // Not a template image, so the menu bar keeps its colours.
        image.isTemplate = false
        image.accessibilityDescription = "SimpleScreenShot"
        return image
    }()
}
