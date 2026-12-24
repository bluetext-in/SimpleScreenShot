// Generates the app icon PNGs:  swift Tools/MakeIcon.swift <output-directory>
import AppKit

func render(size: Int) -> Data {
    let s = CGFloat(size)
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    // macOS icon grid: artwork fills ~80% of the canvas with a continuous-corner squircle.
    let inset = s * 0.1
    let body = CGRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let squircle = CGPath(roundedRect: body, cornerWidth: body.width * 0.225, cornerHeight: body.width * 0.225, transform: nil)

    // Soft drop shadow.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.012), blur: s * 0.03,
                  color: CGColor(gray: 0, alpha: 0.28))
    ctx.addPath(squircle); ctx.setFillColor(CGColor(gray: 0, alpha: 1)); ctx.fillPath()
    ctx.restoreGState()

    // Gradient body.
    ctx.saveGState()
    ctx.addPath(squircle); ctx.clip()
    let colors = [CGColor(srgbRed: 0.30, green: 0.66, blue: 1.0, alpha: 1),
                  CGColor(srgbRed: 0.04, green: 0.36, blue: 0.92, alpha: 1)] as CFArray
    let gradient = CGGradient(colorsSpace: space, colors: colors, locations: [0, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: s / 2, y: body.maxY), end: CGPoint(x: s / 2, y: body.minY), options: [])
    // Gentle top highlight.
    let glow = [CGColor(gray: 1, alpha: 0.22), CGColor(gray: 1, alpha: 0)] as CFArray
    let glowGradient = CGGradient(colorsSpace: space, colors: glow, locations: [0, 1])!
    ctx.drawLinearGradient(glowGradient, start: CGPoint(x: s / 2, y: body.maxY),
                           end: CGPoint(x: s / 2, y: body.midY), options: [])
    ctx.restoreGState()

    // Viewfinder corners + center dot.
    ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.96))
    ctx.setFillColor(CGColor(gray: 1, alpha: 0.96))
    ctx.setLineWidth(s * 0.036)
    ctx.setLineCap(.round); ctx.setLineJoin(.round)
    let half = body.width * 0.25, arm = body.width * 0.12
    let c = CGPoint(x: s / 2, y: s / 2)
    for (sx, sy) in [(-1.0, 1.0), (1.0, 1.0), (-1.0, -1.0), (1.0, -1.0)] as [(CGFloat, CGFloat)] {
        let corner = CGPoint(x: c.x + sx * half, y: c.y + sy * half)
        ctx.move(to: CGPoint(x: corner.x - sx * arm, y: corner.y))
        ctx.addLine(to: corner)
        ctx.addLine(to: CGPoint(x: corner.x, y: corner.y - sy * arm))
        ctx.strokePath()
    }
    let dot = body.width * 0.04
    ctx.fillEllipse(in: CGRect(x: c.x - dot, y: c.y - dot, width: dot * 2, height: dot * 2))

    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    return rep.representation(using: .png, properties: [:])!
}

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
for size in [16, 32, 64, 128, 256, 512, 1024] {
    try render(size: size).write(to: out.appendingPathComponent("icon_\(size).png"))
}
print("Wrote icons to \(out.path)")
