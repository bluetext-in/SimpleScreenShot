import CoreGraphics

enum CaptureGeometry {
    static func pixelRect(selection: CGRect, screenSize: CGSize, imageSize: CGSize) -> CGRect? {
        guard screenSize.width > 0, screenSize.height > 0,
              imageSize.width > 0, imageSize.height > 0,
              selection.minX.isFinite, selection.minY.isFinite,
              selection.width.isFinite, selection.height.isFinite,
              selection.width > 0, selection.height > 0 else { return nil }
        let rect = CGRect(x: selection.minX * imageSize.width / screenSize.width,
                          y: selection.minY * imageSize.height / screenSize.height,
                          width: selection.width * imageSize.width / screenSize.width,
                          height: selection.height * imageSize.height / screenSize.height)
            .integral.intersection(CGRect(origin: .zero, size: imageSize))
        return rect.isNull || rect.isEmpty ? nil : rect
    }

    /// Where each display goes when several displays are stitched into one image.
    struct StitchLayout: Equatable {
        /// Size of the combined image in pixels.
        let canvasSize: CGSize
        /// One rect per input frame, in pixels, with a bottom-left origin (CGContext coordinates).
        let rects: [CGRect]
    }

    /// Largest width or height of a stitched image. Very large desktops are scaled down to fit.
    static let maxStitchedDimension: CGFloat = 16_384

    /// Lays out display frames (global AppKit points, bottom-left origin) in one canvas that keeps
    /// their real arrangement, like System Settings › Displays. `scale` is pixels per point; use the
    /// largest backing scale so Retina displays stay sharp. Gaps between displays stay transparent.
    static func stitchedLayout(frames: [CGRect], scale: CGFloat) -> StitchLayout? {
        guard let first = frames.first, scale.isFinite, scale > 0,
              frames.allSatisfy({ $0.width > 0 && $0.height > 0 && $0.minX.isFinite && $0.minY.isFinite
                  && $0.width.isFinite && $0.height.isFinite }) else { return nil }
        let union = frames.dropFirst().reduce(first) { $0.union($1) }
        let fit = min(scale, maxStitchedDimension / max(union.width, union.height))
        // Snap edges (not sizes) to whole pixels so neighbouring displays meet without seams.
        func px(_ value: CGFloat) -> CGFloat { (value * fit).rounded() }
        let rects = frames.map { frame in
            let minX = px(frame.minX - union.minX), maxX = px(frame.maxX - union.minX)
            let minY = px(frame.minY - union.minY), maxY = px(frame.maxY - union.minY)
            return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        }
        let size = CGSize(width: px(union.width), height: px(union.height))
        guard size.width >= 1, size.height >= 1 else { return nil }
        return StitchLayout(canvasSize: size, rects: rects)
    }

    /// Draws display images into one image using a layout from `stitchedLayout`.
    static func stitch(_ images: [CGImage], layout: StitchLayout) -> CGImage? {
        guard images.count == layout.rects.count, !images.isEmpty,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: Int(layout.canvasSize.width),
                                      height: Int(layout.canvasSize.height),
                                      bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        for (image, rect) in zip(images, layout.rects) {
            context.draw(image, in: rect)
        }
        return context.makeImage()
    }
}
