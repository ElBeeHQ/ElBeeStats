// Renders an SVG to a transparent PNG with WebKit, which draws the SVG filters (glow, shadows) correctly.
// Usage: swift render.swift input.svg output.png size
import AppKit
import WebKit

let args = CommandLine.arguments
guard args.count == 4, let size = Double(args[3]) else { print("usage: render.swift in.svg out.png size"); exit(1) }
let svg = try String(contentsOfFile: args[1], encoding: .utf8)
let html = """
<html><head><style>html,body{margin:0;background:transparent}svg{display:block;width:\(Int(size))px;height:\(Int(size))px}</style></head><body>\(svg)</body></html>
"""

final class Renderer: NSObject, WKNavigationDelegate {
    let view: WKWebView
    init(size: Double) {
        view = WKWebView(frame: NSRect(x: 0, y: 0, width: size, height: size))
        view.setValue(false, forKey: "drawsBackground")
        super.init()
        view.navigationDelegate = self
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        let config = WKSnapshotConfiguration()
        config.rect = webView.bounds
        config.snapshotWidth = NSNumber(value: Double(webView.bounds.width))
        webView.takeSnapshot(with: config) { image, error in
            guard let image, let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
                  let png = rep.representation(using: .png, properties: [:]) else { print(error ?? "snapshot failed"); exit(1) }
            try! png.write(to: URL(fileURLWithPath: args[2]))
            exit(0)
        }
    }
}

let app = NSApplication.shared
let renderer = Renderer(size: size)
renderer.view.loadHTMLString(html, baseURL: nil)
app.run()
