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

        ChartCard(title: "Which systems people use", systemImage: "desktopcomputer",
                  takeaway: .platforms(slices.map { ($0.platform.rawValue, $0.downloads) }, unknown: Platform.other.rawValue),
                  explanation: "Judged from each file’s name." + (slices.contains { $0.platform == .other } ? " “Other” means the name doesn’t say." : ""),
                  table: { ChartTable(columns: ["System", "Share", "Downloads"], rows: slices.map {
                      [$0.platform.rawValue, fraction($0.downloads, total), $0.downloads.formatted()]
                  }) }) {
            VStack(alignment: .leading, spacing: 12) {
                BrandSegmentedPicker("Scope", selection: $scope, options: Scope.allCases) { Text($0.rawValue) }
                    .frame(maxWidth: 260)

                if total > 0 {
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
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 24)
            }
        }
    }

    private func fraction(_ part: Int, _ whole: Int) -> String {
        whole > 0 ? (Double(part) / Double(whole)).formatted(.percent.precision(.fractionLength(0))) : "—"
    }
}

// MARK: - Which versions people get

struct AdoptionCard: View {
    let stats: RangeStats

    var body: some View {
        let active = stats.byRelease.filter { $0.recentDownloads > 0 }
        let total = active.reduce(0) { $0 + $1.recentDownloads }
        ChartCard(title: "Which versions people get", systemImage: "arrow.up.forward.circle", takeaway: stats.versionsTakeaway,
                  table: active.isEmpty ? nil : { ChartTable(columns: ["Release", "Share", "Downloads"], rows: active.map {
                      [$0.release.tagName, Takeaway.percent(Double($0.recentDownloads) / Double(max(total, 1))), $0.recentDownloads.formatted()]
                  }) }) {
            if stats.comparison.current == nil {
                EmptySection("This needs two refreshes, to see which files were downloaded in between.")
            } else {
                Grid(alignment: .leading, horizontalSpacing: Space.m, verticalSpacing: Space.s) {
                    ForEach(active.prefix(8)) { item in
                        GridRow {
                            Text(item.release.tagName).lineLimit(1)
                            ProgressView(value: Double(item.recentDownloads), total: Double(max(total, 1)))
                                .tint(item.release.releaseID == stats.latestRelease?.releaseID ? Color.brandAccentLine : Color.secondary)
                                .accessibilityHidden(true)
                            Text(item.recentDownloads.formatted()).monospacedDigit().gridColumnAlignment(.trailing)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                if active.count > 8 {
                    Text("And \(Takeaway.count(active.count - 8, "older release")).").font(.callout).foregroundStyle(.secondary)
                }
            }
        }
    }
}

// MARK: - Stars, forks, watchers and issues

struct CommunityCard: View {
    enum Metric: String, CaseIterable, Identifiable {
        case stars = "Stars", forks = "Forks", watchers = "Watchers", issues = "Open Issues"
        var id: String { rawValue }
        var systemImage: String {
            switch self {
            case .stars: "star"
            case .forks: "tuningfork"
            case .watchers: "eye"
            case .issues: "smallcircle.filled.circle"
            }
        }
        var audience: Takeaway.Audience {
            switch self {
            case .stars: .stars
            case .forks: .forks
            case .watchers: .watchers
            case .issues: .openIssues
            }
        }

        func series(_ repository: TrackedRepository) -> [RepositoryMetrics.HistoryPoint] {
            switch self {
            case .stars: RepositoryMetrics.starSeries(repository)
            case .forks: RepositoryMetrics.communitySeries(repository, \.forks)
            case .watchers: RepositoryMetrics.communitySeries(repository, \.watchers)
            case .issues: RepositoryMetrics.communitySeries(repository, \.openIssues)
            }
        }

        func current(_ repository: TrackedRepository) -> Int {
            switch self {
            case .stars: repository.stargazersCount
            case .forks: repository.forksCount
            case .watchers: repository.subscribersCount ?? repository.watchersCount
            case .issues: repository.openIssuesCount
            }
        }
    }

    let repository: TrackedRepository
    var range: StatsRange = .month
    @State private var metric: Metric = .stars

    var body: some View {
        let series = RepositoryMetrics.clip(metric.series(repository), from: range.start(now: .now))

        ChartCard(title: metric.rawValue, systemImage: metric.systemImage,
                  takeaway: Self.takeaway(metric, repository: repository, range: range),
                  table: series.count < 2 ? nil : { ChartTable(columns: ["Date", metric.rawValue], rows: Self.daily(series).reversed().map {
                      [$0.date.formatted(date: .abbreviated, time: .omitted), $0.value.formatted()]
                  }) }, isLead: true) {
            VStack(alignment: .leading, spacing: Space.m) {
                BrandSegmentedPicker("Show", selection: $metric, options: Metric.allCases) { Text($0.rawValue) }
                    .frame(maxWidth: 420)
                if series.count >= 2 {
                    chart(series)
                } else {
                    EmptySection("The chart starts here. ElBee Stats saves this figure every time it refreshes.")
                }
                if metric == .stars { StarHistoryLoader(repository: repository) }
            }
        }
    }

    /// What `metric` did over `range`, or since saved history began when that's more recent.
    static func takeaway(_ metric: Metric, repository: TrackedRepository, range: StatsRange, now: Date = .now) -> Takeaway {
        let series = metric.series(repository)
        let total = metric.current(repository)
        guard series.count >= 2, let first = series.first else { return .audience(metric.audience, total: total, change: nil, period: "") }
        if let start = range.start(now: now), let base = series.last(where: { $0.date <= start }) {
            return .audience(metric.audience, total: total, change: total - base.value, period: range.inThePeriod)
        }
        return .audience(metric.audience, total: total, change: total - first.value, period: "since \(first.date.formatted(date: .long, time: .omitted))")
    }

    /// The last figure of each day, for the table.
    private static func daily(_ series: [RepositoryMetrics.HistoryPoint]) -> [RepositoryMetrics.HistoryPoint] {
        var last: [Date: RepositoryMetrics.HistoryPoint] = [:]
        for p in series { last[Calendar.current.startOfDay(for: p.date)] = p }
        return last.values.sorted { $0.date < $1.date }
    }

    private func chart(_ series: [RepositoryMetrics.HistoryPoint]) -> some View {
        let notes = NoteMarkerContent.notes(for: repository, in: ReleaseMarker.range(of: series.map(\.date)))
        return Chart {
            ForEach(series) { p in
                AreaMark(x: .value("Time", p.date), y: .value(metric.rawValue, p.value))
                    .foregroundStyle(.linearGradient(colors: [Color.brandAccent.opacity(0.25), Color.brandAccent.opacity(0.02)],
                                                     startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("Time", p.date), y: .value(metric.rawValue, p.value))
                    .foregroundStyle(Color.brandAccentLine)
                    .lineStyle(StrokeStyle(lineWidth: 2))
            }
            NoteMarkerContent(notes: notes)
        }
        .chartYScale(domain: .automatic(includesZero: false))
        .chartXAxis { DateAxis.marks(for: series.map(\.date)) }
        .chartYAxis { AxisMarks { v in AxisGridLine(); AxisValueLabel { if let n = v.as(Int.self) { Text(n.compactFormatted) } } } }
        .frame(height: 220)
        // Room above for the note labels.
        .padding(.top, Space.l)
    }
}
