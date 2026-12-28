import AppKit
import SwiftUI

// The ElBee brand colours the app and the widget share. The rest are in the app's Theme/Brand.swift.

extension Color {
    /// A colour that follows the appearance: `dark` in Dark Mode, `light` otherwise.
    static func brand(dark: Color, light: Color) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(dark) : NSColor(light)
        })
    }

    static func hex(_ value: UInt32, opacity: Double = 1) -> Color {
        Color(.sRGB,
              red: Double((value >> 16) & 0xFF) / 255,
              green: Double((value >> 8) & 0xFF) / 255,
              blue: Double(value & 0xFF) / 255,
              opacity: opacity)
    }

    /// `accent-text`: the accent where it is text or a small glyph (amber text on white is 1.8:1).
    /// Deep amber #A86400 in Light Mode (4.7:1 on white), #FFC85C in Dark (11:1 on its background).
    static let brandAccentText = brand(dark: .hex(0xFFC85C), light: .hex(0xA86400))
}
