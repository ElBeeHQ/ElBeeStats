import SwiftUI

struct AssetInspectorView: View {
    let asset: AssetRecord
    let metrics: RepositoryMetrics
    @Environment(\.openURL) private var openURL
    @Environment(AppModel.self) private var model

    var body: some View {
        Form {
            Section {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: FileIcon.symbol(for: asset.fileExtension))
                        .font(.system(size: 28))
                        .foregroundStyle(Color.brandAccentText)
                        .frame(width: 34)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(asset.name).font(.headline).textSelection(.enabled)
                        if let label = asset.label, !label.isEmpty {
                            Text(label).foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.vertical, 2)
            }

            Section {
                Picker("Counts As", selection: Binding<AssetKind?>(
                    get: { asset.kindOverride },
                    set: { asset.kindOverride = $0; model.recomputeCountedTotals() })) {
                    Text("Automatic (\(asset.detectedKind.title))").tag(AssetKind?.none)
                    Divider()
                    ForEach(AssetKind.allCases) { Label($0.title, systemImage: $0.systemImage).tag(AssetKind?.some($0)) }
                }
                LabeledContent("System") { Label(asset.platform.rawValue, systemImage: asset.platform.systemImage) }
                LabeledContent("Processor", value: asset.architecture.rawValue)
            } header: {
                Text("What It Is")
            } footer: {
                Text(asset.isCounted(includeAuxiliary: metrics.includeAuxiliary)
                     ? "Counted in download totals."
                     : "Not counted in download totals. Update feeds and checksums are usually fetched by software, not people. You can change this here for one file, or in Settings › Tracking for all of them.")
                    .foregroundStyle(.secondary)
            }

            Section("Downloads") {
                LabeledContent("All Downloads", value: asset.downloadCount.formatted())
                LabeledContent("Since Last Refresh") {
                    if let d = metrics.deltaSincePrevious(for: asset) { Text(d.signedFormatted) } else { Text("—") }
                }
                LabeledContent("A Day, on Average", value: asset.downloadsPerDay().perDayFormatted)
                LabeledContent("File Size") {
                    Text("\(Int64(asset.size).byteFormatted) (\(asset.size.formatted()) bytes)")
                }
                LabeledContent("Data Downloaded (Estimate)", value: asset.bandwidth.byteFormatted)
                LabeledContent("Share of Release") {
                    HStack {
                        ProgressView(value: asset.shareOfRelease).tint(Color.brandAccentLine).frame(width: 70)
                        Text(asset.shareOfRelease.percentFormatted).monospacedDigit()
                    }
                }
            }

            Section("Technical Details") {
                LabeledContent("File ID") { Text(String(asset.assetID)).textSelection(.enabled) }
                LabeledContent("Type") { Text(asset.contentType).textSelection(.enabled) }
                LabeledContent("State", value: asset.state)
                LabeledContent("Extension", value: asset.fileExtension)
                LabeledContent("Created", value: asset.createdAt.formatted(date: .abbreviated, time: .standard))
                LabeledContent("Updated", value: asset.updatedAt.formatted(date: .abbreviated, time: .standard))
            }

            Section("Uploader") {
                if let login = asset.uploaderLogin {
                    HStack(spacing: 8) {
                        AvatarView(urlString: asset.uploaderAvatarURL, size: 26)
                        Text(login).textSelection(.enabled)
                        Spacer()
                        if let url = (asset.uploaderHTMLURL ?? "https://github.com/\(login)").asURL {
                            Button { openURL(url) } label: { Image(systemName: "arrow.up.right.square") }
                                .buttonStyle(.borderless)
                                .help("Open profile on GitHub")
                        }
                    }
                } else {
                    Text("Unknown").foregroundStyle(.secondary)
                }
            }

            Section("Checksum") {
                CopyableValue(title: "SHA-256", value: asset.sha256, monospaced: true,
                              placeholder: "GitHub has no checksum for this file.")
            }

            Section("Link") {
                CopyableValue(title: "URL", value: asset.browserDownloadURL, monospaced: false, placeholder: "")
                if let url = asset.browserDownloadURL.asURL {
                    Button { openURL(url) } label: { Label("Download in Browser", systemImage: "arrow.down.circle") }
                }
            }

            if let release = asset.release {
                Section("Release") {
                    LabeledContent("Tag") {
                        HStack(spacing: 4) {
                            Text(release.tagName).textSelection(.enabled)
                            if release.prerelease { Badge(text: "Pre-release", color: .secondary) }
                            if release.draft { Badge(text: "Draft", color: .gray) }
                        }
                    }
                    if let name = release.name, !name.isEmpty { LabeledContent("Name", value: name) }
                    LabeledContent("Target", value: release.targetCommitish)
                    if let author = release.authorLogin { LabeledContent("Author", value: author) }
                    if let published = release.publishedAt {
                        LabeledContent("Published", value: published.formatted(date: .abbreviated, time: .shortened))
                    }
                    LabeledContent("Created", value: release.createdAt.formatted(date: .abbreviated, time: .shortened))
                    LabeledContent("Release Downloads", value: release.totalDownloads.formatted())
                    if let reactions = release.reactions, reactions.totalCount > 0 {
                        LabeledContent("Reactions") {
                            Text(reactions.summary.map { "\($0.emoji) \($0.count)" }.joined(separator: "  "))
                        }
                        .help("\(reactions.totalCount) reactions on this release")
                    }
                    LabeledContent("Release Data (Estimate)", value: release.totalBandwidth.byteFormatted)
                    if let url = release.htmlURL.asURL {
                        Button { openURL(url) } label: { Label("View Release on GitHub", systemImage: "safari") }
                    }
                }

                Section("Release Notes") {
                    if let body = release.body, !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        MarkdownText(source: body)
                    } else {
                        Text("No release notes.").foregroundStyle(.secondary)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// A value with a one-click copy button and transient confirmation.
struct CopyableValue: View {
    let title: String
    let value: String?
    let monospaced: Bool
    let placeholder: String
    @State private var copied = false

    var body: some View {
        if let value, !value.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(title).foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        Clipboard.copy(value)
                        withAnimation { copied = true }
                        Task {
                            try? await Task.sleep(for: .seconds(1.5))
                            withAnimation { copied = false }
                        }
                    } label: {
                        Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                    }
                    .buttonStyle(.borderless)
                    .help("Copy \(title) to the clipboard")
                }
                Text(value)
                    .font(monospaced ? .system(.callout, design: .monospaced) : .callout)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else {
            LabeledContent(title) { Text(placeholder.isEmpty ? "—" : placeholder).foregroundStyle(.secondary) }
        }
    }
}

/// Renders GitHub-flavoured Markdown release notes, block by block (headings, lists, paragraphs, code).
struct MarkdownText: View {
    let source: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                view(for: block)
            }
        }
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private enum Block {
        case heading(Int, String)
        case bullet(String)
        case code(String)
        case paragraph(String)
    }

    private var blocks: [Block] {
        var result: [Block] = []
        var paragraph: [String] = []
        var code: [String]?
        func flush() {
            if !paragraph.isEmpty { result.append(.paragraph(paragraph.joined(separator: " "))); paragraph = [] }
        }
        for rawLine in source.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") {
                if let c = code { result.append(.code(c.joined(separator: "\n"))); code = nil } else { flush(); code = [] }
                continue
            }
            if code != nil { code?.append(rawLine); continue }
            if line.isEmpty { flush(); continue }
            if line.hasPrefix("#") {
                flush()
                let level = line.prefix(while: { $0 == "#" }).count
                result.append(.heading(level, line.dropFirst(level).trimmingCharacters(in: .whitespaces)))
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("+ ") {
                flush()
                result.append(.bullet(String(line.dropFirst(2))))
            } else {
                paragraph.append(line)
            }
        }
        if let c = code { result.append(.code(c.joined(separator: "\n"))) }
        flush()
        return result
    }

    @ViewBuilder
    private func view(for block: Block) -> some View {
        switch block {
        case .heading(let level, let text):
            inline(text).font(level <= 1 ? .title3.bold() : level == 2 ? .headline : .subheadline.bold())
                .padding(.top, 4)
        case .bullet(let text):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("•").foregroundStyle(.secondary)
                inline(text)
            }
        case .code(let text):
            Text(text)
                .font(.system(.caption, design: .monospaced))
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
        case .paragraph(let text):
            inline(text)
        }
    }

    private func inline(_ text: String) -> Text {
        if let attributed = try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) {
            return Text(attributed)
        }
        return Text(text)
    }
}

extension String {
    var asURL: URL? { URL(string: self) }
}
