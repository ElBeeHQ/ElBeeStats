import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Renders the summary card to an image and copies, saves or shares it.
enum ShareService {
    static func renderCard(for repository: TrackedRepository) -> NSImage? {
        let card = ShareCardView(repository: repository, metrics: RepositoryMetrics(repository: repository))
        let renderer = ImageRenderer(content: card.environment(\.colorScheme, .light))
        renderer.scale = 2
        renderer.proposedSize = ProposedViewSize(ShareCardView.size)
        // The card has its own light background, so colours that follow the appearance must resolve as Light
        // even while the app is in Dark Mode.
        var image: NSImage?
        NSAppearance(named: .aqua)?.performAsCurrentDrawingAppearance { image = renderer.nsImage }
        return image
    }

    static func pngData(_ image: NSImage) -> Data? {
        guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }

    static func copyImage(for repository: TrackedRepository) throws {
        guard let image = renderCard(for: repository) else { throw ShareError.renderFailed }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([image])
    }

    static func saveImage(for repository: TrackedRepository) throws {
        guard let image = renderCard(for: repository), let data = pngData(image) else { throw ShareError.renderFailed }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "\(repository.owner)-\(repository.name)-downloads.png"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try data.write(to: url)
    }

    /// Shows the system share menu (Messages, Mail, AirDrop…) anchored to the window's toolbar area.
    static func share(for repository: TrackedRepository) throws {
        guard let image = renderCard(for: repository) else { throw ShareError.renderFailed }
        guard let window = NSApp.keyWindow, let view = window.contentView else { return }
        let picker = NSSharingServicePicker(items: [image])
        let anchor = NSRect(x: view.bounds.maxX - 60, y: view.bounds.maxY - 4, width: 1, height: 1)
        picker.show(relativeTo: anchor, of: view, preferredEdge: .minY)
    }

    static func copyText(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    enum ShareError: LocalizedError {
        case renderFailed
        var errorDescription: String? { "Couldn’t create the image." }
    }
}

/// README badges served by shields.io, which reads GitHub's public download counts.
/// Note: shields.io counts every asset, including update and checksum files.
nonisolated enum ReadmeBadge: String, CaseIterable, Identifiable, Sendable {
    case total, latest
    var id: String { rawValue }

    var title: String {
        switch self {
        case .total: return "Total downloads"
        case .latest: return "Latest release downloads"
        }
    }

    func imageURL(owner: String, repo: String) -> String {
        let base = "https://img.shields.io/github/downloads/\(owner)/\(repo)"
        switch self {
        case .total: return "\(base)/total"
        case .latest: return "\(base)/latest/total"
        }
    }

    func markdown(owner: String, repo: String) -> String {
        "[![\(title)](\(imageURL(owner: owner, repo: repo)))](https://github.com/\(owner)/\(repo)/releases)"
    }

    func html(owner: String, repo: String) -> String {
        "<a href=\"https://github.com/\(owner)/\(repo)/releases\"><img alt=\"\(title)\" src=\"\(imageURL(owner: owner, repo: repo))\"></a>"
    }
}
