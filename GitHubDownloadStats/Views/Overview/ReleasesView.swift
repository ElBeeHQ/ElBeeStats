import SwiftUI

/// Every release: what's new in it, its files, and how it did.
struct ReleasesView: View {
    enum Part: String, CaseIterable { case releases = "Releases", files = "All Files" }

    let repository: TrackedRepository
    let metrics: RepositoryMetrics
    @AppStorage(SettingsKeys.statsRange) private var range = StatsRange.month
    @State private var part: Part = .releases
    @State private var showsAll = false

    private static let firstShown = 10

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Space.l) {
                BrandSegmentedPicker("Show", selection: $part, options: Part.allCases) { Text($0.rawValue) }
                    .frame(width: 220)
                Spacer()
                if part == .releases { RangePicker() }
            }
            .padding(.horizontal, Space.l + Space.s).padding(.vertical, Space.m)
            Divider()
            switch part {
            case .releases: releases
            case .files: AssetsExplorerView(repository: repository, metrics: metrics)
            }
        }
    }

    private var releases: some View {
        let all = Array(repository.chronologicalReleases.reversed())
        let stats = RangeStats(repository: repository, range: range)
        let shown = showsAll ? all : Array(all.prefix(Self.firstShown))

        return PageScroll {
            if all.isEmpty {
                ContentUnavailableView("No Releases Yet", systemImage: "shippingbox",
                                       description: Text("A release is a version its author has published, often with files to download. This repository hasn’t published one."))
                    .frame(maxWidth: .infinity, minHeight: 300)
            } else {
                RefreshProblem(repository: repository)
                ChartCard(title: "What’s new", systemImage: "text.alignleft", isLead: true) {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(shown) { release in
                            ReleaseEntry(release: release, metrics: metrics, isNewest: release.releaseID == metrics.latestRelease?.releaseID)
                            Divider()
                        }
                        if all.count > shown.count {
                            Button("Show All \(all.count.formatted()) Releases") { showsAll = true }.padding(.top, Space.m)
                        }
                    }
                }
                if stats.hasFiles {
                    AdoptionCard(stats: stats)
                    ReleaseDownloadsCard(repository: repository, metrics: metrics)
                    LaunchComparisonCard(repository: repository)
                }
                ReleaseRhythmCard(repository: repository)
            }
        }
    }
}

/// One release: opens to its notes, then its files.
private struct ReleaseEntry: View {
    let release: ReleaseRecord
    let metrics: RepositoryMetrics
    let isNewest: Bool
    @State private var isExpanded: Bool
    @Environment(\.openURL) private var openURL

    init(release: ReleaseRecord, metrics: RepositoryMetrics, isNewest: Bool) {
        self.release = release
        self.metrics = metrics
        self.isNewest = isNewest
        _isExpanded = State(initialValue: isNewest)
    }

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            VStack(alignment: .leading, spacing: Space.l) {
                if let body = release.body, !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    MarkdownText(source: body).frame(maxWidth: 720, alignment: .leading)
                } else {
                    Text("Its author didn’t write any notes.").foregroundStyle(.secondary)
                }
                files
                if let url = release.htmlURL.asURL {
                    Button { openURL(url) } label: { Label("Open This Release on GitHub", systemImage: "safari") }
                }
            }
            .padding(.leading, Space.s).padding(.vertical, Space.m)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: Space.s) {
                        Text(title).font(.body.weight(.semibold)).lineLimit(1)
                        if isNewest { Badge(text: "Newest", color: .brandAccentText) }
                        if release.prerelease { Badge(text: "Pre-release", color: .secondary) }
                        if release.draft { Badge(text: "Draft", color: .secondary) }
                    }
                    Text(release.sortDate.formatted(date: .long, time: .omitted)).font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Text(release.assets.isEmpty ? "No files" : Takeaway.count(release.totalDownloads, "download"))
                    .monospacedDigit().foregroundStyle(release.assets.isEmpty ? .secondary : .primary)
            }
            .contentShape(Rectangle())
            .onTapGesture { isExpanded.toggle() }
            .accessibilityElement(children: .combine)
        }
        .padding(.vertical, Space.s)
    }

    private var title: String {
        guard let name = release.name, !name.isEmpty, name != release.tagName else { return release.tagName }
        return name.contains(release.tagName) ? name : "\(release.tagName): \(name)"
    }

    @ViewBuilder private var files: some View {
        let assets = release.assets.sorted { ($0.kind == .download ? 0 : 1, -$0.downloadCount) < ($1.kind == .download ? 0 : 1, -$1.downloadCount) }
        if !assets.isEmpty {
            VStack(alignment: .leading, spacing: Space.s) {
                Text("Files").font(.headline)
                ForEach(assets) { asset in
                    HStack(spacing: Space.s) {
                        Image(systemName: asset.kind == .download ? FileIcon.symbol(for: asset.fileExtension) : asset.kind.systemImage)
                            .foregroundStyle(.secondary).frame(width: 20)
                        Text(asset.name).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                        Text(Int64(asset.size).byteFormatted).foregroundStyle(.secondary)
                        Spacer()
                        if let new = metrics.deltaSincePrevious(for: asset), new > 0 {
                            Text("\(new.signedFormatted) new").foregroundStyle(Color.statusRise)
                        }
                        Text(Takeaway.count(asset.downloadCount, "download"))
                    }
                    .monospacedDigit()
                    .contextMenu {
                        Button("Copy Download Link") { Clipboard.copy(asset.browserDownloadURL) }
                        Button("Copy File Name") { Clipboard.copy(asset.name) }
                    }
                }
            }
        }
    }
}

/// Which releases have been downloaded most.
struct ReleaseDownloadsCard: View {
    let repository: TrackedRepository
    let metrics: RepositoryMetrics

    var body: some View {
        let published = repository.chronologicalReleases.filter { !$0.draft }
        let top = published.max { $0.totalDownloads < $1.totalDownloads }
        ChartCard(title: "Downloads of each release", systemImage: "chart.bar",
                  takeaway: top.map { .mostDownloadedRelease(top: $0.tagName, downloads: $0.totalDownloads, newest: metrics.latestRelease?.tagName,
                                                             newestAgeDays: metrics.latestRelease.map { Date.now.timeIntervalSince($0.sortDate) / 86_400 }) },
                  explanation: "Oldest on the left. The colours are kinds of file.",
                  table: { ChartTable(columns: ["Release", "Date", "Downloads"], rows: published.reversed().map {
                      [$0.tagName, $0.sortDate.formatted(date: .abbreviated, time: .omitted), $0.totalDownloads.formatted()]
                  }) }) {
            ReleaseDownloadsChart(repository: repository)
        }
    }
}
