import AppKit
import SwiftUI

// ElBeeHQ's company logo (E1): a hive of three rounded honeycomb cells, and the "ElBeeHQ" wordmark. It stands for
// the company only, in the "Made by ElBeeHQ" credit; ElBee Stats' own icon stays the Honeycomb Chart. Rules: the hive
// is the only amber shape (no pill behind "HQ", no glow or shadow), one cell's height of clear space on every side,
// the lockup at least 110 pt wide, the hive at least 16 pt, and the small version (plain amber, third cell filled)
// below 40 pt.

/// The hive, drawn from the E1 source polygons (100 × 100 viewBox).
struct ElBeeHQHive: View {
    var size: CGFloat = 64
    @Environment(\.colorScheme) private var colorScheme

    static let topLeft: [CGPoint] = [(33, 19), (47.7, 27.5), (47.7, 44.5), (33, 53), (18.3, 44.5), (18.3, 27.5)].map(CGPoint.init)
    static let topRight: [CGPoint] = [(66, 19), (80.7, 27.5), (80.7, 44.5), (66, 53), (51.3, 44.5), (51.3, 27.5)].map(CGPoint.init)
    static let lower: [CGPoint] = [(49.5, 47.6), (64.2, 56.1), (64.2, 73.1), (49.5, 81.6), (34.8, 73.1), (34.8, 56.1)].map(CGPoint.init)

    static let honey = Color.hex(0xFFD27A), amber = Color.hex(0xFFB020), ember = Color.hex(0xFF8A1F)
    /// One cell's height, for clear space around the logo.
    static func cellHeight(forHiveSize size: CGFloat) -> CGFloat { size * 0.34 }

    /// The small version, for sizes below 40 pt.
    var isSmall: Bool { size < 40 }

    var body: some View {
        Canvas { context, canvasSize in
            let scale = canvasSize.width / 100
            func path(_ points: [CGPoint]) -> Path {
                var p = Path()
                p.addLines(points.map { CGPoint(x: $0.x * scale, y: $0.y * scale) })
                p.closeSubpath()
                return p
            }
            let ink = Color.hex(0x1D2133), cream = Color.hex(0xFFFAF0)
            let openCell = colorScheme == .dark ? cream : ink
            for cell in [Self.topLeft, Self.topRight] {
                let p = path(cell)
                let shading: GraphicsContext.Shading
                if isSmall {
                    shading = .color(Self.amber)
                } else {
                    // Top-left to bottom-right across each cell, as the SVG's objectBoundingBox gradient.
                    let box = p.boundingRect.insetBy(dx: -3.5 * scale, dy: -3.5 * scale)
                    shading = .linearGradient(Gradient(stops: [.init(color: Self.honey, location: 0), .init(color: Self.amber, location: 0.5),
                                                               .init(color: Self.ember, location: 1)]),
                                              startPoint: box.origin, endPoint: CGPoint(x: box.maxX, y: box.maxY))
                }
                context.fill(p, with: shading)
                context.stroke(p, with: shading, style: StrokeStyle(lineWidth: 7 * scale, lineJoin: .round))
            }
            let lower = path(Self.lower)
            if isSmall {
                context.fill(lower, with: .color(openCell))
                context.stroke(lower, with: .color(openCell), style: StrokeStyle(lineWidth: 7 * scale, lineJoin: .round))
            } else {
                context.stroke(lower, with: .color(openCell), style: StrokeStyle(lineWidth: 5 * scale, lineJoin: .round))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

private extension CGPoint {
    init(_ pair: (CGFloat, CGFloat)) { self.init(x: pair.0, y: pair.1) }
}

/// "ElBeeHQ": the canonical drawn wordmark (Nunito 900 outlines), the same in every ElBeeHQ app and on the site.
/// "ElBee" in ink or cream and "HQ" in amber, the light or dark drawing by appearance (the `ElBeeHQWordmark` asset).
struct ElBeeHQWordmark: View {
    /// The type size it is drawn at: the drawing is 4.12 em wide and 0.925 em tall, the Q's tail 0.209 em below the
    /// baseline.
    var size: CGFloat = 22
    static let widthPerEm: CGFloat = 4.12, heightPerEm: CGFloat = 0.925, descentPerEm: CGFloat = 0.209

    var body: some View {
        Image("ElBeeHQWordmark")
            .resizable()
            .interpolation(.high)
            .frame(width: size * Self.widthPerEm, height: size * Self.heightPerEm)
            // Centre the capitals, not the capitals plus the Q's tail, on the hive beside it.
            .offset(y: size * Self.descentPerEm / 2)
            .accessibilityElement()
            .accessibilityLabel("ElBeeHQ")
            .accessibilityAddTraits(.isImage)
    }
}

/// The hive beside the wordmark. Keep it at least 110 pt wide; below that, use the hive alone.
struct ElBeeHQLockup: View {
    /// The wordmark's point size; the hive is sized to sit with it.
    var size: CGFloat = 22

    var body: some View {
        HStack(spacing: size * 0.15) {
            ElBeeHQHive(size: size * 2)
            ElBeeHQWordmark(size: size)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("ElBeeHQ")
    }
}

/// "Made by ElBeeHQ", for Settings and the About window.
struct MadeByElBeeHQ: View {
    var body: some View {
        VStack(spacing: 2) {
            Text("Made by").font(.caption).foregroundStyle(.secondary)
            ElBeeHQLockup(size: 22)
        }
        // Clear space: one cell's height on every side (the hive's own margin covers part of it).
        .padding(ElBeeHQHive.cellHeight(forHiveSize: 44) / 2)
    }

    /// The credit as an image, for the standard About window, drawn for the given appearance.
    @MainActor
    static func image(dark: Bool) -> NSImage? {
        let renderer = ImageRenderer(content: MadeByElBeeHQ().environment(\.colorScheme, dark ? .dark : .light))
        renderer.scale = 2
        return renderer.nsImage
    }

    static let website = URL(string: "https://elbeehq.com")!
    static let sourceCode = URL(string: "https://github.com/ElBeeHQ/ElBeeStats")!

    /// The About window's credits: the credit centred under the version, ElBeeHQ.com and the
    /// licence and source beneath it, then the GPL's notice.
    @MainActor
    static func aboutCredits(dark: Bool) -> NSAttributedString {
        let credits = NSMutableAttributedString()
        let centred = NSMutableParagraphStyle()
        centred.alignment = .center
        if let image = image(dark: dark) {
            let attachment = NSTextAttachment()
            attachment.image = image
            attachment.bounds = CGRect(origin: .zero, size: image.size)
            credits.append(NSAttributedString(attachment: attachment))
            credits.append(NSAttributedString(string: "\n"))
        }
        credits.addAttribute(.paragraphStyle, value: centred, range: NSRange(location: 0, length: credits.length))
        // The link sits below the lockup's clear space (the image carries half a cell; this adds the other half).
        let linkStyle = NSMutableParagraphStyle()
        linkStyle.alignment = .center
        linkStyle.paragraphSpacingBefore = ElBeeHQHive.cellHeight(forHiveSize: 44) / 2
        credits.append(NSAttributedString(string: "ElBeeHQ.com", attributes: [
            .link: website,
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .paragraphStyle: linkStyle,
            .toolTip: "Open the ElBeeHQ website",
        ]))
        // Kept to two lines: the About window's credits area doesn't grow, and cuts off anything longer.
        credits.append(NSAttributedString(string: "  ·  ", attributes: [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.secondaryLabelColor,
            .paragraphStyle: linkStyle,
        ]))
        credits.append(NSAttributedString(string: "Licence and source", attributes: [
            .link: sourceCode,
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .paragraphStyle: linkStyle,
            .toolTip: "Open ElBee Stats on GitHub",
        ]))
        let legalStyle = NSMutableParagraphStyle()
        legalStyle.alignment = .center
        legalStyle.paragraphSpacingBefore = 4
        credits.append(NSAttributedString(string: "\nFree software (GNU GPL v3), no warranty", attributes: [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.secondaryLabelColor,
            .paragraphStyle: legalStyle,
        ]))
        return credits
    }
}
