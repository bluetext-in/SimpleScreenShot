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
}
