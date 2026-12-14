// Builds Mac App Store style screenshots (2880x1800, 16:10) from plain window captures.
//
// Usage:
//   swiftc -O Tools/MakeStoreScreenshots.swift -o /tmp/make-store-shots
//   /tmp/make-store-shots <outputDir> "<input.png>;<crop>;<headline>;<subhead>;<outputName>" ...
//
// <crop> is "x,y,w,h" in pixels of the input (top-left origin), or "-" for no crop.
// The window is drawn with rounded corners and a soft shadow on a gradient background.
// Use clean captures: nothing private should be visible in or behind the window.
import AppKit

let canvas = CGSize(width: 2880, height: 1800)
let args = Array(CommandLine.arguments.dropFirst())
guard args.count >= 2 else {
    FileHandle.standardError.write(Data("usage: make-store-shots <outDir> <spec>...\n".utf8))
    exit(2)
}
let outDir = URL(fileURLWithPath: args[0], isDirectory: true)
try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

func text(_ string: String, size: CGFloat, weight: NSFont.Weight, alpha: CGFloat) -> NSAttributedString {
    let style = NSMutableParagraphStyle()
    style.alignment = .center
    return NSAttributedString(string: string, attributes: [
        .font: NSFont.systemFont(ofSize: size, weight: weight),
        .foregroundColor: NSColor.white.withAlphaComponent(alpha),
        .paragraphStyle: style,
    ])
}

for spec in args.dropFirst() {
    let parts = spec.components(separatedBy: ";")
    guard parts.count == 5 else { fatalError("Bad spec (need 5 ';'-separated fields): \(spec)") }
    let (path, crop, headline, subhead, name) = (parts[0], parts[1], parts[2], parts[3], parts[4])

    guard let nsImage = NSImage(contentsOfFile: path),
          var source = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
        fatalError("Cannot read image: \(path)")
    }
    if crop != "-" {
        let v = crop.split(separator: ",").compactMap { Double($0) }
        guard v.count == 4, let cropped = source.cropping(to: CGRect(x: v[0], y: v[1], width: v[2], height: v[3])) else {
            fatalError("Bad crop '\(crop)' for \(path)")
        }
        source = cropped
    }

    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(canvas.width), pixelsHigh: Int(canvas.height),
                                     bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                     colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
          let gc = NSGraphicsContext(bitmapImageRep: rep) else { fatalError("No bitmap context") }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = gc
    let ctx = gc.cgContext

    // Background gradient.
    let colors = [NSColor(srgbRed: 0.10, green: 0.36, blue: 0.95, alpha: 1).cgColor,
                  NSColor(srgbRed: 0.33, green: 0.20, blue: 0.80, alpha: 1).cgColor] as CFArray
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: [0, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: canvas.height),
                           end: CGPoint(x: canvas.width, y: 0), options: [])

    // Text (origin is bottom-left).
    text(headline, size: 110, weight: .bold, alpha: 1)
        .draw(in: CGRect(x: 100, y: canvas.height - 250, width: canvas.width - 200, height: 140))
    text(subhead, size: 52, weight: .regular, alpha: 0.85)
        .draw(in: CGRect(x: 100, y: canvas.height - 335, width: canvas.width - 200, height: 80))

    // Window, scaled to fit the area below the text.
    let box = CGRect(x: 160, y: 110, width: canvas.width - 320, height: canvas.height - 110 - 380)
    let size = CGSize(width: source.width, height: source.height)
    let scale = min(box.width / size.width, box.height / size.height)
    let drawSize = CGSize(width: size.width * scale, height: size.height * scale)
    let rect = CGRect(x: (canvas.width - drawSize.width) / 2, y: box.minY, width: drawSize.width, height: drawSize.height)
    let radius = 34 * max(1, scale)
    let shape = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -26), blur: 90,
                  color: NSColor.black.withAlphaComponent(0.4).cgColor)
    ctx.addPath(shape)
    ctx.setFillColor(NSColor.white.cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(shape)
    ctx.clip()
    ctx.interpolationQuality = .high
    ctx.draw(source, in: rect)
    ctx.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    guard let png = rep.representation(using: .png, properties: [:]) else { fatalError("PNG encode failed") }
    try png.write(to: outDir.appendingPathComponent(name))
    print("wrote \(name) (\(Int(rect.width))x\(Int(rect.height)) window)")
}
