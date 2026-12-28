import AppKit
import SwiftUI

// ElBee brand colours, value for value from the ElBee design system (shared with ElBee Player).
// One warm brand colour, golden amber; everything else is the system's. No violet anywhere.

extension Color {
    // `brand(dark:light:)`, `hex(_:)` and `brandAccentText` are in Shared/BrandColors.swift (the widget uses them too).

    // MARK: Accent

    /// `accent`: the AccentColor asset (#FFB020 Dark, #E8960C Light, with high-contrast variants), as in ElBee Player.
    /// Fills only: bars, areas, selected rows and controls. Text on an amber fill is dark (`brandOnAccent`), never
    /// white (1.8:1 on #FFB020, 2.4:1 on #E8960C). Amber text and thin marks use `brandAccentText` and `brandAccentLine`.
    /// Active states, tints, chart marks, progress and focus. A user's chosen system accent replaces it.
    static let brandAccent = Color.accentColor

    /// `accent-line`: chart lines and points, release markers and progress bars. Deep amber #A86400 in Light Mode
    /// (4.7:1 on white; the #E8960C fill is 2.4:1), amber #FFB020 in Dark Mode.
    /// Fixed values only, never `Color.accentColor`: this is used in `.tint(_:)`, which makes the accent resolve to
    /// the tint, so a tint that resolves the accent loops until the stack runs out (a crash drawing progress bars).
    static let brandAccentLine = brand(dark: .hex(0xFFB020), light: .hex(0xA86400))

    /// `on-accent`: text and glyphs on an amber fill, such as a selected sidebar row. 10:1 on #FFB020.
    static let brandOnAccent = Color.hex(0x1A1200)

    /// True when the accent in use (ElBee's amber, or a light accent the person chose in System Settings) is light
    /// enough that dark text reads better on it than white. Blue, purple and other dark accents keep white text.
    static var accentWantsDarkText: Bool {
        var accent = NSColor.controlAccentColor
        NSApp?.effectiveAppearance.performAsCurrentDrawingAppearance {
            accent = NSColor.controlAccentColor.usingColorSpace(.sRGB) ?? accent
        }
        return wantsDarkText(on: accent)
    }

    /// True when `fill` is clearly light (amber 0.52, yellow, orange, green): dark ink (#1A1200) there is 7:1 or more,
    /// against white's 2:1 or less. Mid colours such as system blue (0.21) and pink keep the system's white text,
    /// where the two are close and white is what macOS uses.
    static func wantsDarkText(on fill: NSColor) -> Bool { fill.relativeLuminance > 0.3 }

    // MARK: Brand artwork (the gradient, logos, the share card); never a state or a control

    static let brandHoney = Color.hex(0xFFD27A)
    static let brandAmber = Color.hex(0xFFB020)
    static let brandEmber = Color.hex(0xFF8A1F)

    // MARK: Neutrals

    /// `track`: the unfilled part of a progress line.
    static let brandTrack = brand(dark: .hex(0xFFFFFF, opacity: 0.14), light: .hex(0x000000, opacity: 0.13))

    // MARK: App icon palette (icon artwork and the share card only)

    static let iconCream = Color.hex(0xFFFAF0)
    static let iconCreamDeep = Color.hex(0xF1E3C8)
    static let iconInk = Color.hex(0x363C56)
    static let iconInkDeep = Color.hex(0x1D2133)
    static let iconAntenna = Color.hex(0x262A3E)
}

extension NSColor {
    /// WCAG relative luminance (0 black to 1 white), in sRGB.
    var relativeLuminance: CGFloat {
        guard let c = usingColorSpace(.sRGB) else { return 0 }
        func linear(_ v: CGFloat) -> CGFloat { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(c.redComponent) + 0.7152 * linear(c.greenComponent) + 0.0722 * linear(c.blueComponent)
    }
}

extension ShapeStyle where Self == LinearGradient {
    /// Honey → amber → ember, left to right. For brand artwork and badges only; progress uses the accent.
    static var brandGradient: LinearGradient {
        LinearGradient(colors: [.brandHoney, .brandAmber, .brandEmber], startPoint: .leading, endPoint: .trailing)
    }

    /// The same three steps, deepened for text on a light background (honey #FFD27A is 1.4:1 on white).
    /// Each stop is at least 4.5:1 on white and on the share card's cream.
    static var brandGradientOnLight: LinearGradient {
        LinearGradient(colors: [.hex(0xA86400), .hex(0x9A5B00), .hex(0x9C4F00)], startPoint: .leading, endPoint: .trailing)
    }
}

/// Dark text on a selected sidebar row when the accent behind it is light (see `Color.accentWantsDarkText`).
/// macOS makes text on a selected row white; on ElBee's amber that's 1.8:1.
struct OnAccentWhenSelected: ViewModifier {
    @Environment(\.backgroundProminence) private var prominence

    func body(content: Content) -> some View {
        if prominence == .increased, Color.accentWantsDarkText {
            content.foregroundStyle(Color.brandOnAccent)
        } else {
            content
        }
    }
}

extension View {
    /// See `OnAccentWhenSelected`.
    func onAccentWhenSelected() -> some View { modifier(OnAccentWhenSelected()) }
}

/// Colours for charts with several series (file types, platforms, traffic). Built from the icon's
/// cream, ink and amber, ordered so neighbours differ in lightness, not hue alone. No violet.
enum BrandPalette {
    static let series: [Color] = [
        .brandAccent,                                              // amber
        .brand(dark: .hex(0xA9B0CC), light: .hex(0x363C56)),       // ink
        .brandHoney,                                               // honey
        .brand(dark: .hex(0xC98A2E), light: .hex(0x9A5B00)),       // bronze
        .brandEmber,                                               // ember
        .brand(dark: .hex(0x6E7487), light: .hex(0x7C8296)),       // slate
    ]
    /// For an "Other" bucket, always last.
    static let other = Color.brand(dark: .hex(0x4A4D57), light: .hex(0xC9CBD3))

    /// A colour per name, in order; any name called "other" (any case) gets `other`.
    static func colors(for names: [String]) -> [Color] {
        var index = 0
        return names.map { name in
            if name.caseInsensitiveCompare("other") == .orderedSame { return other }
            defer { index += 1 }
            return series[index % series.count]
        }
    }
}

/// "ElBee Stats" in rounded type, "Stats" in the brand gradient, as ElBee Player sets its wordmark.
/// On a light background "Stats" uses the deepened gradient, so it doesn't wash out on Light Mode's menu bar glass.
struct BrandWordmark: View {
    var size: CGFloat = 17
    /// Fixed ink for the first word on artwork with its own light background (the share card).
    var firstWordColor: Color? = nil
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 0) {
            Text("ElBee ").foregroundStyle(firstWordColor.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.primary))
            Text("Stats").foregroundStyle(colorScheme == .dark ? .brandGradient : .brandGradientOnLight)
        }
        .font(.system(size: size, weight: .semibold, design: .rounded))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("ElBee Stats")
    }
}

/// The app's mark (the Honeycomb Chart without its tile) beside the wordmark.
struct BrandLockup: View {
    var size: CGFloat = 17
    var firstWordColor: Color? = nil

    var body: some View {
        HStack(spacing: size * 0.35) {
            Image("BrandBadge")
                .resizable()
                .interpolation(.high)
                .frame(width: size * 1.5, height: size * 1.5)
                .accessibilityHidden(true)
            BrandWordmark(size: size, firstWordColor: firstWordColor)
        }
    }
}
