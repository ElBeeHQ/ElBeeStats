import SwiftUI

// Named colours for what a figure means, and the spacing steps. Brand colours are in Brand.swift.

/// Colours that carry a meaning, as light and dark values. System green and orange are about 2.2:1 on white, too faint
/// for text; each of these is at least 4.5:1 on the app's backgrounds (`TokenTests`). A colour is never the only sign:
/// a rise also has a "+", a warning also has a symbol.
nonisolated enum StatusColor {
    struct Pair: Sendable {
        let light: UInt32
        let dark: UInt32
    }

    static let rise = Pair(light: 0x1B7A34, dark: 0x30D158)
    static let warning = Pair(light: 0x9A4B00, dark: 0xFFB340)
    static let failure = Pair(light: 0xB3261E, dark: 0xFF7A70)

    /// The backgrounds text sits on: cards and pages, and the window's grey.
    static let lightBackgrounds: [UInt32] = [0xFFFFFF, 0xF6F6F6, 0xECECEC]
    static let darkBackgrounds: [UInt32] = [0x1E1E1E, 0x282828, 0x323232]

    /// WCAG contrast between two sRGB colours, 1 to 21.
    static func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        let (x, y) = (luminance(a), luminance(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    private static func luminance(_ value: UInt32) -> Double {
        func linear(_ shift: UInt32) -> Double {
            let v = Double((value >> shift) & 0xFF) / 255
            return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(16) + 0.7152 * linear(8) + 0.0722 * linear(0)
    }
}

extension Color {
    /// More than before. Always with a "+" or a symbol.
    static let statusRise = status(StatusColor.rise)
    /// Something to look at.
    static let statusWarning = status(StatusColor.warning)
    /// Something failed.
    static let statusFailure = status(StatusColor.failure)

    private static func status(_ pair: StatusColor.Pair) -> Color {
        brand(dark: .hex(pair.dark), light: .hex(pair.light))
    }
}

/// The steps space comes in.
nonisolated enum Space {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 20
    static let xl: CGFloat = 32
}
