import SwiftUI

/// Flattened, sortable value type for the assets table.
nonisolated struct AssetRow: Identifiable, Sendable {
    let id: Int
    let name: String
    let tag: String
    let downloads: Int
    let delta: Int?
    let perDay: Double
    let size: Int
    let bandwidth: Int64
    let share: Double
    let contentType: String
    let published: Date
    let prerelease: Bool
    let draft: Bool
    let fileExtension: String
    let kind: AssetKind
    let isCounted: Bool
    let platform: Platform
    let architecture: Architecture

    /// Sort key for the delta column (rows without history sort lowest).
    var deltaSort: Int { delta ?? Int.min }

    @MainActor init(asset: AssetRecord, metrics: RepositoryMetrics, now: Date) {
        id = asset.assetID
        name = asset.name
        tag = asset.release?.tagName ?? "—"
        downloads = asset.downloadCount
        delta = metrics.deltaSincePrevious(for: asset)
        perDay = asset.downloadsPerDay(now: now)
        size = asset.size
        bandwidth = asset.bandwidth
        share = asset.shareOfRelease
        contentType = asset.contentType
        published = asset.release?.publishedAt ?? asset.createdAt
        prerelease = asset.release?.prerelease ?? false
        draft = asset.release?.draft ?? false
        fileExtension = asset.fileExtension
        kind = asset.kind
        isCounted = asset.isCounted(includeAuxiliary: metrics.includeAuxiliary)
        platform = asset.platform
        architecture = asset.architecture
    }
}

struct AssetsExplorerView: View {
    let repository: TrackedRepository
    let metrics: RepositoryMetrics

    private static let all = "__all__"

    @State private var searchText = ""
    @State private var releaseFilter = Self.all
    @State private var typeFilter = Self.all
    @State private var kindFilter = Self.all
    @State private var platformFilter = Self.all
    @State private var includePrereleases = true
    @State private var sortOrder = [KeyPathComparator(\AssetRow.downloads, order: .reverse)]
    @State private var selection: AssetRow.ID?
    @State private var showInspector = false

    var body: some View {
        let now = Date.now
        let assets = repository.allAssets
        let allRows = assets.map { AssetRow(asset: $0, metrics: metrics, now: now) }
        let rows = filter(allRows).sorted(using: sortOrder)

        VStack(spacing: 0) {
            filterBar(allRows: allRows)
            Divider()
            table(rows)
            Divider()
            footer(rows)
        }
        .searchable(text: $searchText, placement: .toolbar, prompt: "Search assets, tags, types")
        .inspector(isPresented: $showInspector) {
            Group {
                if let id = selection, let asset = assets.first(where: { $0.assetID == id }) {
                    AssetInspectorView(asset: asset, metrics: metrics)
                } else {
                    ContentUnavailableView("No Asset Selected", systemImage: "doc.questionmark",
                                           description: Text("Select an asset to view its metadata and release notes."))
                }
            }
            .inspectorColumnWidth(min: 300, ideal: 360, max: 560)
            .toolbar {
                ToolbarItem {
                    Button { showInspector.toggle() } label: { Label("Inspector", systemImage: "sidebar.trailing") }
                        .help("Show or hide the inspector (⌥⌘I)")
                        .keyboardShortcut("i", modifiers: [.command, .option])
                }
            }
        }
        .onChange(of: selection) { _, newValue in
            if newValue != nil { showInspector = true }
        }
    }

    // MARK: Filtering

    private func filter(_ rows: [AssetRow]) -> [AssetRow] {
        let query = searchText.trimmingCharacters(in: .whitespaces).lowercased()
        return rows.filter { row in
            if !includePrereleases && row.prerelease { return false }
            if releaseFilter != Self.all && row.tag != releaseFilter { return false }
            if typeFilter != Self.all && row.fileExtension != typeFilter && row.contentType != typeFilter { return false }
            if kindFilter != Self.all && row.kind.rawValue != kindFilter { return false }
            if platformFilter != Self.all && row.platform.rawValue != platformFilter { return false }
            if !query.isEmpty {
                return row.name.lowercased().contains(query)
                    || row.tag.lowercased().contains(query)
                    || row.contentType.lowercased().contains(query)
            }
            return true
        }
    }

    private func filterBar(allRows: [AssetRow]) -> some View {
        let tags = repository.chronologicalReleases.reversed().map(\.tagName)
        let extensions = Set(allRows.map(\.fileExtension)).sorted()
        let mimeTypes = Set(allRows.map(\.contentType)).sorted()

        return HStack(spacing: 14) {
            Picker("Release", selection: $releaseFilter) {
                Text("All Releases").tag(Self.all)
                Divider()
                ForEach(tags, id: \.self) { Text($0).tag($0) }
            }
            .frame(maxWidth: 220)

            Picker("Type", selection: $typeFilter) {
                Text("All Types").tag(Self.all)
                Section("File Extension") {
                    ForEach(extensions, id: \.self) { Text(".\($0)").tag($0) }
                }
                Section("MIME Type") {
                    ForEach(mimeTypes, id: \.self) { Text($0).tag($0) }
                }
            }
            .frame(maxWidth: 240)

            Picker("Kind", selection: $kindFilter) {
                Text("All Kinds").tag(Self.all)
                Divider()
                ForEach(AssetKind.allCases) { Label($0.title, systemImage: $0.systemImage).tag($0.rawValue) }
            }
            .frame(maxWidth: 220)

            Picker("Platform", selection: $platformFilter) {
                Text("All Platforms").tag(Self.all)
                Divider()
                ForEach(Platform.allCases.filter { p in allRows.contains { $0.platform == p } }) {
                    Label($0.rawValue, systemImage: $0.systemImage).tag($0.rawValue)
                }
            }
            .frame(maxWidth: 200)

            Toggle("Include pre-releases", isOn: $includePrereleases)
                .toggleStyle(.checkbox)

            Spacer()

            if releaseFilter != Self.all || typeFilter != Self.all || kindFilter != Self.all || platformFilter != Self.all
                || !includePrereleases || !searchText.isEmpty {
                Button("Clear Filters") {
                    releaseFilter = Self.all
                    typeFilter = Self.all
                    kindFilter = Self.all
                    platformFilter = Self.all
                    includePrereleases = true
                    searchText = ""
                }
                .buttonStyle(.link)
            }
        }
        .controlSize(.small)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    // MARK: Table

    private func table(_ rows: [AssetRow]) -> some View {
        Table(rows, selection: $selection, sortOrder: $sortOrder) {
            TableColumn("File Name", value: \.name) { row in
                HStack(spacing: 6) {
                    Image(systemName: row.kind == .download ? FileIcon.symbol(for: row.fileExtension) : row.kind.systemImage)
                        .foregroundStyle(row.isCounted ? Color.secondary : Color.brandAccentText)
                        .help(row.isCounted ? row.kind.title : "\(row.kind.title): not counted in download totals")
                    Text(row.name).lineLimit(1).truncationMode(.middle)
                        .foregroundStyle(row.isCounted ? Color.primary : Color.secondary)
                }
                .help(row.name)
            }
            .width(min: 180, ideal: 280)

            TableColumn("Release", value: \.tag) { row in
                HStack(spacing: 4) {
                    Text(row.tag).lineLimit(1)
                    if row.prerelease { Badge(text: "Pre", color: .secondary) }
                    if row.draft { Badge(text: "Draft", color: .gray) }
                }
            }
            .width(min: 80, ideal: 120)

            TableColumn("Downloads", value: \.downloads) { row in
                Text(row.downloads.formatted()).monospacedDigit().frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 70, ideal: 90)

            TableColumn("Delta", value: \.deltaSort) { row in
                Group {
                    if let d = row.delta {
                        Text(d.signedFormatted).foregroundStyle(d > 0 ? Color.green : Color.secondary)
                    } else {
                        Text("—").foregroundStyle(.tertiary)
                    }
                }
                .monospacedDigit()
                .frame(maxWidth: .infinity, alignment: .trailing)
                .help("Change since previous refresh")
            }
            .width(min: 50, ideal: 64)

            TableColumn("Downloads/Day", value: \.perDay) { row in
                Text(row.perDay.perDayFormatted).monospacedDigit().frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 70, ideal: 96)

            TableColumn("File Size", value: \.size) { row in
                Text(Int64(row.size).byteFormatted).monospacedDigit().frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 60, ideal: 80)

            TableColumn("Bandwidth", value: \.bandwidth) { row in
                Text(row.bandwidth.byteFormatted).monospacedDigit().frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 70, ideal: 90)

            TableColumn("Share", value: \.share) { row in
                HStack(spacing: 6) {
                    ProgressView(value: row.share).progressViewStyle(.linear).tint(Color.brandAccentLine).frame(width: 36).controlSize(.mini)
                    Text(row.share.percentFormatted).monospacedDigit()
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
                .help("Share of the release’s downloads")
            }
            .width(min: 80, ideal: 100)

            TableColumn("Content Type", value: \.contentType) { row in
                Text(row.contentType).foregroundStyle(.secondary).lineLimit(1).help(row.contentType)
            }
            .width(min: 90, ideal: 150)

            TableColumn("Published", value: \.published) { row in
                Text(row.published, format: .dateTime.year().month(.abbreviated).day())
                    .help(row.published.formatted(date: .complete, time: .shortened))
            }
            .width(min: 80, ideal: 100)
        }
        .contextMenu(forSelectionType: AssetRow.ID.self) { ids in
            if let id = ids.first, let asset = repository.allAssets.first(where: { $0.assetID == id }) {
                Button("Copy Download URL") { Clipboard.copy(asset.browserDownloadURL) }
                if let sha = asset.sha256 { Button("Copy SHA-256") { Clipboard.copy(sha) } }
                Button("Copy File Name") { Clipboard.copy(asset.name) }
            }
        } primaryAction: { ids in
            if let id = ids.first { selection = id; showInspector = true }
        }
        .overlay {
            if rows.isEmpty {
                ContentUnavailableView.search(text: searchText)
            }
        }
    }

    private func footer(_ rows: [AssetRow]) -> some View {
        let downloads = rows.reduce(0) { $0 + ($1.isCounted ? $1.downloads : 0) }
        let uncounted = rows.reduce(0) { $0 + ($1.isCounted ? 0 : $1.downloads) }
        let bandwidth = rows.reduce(Int64(0)) { $0 + $1.bandwidth }
        return HStack {
            Text("\(rows.count.formatted()) of \(repository.allAssets.count.formatted()) assets")
            Spacer()
            Text("\(downloads.formatted()) downloads\(uncounted > 0 ? " (+\(uncounted.formatted()) update/checksum)" : "") · \(bandwidth.byteFormatted) served")
                .monospacedDigit()
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }
}

struct Badge: View {
    let text: String
    let color: Color
    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 5).padding(.vertical, 1)
            .background(color.opacity(0.18), in: Capsule())
            .foregroundStyle(color)
    }
}

enum FileIcon {
    static func symbol(for ext: String) -> String {
        switch ext {
        case "dmg", "pkg", "iso", "img": return "externaldrive"
        case "zip", "tar.gz", "tgz", "tar.xz", "tar.bz2", "tar.zst", "7z", "gz", "xz", "rar", "bz2", "zst": return "doc.zipper"
        case "exe", "msi", "msix", "appx": return "pc"
        case "deb", "rpm", "apk", "appimage", "snap", "flatpak", "pkg.tar.zst": return "shippingbox"
        case "sha256", "sha512", "sig", "asc", "minisig", "pem", "sbom", "intoto", "jsonl": return "checkmark.shield"
        case "json", "yml", "yaml", "txt", "md", "xml": return "doc.text"
        default: return "doc"
        }
    }
}

enum Clipboard {
    static func copy(_ string: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
    }
}
