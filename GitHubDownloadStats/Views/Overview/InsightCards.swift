import Charts
import SwiftUI

// MARK: - Platforms & architectures

struct PlatformBreakdownCard: View {
    enum Scope: String, CaseIterable, Identifiable {
        case all = "All Releases"
        case latest = "Latest Release"
        var id: String { rawValue }
    }

    let repository: TrackedRepository
    let metrics: RepositoryMetrics
    @State private var scope: Scope = .all

    var body: some View {
        let assets = scope == .all ? repository.allAssets : (metrics.latestRelease?.assets ?? [])
        let slices = RepositoryMetrics.platformBreakdown(assets)
        let total = slices.reduce(0) { $0 + $1.downloads }

        ChartCard(title: "Platforms", subtitle: "Detected from file names", systemImage: "desktopcomputer") {
            VStack(alignment: .leading, spacing: 12) {
                BrandSegmentedPicker("Scope", selection: $scope, options: Scope.allCases) { Text($0.rawValue) }
                    .frame(maxWidth: 260)

                if total == 0 {
                    Text("No downloads to break down yet.")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 120)
                } else {
                    HStack(alignment: .center, spacing: 20) {
                        Chart(slices) { slice in
                            SectorMark(angle: .value("Downloads", slice.downloads),
                                       innerRadius: .ratio(0.62), angularInset: 1.2)
                                .cornerRadius(3)
                                .foregroundStyle(by: .value("Platform", slice.platform.rawValue))
                        }
                        .chartForegroundStyleScale(domain: slices.map(\.platform.rawValue),
                                                   range: BrandPalette.colors(for: slices.map(\.platform.rawValue)))
                        .chartLegend(.hidden)
                        .frame(width: 140, height: 140)
                        .overlay {
                            VStack(spacing: 0) {
                                Text(total.compactFormatted).font(.title3.weight(.semibold).monospacedDigit())
                                Text("downloads").font(.caption2).foregroundStyle(.secondary)
                            }
                        }

                        VStack(alignment: .leading, spacing: 9) {
                            ForEach(slices) { slice in
                                row(slice, total: total)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if slices.contains(where: { $0.platform == .other }) {
                        Text("“Other” means the file name doesn’t mention a platform. Checksums and update files aren’t included.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func row(_ slice: RepositoryMetrics.PlatformSlice, total: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Label(slice.platform.rawValue, systemImage: slice.platform.systemImage)
                    .font(.callout.weight(.medium))
                Spacer()
                Text(fraction(slice.downloads, total)).monospacedDigit()
                Text(slice.downloads.formatted()).monospacedDigit().foregroundStyle(.secondary)
                    .frame(minWidth: 50, alignment: .trailing)
            }
            let archs = slice.architectures.filter { $0.architecture != .unspecified || slice.architectures.count > 1 }
            if !archs.isEmpty {
                Text(archs.map { "\($0.architecture.rawValue) \(fraction($0.downloads, total))" }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 24)
            }
        }
    }

    private func fraction(_ part: Int, _ whole: Int) -> String {
        whole > 0 ? (Double(part) / Double(whole)).formatted(.percent.precision(.fractionLength(0))) : "—"
    }
}

// MARK: - Upgrade adoption

struct AdoptionCard: View {
    let metrics: RepositoryMetrics

    var body: some View {
        ChartCard(title: "Upgrade Adoption", subtitle: "Which releases people downloaded recently", systemImage: "arrow.up.forward.circle") {
            if let window = metrics.recentWindow {
                content(window)
            } else {
                Text("Needs at least two refreshes. Each refresh records a snapshot; adoption compares the latest one with the snapshot from 7 days earlier.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 120, alignment: .leading)
            }
        }
    }

    @ViewBuilder
    private func content(_ window: RepositoryMetrics.WindowDelta) -> some View {
        let active = metrics.recentByRelease.filter { $0.recentDownloads > 0 }
        let latestID = metrics.latestRelease?.releaseID
        let older = active.filter { $0.release.releaseID != latestID }
        let period = window.isPartial
            ? "since \(window.since.formatted(date: .abbreviated, time: .shortened))"
            : "in the last 7 days"

        VStack(alignment: .leading, spacing: 10) {
            if window.value == 0 {
                Text("No new downloads \(period).").foregroundStyle(.secondary)
            } else {
                if let share = metrics.latestReleaseRecentShare, let latest = metrics.latestRelease {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(share.formatted(.percent.precision(.fractionLength(0))))
                            .font(.system(size: 26, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(Color.brandAccentText)
                        Text("of the \(window.value.formatted()) downloads \(period) were the latest release, \(latest.tagName).")
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                ForEach(active.prefix(8)) { item in
                    HStack(spacing: 8) {
                        Text(item.release.tagName)
                            .font(.callout.monospaced())
                            .lineLimit(1)
                            .frame(width: 110, alignment: .leading)
                        ProgressView(value: Double(item.recentDownloads), total: Double(max(window.value, 1)))
                            .tint(item.release.releaseID == latestID ? Color.brandAccentLine : Color.secondary)
                        Text(item.recentDownloads.formatted())
                            .monospacedDigit()
                            .frame(minWidth: 44, alignment: .trailing)
                    }
                }

                if !older.isEmpty {
                    Label("\(older.count) older \(older.count == 1 ? "release is" : "releases are") still being downloaded. Check for outdated links to \(older.prefix(2).map(\.release.tagName).joined(separator: ", ")).",
                          systemImage: "exclamationmark.bubble")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

// MARK: - Community growth

struct CommunityCard: View {
    enum Metric: String, CaseIterable, Identifiable {
        case stars = "Stars", forks = "Forks", watchers = "Watchers", issues = "Open Issues"
        var id: String { rawValue }
        var keyPath: KeyPath<Snapshot, Int?> {
            switch self {
            case .stars: return \.stars
            case .forks: return \.forks
            case .watchers: return \.watchers
            case .issues: return \.openIssues
            }
        }
        var systemImage: String {
            switch self {
            case .stars: return "star.fill"
            case .forks: return "tuningfork"
            case .watchers: return "eye.fill"
            case .issues: return "smallcircle.filled.circle"
            }
        }
    }

    let repository: TrackedRepository
    @State private var metric: Metric = .stars

    var body: some View {
        let series = RepositoryMetrics.communitySeries(repository, metric.keyPath)

        ChartCard(title: "Community", subtitle: "Recorded with every refresh", systemImage: "person.3.fill") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    ForEach(Metric.allCases) { m in
                        Button { metric = m } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Label(m.rawValue, systemImage: m.systemImage)
                                    .font(.caption)
                                    .foregroundStyle(metric == m ? Color.brandAccentText : .secondary)
                                Text(current(m).formatted()).font(.title3.weight(.semibold).monospacedDigit())
                                if let change = weekChange(m) {
                                    Text("\(change.signedFormatted) this week")
                                        .font(.caption2)
                                        .foregroundStyle(change > 0 ? .green : .secondary)
                                }
                            }
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(metric == m ? Color.brandAccent.opacity(0.14) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }

                if series.count < 2 {
                    Text("History builds up from now on: each refresh records stars, forks, watchers and open issues.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
                } else {
                    Chart(series) { p in
                        LineMark(x: .value("Time", p.date), y: .value(metric.rawValue, p.value))
                            .foregroundStyle(Color.brandAccentLine)
                            .interpolationMethod(.stepEnd)
                        AreaMark(x: .value("Time", p.date), y: .value(metric.rawValue, p.value))
                            .foregroundStyle(Color.brandAccent.opacity(0.14))
                            .interpolationMethod(.stepEnd)
                    }
                    .chartYScale(domain: .automatic(includesZero: false))
                    .frame(height: 160)
                }
            }
        }
    }

    private func current(_ m: Metric) -> Int {
        switch m {
        case .stars: return repository.stargazersCount
        case .forks: return repository.forksCount
        case .watchers: return repository.subscribersCount ?? repository.watchersCount
        case .issues: return repository.openIssuesCount
        }
    }

    /// Change since the newest snapshot at least 7 days old (nil without enough history).
    private func weekChange(_ m: Metric) -> Int? {
        let series = RepositoryMetrics.communitySeries(repository, m.keyPath)
        guard series.count >= 2 else { return nil }
        let cutoff = Date.now.addingTimeInterval(-7 * 86_400)
        let base = series.last(where: { $0.date <= cutoff }) ?? series[0]
        return current(m) - base.value
    }
}
