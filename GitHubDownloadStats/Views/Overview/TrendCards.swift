import Charts
import SwiftUI

// MARK: - Trends & forecast

struct TrendCard: View {
    let repository: TrackedRepository
    let metrics: RepositoryMetrics

    var body: some View {
        let trend = TrendSummary(repository: repository, metrics: metrics)

        ChartCard(title: "Trend & Forecast", subtitle: "Pace \(trend.rateBasis)", systemImage: "chart.line.uptrend.xyaxis") {
            VStack(alignment: .leading, spacing: 14) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 28) { stats(trend) }
                    VStack(alignment: .leading, spacing: 10) { stats(trend) }
                }

                if trend.daily.count >= 2 {
                    let range = ReleaseMarker.range(of: trend.daily.map(\.date))
                    let markers = range.map { ReleaseMarker.markers(for: repository, in: $0) } ?? []
                    let notes = NoteMarkerContent.notes(for: repository, in: range)
                    Chart {
                        ForEach(trend.daily) { p in
                            BarMark(x: .value("Day", p.date, unit: .day), y: .value("Downloads", p.downloads))
                                .foregroundStyle(Color.accentColor.opacity(0.35))
                            LineMark(x: .value("Day", p.date, unit: .day), y: .value("7-day average", p.movingAverage))
                                .foregroundStyle(Color.brandAccentLine)
                                .lineStyle(StrokeStyle(lineWidth: 2))
                                .interpolationMethod(.monotone)
                        }
                        ReleaseMarkerContent(markers: markers, unit: .day)
                        NoteMarkerContent(notes: notes, unit: .day)
                    }
                    .chartYScale(domain: .automatic(includesZero: true))
                    .frame(height: 160)
                    Text("Bars: downloads per day. Line: 7-day moving average. Dashed lines: releases (grey, finer dashes = pre-release). Solid lines: your notes.")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("The daily chart appears once snapshots exist on at least three different days.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    private func stats(_ trend: TrendSummary) -> some View {
        stat("Current pace", "\(trend.ratePerDay.perDayFormatted) / day")
        stat("Next 30 days", "≈ \(trend.projected30Days.formatted())")
        if let milestone = trend.nextMilestone {
            VStack(alignment: .leading, spacing: 2) {
                Text("Next milestone: \(milestone.formatted())").font(.caption).foregroundStyle(.secondary)
                if let eta = trend.milestoneETA {
                    Text(eta.formatted(.relative(presentation: .named)))
                        .font(.title3.weight(.semibold))
                    Text(eta.formatted(date: .abbreviated, time: .omitted)).font(.caption2).foregroundStyle(.secondary)
                } else {
                    Text("No recent downloads").font(.title3.weight(.semibold)).foregroundStyle(.secondary)
                }
                ProgressView(value: Double(metrics.totalDownloads), total: Double(milestone)).tint(Color.brandAccentLine).frame(width: 150)
            }
        }
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3.weight(.semibold).monospacedDigit())
        }
    }
}

// MARK: - Busiest days

struct WeekdayCard: View {
    let repository: TrackedRepository

    var body: some View {
        ChartCard(title: "Busiest Days", subtitle: "Average downloads by weekday", systemImage: "calendar") {
            if let days = WeekdayActivity.compute(repository) {
                let best = days.max { $0.average < $1.average }
                VStack(alignment: .leading, spacing: 8) {
                    Chart(days) { d in
                        BarMark(x: .value("Day", d.symbol), y: .value("Average", d.average))
                            .foregroundStyle(d.weekday == best?.weekday ? Color.accentColor : Color.accentColor.opacity(0.4))
                            .cornerRadius(3)
                    }
                    .chartXScale(domain: days.map(\.symbol))
                    .frame(height: 150)
                    if let best, best.average > 0 {
                        Text("\(best.symbol) is busiest, averaging \(best.average.perDayFormatted) downloads.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            } else {
                Text("Needs a week of daily snapshots. Turn on auto-refresh (every few hours) in Settings and check back in about a week.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 150, alignment: .leading)
            }
        }
    }
}

// MARK: - Release rhythm

struct ReleaseRhythmCard: View {
    let repository: TrackedRepository

    var body: some View {
        let rhythm = ReleaseRhythm(repository: repository)

        ChartCard(title: "Release Rhythm", subtitle: "\(rhythm.releaseCount.formatted()) published releases", systemImage: "metronome") {
            VStack(alignment: .leading, spacing: 14) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 28) { stats(rhythm) }
                    VStack(alignment: .leading, spacing: 10) { stats(rhythm) }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Downloads in each release’s first 7 days").font(.subheadline.weight(.medium))
                    if rhythm.firstWeek.isEmpty {
                        Text("Shown for releases published while ElBee Stats was tracking this repository, once a snapshot exists about a week after release.")
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Chart(rhythm.firstWeek) { week in
                            BarMark(x: .value("Release", week.tag), y: .value("Downloads", week.downloads))
                                .foregroundStyle(week.inProgress ? Color.brandAccent.opacity(0.45) : Color.brandAccent)
                                .annotation(position: .top) {
                                    Text(week.downloads.compactFormatted).font(.caption2).foregroundStyle(.secondary)
                                }
                        }
                        .chartXScale(domain: rhythm.firstWeek.map(\.tag))
                        .frame(height: 150)
                        if rhythm.firstWeek.contains(where: \.inProgress) {
                            Label("Paler bars: under a week old, count so far", systemImage: "clock")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func stats(_ r: ReleaseRhythm) -> some View {
        stat("Since last release", r.daysSinceLast.map(days) ?? "—")
        stat("Typical gap", r.medianGapDays.map(days) ?? "—",
             help: r.averageGapDays.map { "Median gap between releases. Mean: \(days($0))." })
        stat("Last 90 days", "\(r.releasesLast90Days) \(r.releasesLast90Days == 1 ? "release" : "releases")")
        if let gap = r.longestGap {
            stat("Longest gap", days(gap.days), help: "Between \(gap.from) and \(gap.to)")
        }
    }

    private func stat(_ title: String, _ value: String, help: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3.weight(.semibold).monospacedDigit())
        }
        .help(help ?? "")
    }

    private func days(_ value: Double) -> String {
        if value < 1 { return "< 1 day" }
        let n = Int(value.rounded())
        return n == 1 ? "1 day" : "\(n.formatted()) days"
    }
}

// MARK: - Referrers & popular pages

struct TrafficSourcesView: View {
    let referrers: [GHReferrer]
    let paths: [GHPopularPath]

    var body: some View {
        if !referrers.isEmpty || !paths.isEmpty {
            Divider()
            HStack(alignment: .top, spacing: 24) {
                list(title: "Top Referrers", systemImage: "arrow.turn.down.right",
                     rows: referrers.map { ($0.referrer, $0.count, $0.uniques) })
                list(title: "Popular Pages", systemImage: "doc.text.magnifyingglass",
                     rows: paths.map { (Self.shortPath($0.path), $0.count, $0.uniques) })
            }
        }
    }

    private func list(title: String, systemImage: String, rows: [(String, Int, Int)]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(title, systemImage: systemImage).font(.subheadline.weight(.medium))
                Spacer()
                Text("Views · Unique").font(.caption2).foregroundStyle(.secondary)
            }
            if rows.isEmpty {
                Text("None in the last 14 days").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(Array(rows.prefix(10).enumerated()), id: \.offset) { _, row in
                HStack {
                    Text(row.0).lineLimit(1).truncationMode(.middle).help(row.0)
                    Spacer()
                    Text("\(row.1.formatted()) · \(row.2.formatted())")
                        .monospacedDigit().foregroundStyle(.secondary)
                }
                .font(.callout)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// `/owner/repo/releases/tag/v1` → `releases/tag/v1`; the repo root becomes "Repository home".
    static func shortPath(_ path: String) -> String {
        let parts = path.split(separator: "/")
        guard parts.count > 2 else { return "Repository home" }
        return parts.dropFirst(2).joined(separator: "/")
    }
}
