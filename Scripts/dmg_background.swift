// Draws the install window's background (the picture behind the disk image's Finder window) in the ElBee style:
// a dark amber backdrop with a soft honey glow, a glass panel holding the two icons, and a brand-gradient arrow
// from the app to Applications. Writes background.png and background@2x.png; Scripts/dmg_settings.py places the icons.
//
// Usage: swift Scripts/dmg_background.swift Distribution/dmg
//
// Finder draws the icons' names itself, in black on a Mac in light mode, so each name sits on a bright honey plate.
import AppKit

let size = CGSize(width: 660, height: 420)   // the window's content, in points (dmg_settings.py uses the same)
let appCentre = CGPoint(x: 170, y: 196)       // icon centres, from the top left (dmg_settings.py uses the same)
let applicationsCentre = CGPoint(x: 490, y: 196)
let iconSize: CGFloat = 128

let honey = NSColor(srgbRed: 1.0, green: 0.824, blue: 0.478, alpha: 1)
let amber = NSColor(srgbRed: 1.0, green: 0.690, blue: 0.125, alpha: 1)
let ember = NSColor(srgbRed: 1.0, green: 0.541, blue: 0.122, alpha: 1)

func glow(_ colour: NSColor, at centre: CGPoint, radius: CGFloat, alpha: CGFloat, in context: CGContext) {
    let colours = [colour.withAlphaComponent(alpha).cgColor, colour.withAlphaComponent(0).cgColor] as CFArray
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colours, locations: [0, 1])!
    context.drawRadialGradient(gradient, startCenter: centre, startRadius: 0, endCenter: centre, endRadius: radius, options: [])
}

func text(_ string: String, font: NSFont, colour: NSColor, centreX: CGFloat, top: CGFloat, kern: CGFloat = 0) {
    let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: colour, .kern: kern]
    let measured = (string as NSString).size(withAttributes: attributes)
    (string as NSString).draw(at: CGPoint(x: centreX - measured.width / 2, y: top), withAttributes: attributes)
}

func rounded(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
    let base = NSFont.systemFont(ofSize: size, weight: weight)
    return base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? base
}

func draw(in context: CGContext) {
    // Backdrop: warm near-black, lit from the top left and bottom right in the ElBee style.
    NSColor(srgbRed: 0.075, green: 0.059, blue: 0.039, alpha: 1).setFill()
    context.fill(CGRect(origin: .zero, size: size))
    glow(honey, at: CGPoint(x: 90, y: 40), radius: 340, alpha: 0.20, in: context)
    glow(ember, at: CGPoint(x: 600, y: 420), radius: 360, alpha: 0.20, in: context)
    glow(amber, at: appCentre, radius: 150, alpha: 0.22, in: context)

    // The glass panel the icons sit on.
    let panel = NSBezierPath(roundedRect: CGRect(x: 40, y: 88, width: 580, height: 236), xRadius: 24, yRadius: 24)
    NSColor.white.withAlphaComponent(0.055).setFill()
    panel.fill()
    NSColor.white.withAlphaComponent(0.11).setStroke()
    panel.lineWidth = 1
    panel.stroke()

    // Wordmark: "ElBee " in white, "Stats" in the brand gradient.
    let wordFont = rounded(24, .semibold)
    let first = NSAttributedString(string: "ElBee ", attributes: [.font: wordFont, .foregroundColor: NSColor.white])
    let second = NSAttributedString(string: "Stats", attributes: [.font: wordFont])
    let width = first.size().width + second.size().width
    let left = size.width / 2 - width / 2
    first.draw(at: CGPoint(x: left, y: 34))
    let statsRect = CGRect(x: left + first.size().width, y: 34, width: second.size().width, height: second.size().height)
    context.saveGState()
    let mask = NSImage(size: size, flipped: true) { _ in
        NSAttributedString(string: "Stats", attributes: [.font: wordFont, .foregroundColor: NSColor.white]).draw(at: statsRect.origin)
        return true
    }
    var maskRect = CGRect(origin: .zero, size: size)
    if let cg = mask.cgImage(forProposedRect: &maskRect, context: NSGraphicsContext.current, hints: nil) {
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: 1, y: -1)
        context.clip(to: CGRect(origin: .zero, size: size), mask: cg)
        context.scaleBy(x: 1, y: -1)
        context.translateBy(x: 0, y: -size.height)
        NSGradient(colors: [honey, amber, ember])!.draw(in: statsRect, angle: 0)
    }
    context.restoreGState()

    // Name plates under the icons.
    for centre in [appCentre, applicationsCentre] {
        let plate = NSBezierPath(roundedRect: CGRect(x: centre.x - 66, y: centre.y + iconSize / 2 + 7, width: 132, height: 24),
                                 xRadius: 12, yRadius: 12)
        NSGradient(colors: [honey.blended(withFraction: 0.35, of: .white)!, honey])!.draw(in: plate, angle: 90)
        NSColor.white.withAlphaComponent(0.55).setStroke()
        plate.lineWidth = 1
        plate.stroke()
    }

    // The arrow from the app to Applications, in the brand gradient.
    let startX = appCentre.x + iconSize / 2 + 22, endX = applicationsCentre.x - iconSize / 2 - 22
    let y = appCentre.y
    let arrow = NSBezierPath()
    arrow.move(to: CGPoint(x: startX, y: y))
    arrow.curve(to: CGPoint(x: endX - 4, y: y), controlPoint1: CGPoint(x: startX + 30, y: y - 18), controlPoint2: CGPoint(x: endX - 34, y: y - 18))
    arrow.move(to: CGPoint(x: endX - 16, y: y - 11))
    arrow.line(to: CGPoint(x: endX, y: y))
    arrow.line(to: CGPoint(x: endX - 16, y: y + 11))
    context.saveGState()
    context.setLineWidth(5)
    context.setLineCap(.round)
    context.setLineJoin(.round)
    context.setShadow(offset: .zero, blur: 14, color: amber.withAlphaComponent(0.55).cgColor)
    context.addPath(arrow.cgPath)
    context.replacePathWithStrokedPath()
    context.clip()
    NSGradient(colors: [honey, amber, ember])!.draw(in: CGRect(x: startX - 4, y: y - 30, width: endX - startX + 8, height: 60), angle: 0)
    context.restoreGState()

    // What to do, and what to expect the first time.
    text("Drag ElBee Stats onto Applications to install it.", font: .systemFont(ofSize: 15, weight: .semibold),
         colour: NSColor.white.withAlphaComponent(0.92), centreX: size.width / 2, top: 344)
    text("The first time it opens, macOS may ask you to allow it in System Settings › Privacy & Security.",
         font: .systemFont(ofSize: 11.5), colour: NSColor.white.withAlphaComponent(0.55), centreX: size.width / 2, top: 370)
}

func render(scale: CGFloat, to url: URL) throws {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = size   // points, so the 2x picture carries 144 dpi and Finder shows it at the same size
    NSGraphicsContext.saveGraphicsState()
    let graphics = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = graphics
    let context = graphics.cgContext
    context.translateBy(x: 0, y: size.height)   // draw from the top left, like the window
    context.scaleBy(x: 1, y: -1)
    let flipped = NSGraphicsContext(cgContext: context, flipped: true)
    NSGraphicsContext.current = flipped
    draw(in: context)
    NSGraphicsContext.restoreGraphicsState()
    try rep.representation(using: .png, properties: [:])!.write(to: url)
}

let folder = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
try render(scale: 1, to: folder.appendingPathComponent("background.png"))
try render(scale: 2, to: folder.appendingPathComponent("background@2x.png"))
print("Wrote background.png and background@2x.png to \(folder.path)")
