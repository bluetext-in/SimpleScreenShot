import AppKit

/// Picks a color from anywhere on screen with the system magnifier (NSColorSampler).
@MainActor
enum ScreenColorPicker {
    nonisolated(unsafe) private static var sampler: NSColorSampler?

    /// Shows the system color sampler. Calls `completion` with nil if the user cancels.
    static func pick(_ completion: @escaping (NSColor?) -> Void) {
        let sampler = NSColorSampler()
        self.sampler = sampler
        sampler.show { color in
            // NSColorSampler calls back on the main thread.
            MainActor.assumeIsolated {
                ScreenColorPicker.sampler = nil
                completion(color)
            }
        }
    }

    /// "#RRGGBB" in sRGB, or nil if the color cannot be converted.
    nonisolated static func hexString(for color: NSColor) -> String? {
        guard let rgb = color.usingColorSpace(.sRGB) else { return nil }
        func byte(_ value: CGFloat) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(rgb.redComponent), byte(rgb.greenComponent), byte(rgb.blueComponent))
    }
}
