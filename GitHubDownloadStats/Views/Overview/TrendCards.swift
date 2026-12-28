import Charts
import SwiftUI

// MARK: - Where downloads are heading

struct TrendCard: View {
    let repository: TrackedRepository
    let metrics: RepositoryMetrics

    static func takeaway(_ trend: TrendSummary, now: Date = .now) -> Takeaway {
        .forecast(perDay: trend.ratePerDay, next30Days: trend.projected30Days, milestone: trend.nextMilestone,
                  milestoneDate: trend.milestoneETA, basis: trend.rateBasis, now: now)
    }

    var body: some View {
        let trend = TrendSummary(repository: repository, metrics: metrics)
        ChartCard(title: "Where downloads are heading", systemImage: "chart.line.uptrend.xyaxis", takeaway: Self.takeaway(trend)) {
            if let milestone = trend.nextMilestone {
                VStack(alignment: .leading, spacing: Space.xs) {
                    ProgressView(value: Double(metrics.totalDownloads), total: Double(milestone))
                        .tint(Color.brandAccentLine)
                        .frame(maxWidth: 420)
                        .accessibilityLabel("Progress to \(milestone.formatted()) downloads")
                    Text("\(metrics.totalDownloads.formatted()) of \(milestone.formatted()) downloads")
                        .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
        }
    }
}

// MARK: - Busiest days

struct WeekdayCard: View {
    let repository: TrackedRepository

    var body: some View {
        let days = WeekdayActivity.compute(repository)
        ChartCard(title: "Busiest days", systemImage: "calendar", takeaway: days.flatMap(Self.takeaway),
                  explanation: days == nil ? nil : "Average downloads on each day of the week.",
                  table: days.map { days in { ChartTable(columns: ["Day", "Average", "Days counted"], rows: days.map {
                      [$0.name, $0.average.perDayFormatted, $0.samples.formatted()]
                  }) } }) {
            if let days {
                let best = days.max { $0.average < $1.average }
                Chart(days) { d in
                    BarMark(x: .value("Day", d.symbol), y: .value("Average", d.average))
                        .foregroundStyle(d.weekday == best?.weekday ? Color.accentColor : Color.accentColor.opacity(0.4))
                        .cornerRadius(3)
                }
                .chartXScale(domain: days.map(\.symbol))
                .frame(height: 150)
            } else {
                EmptySection("This needs a week of daily figures. With automatic refreshing on (Settings › Tracking), check back in about a week.")
            }
        }
    }

    static func takeaway(_ days: [WeekdayActivity]) -> Takeaway? {
        let seen = days.filter { $0.samples > 0 }
        guard let best = seen.max(by: { $0.average < $1.average }) else { return nil }
        return .busiestWeekday(name: best.name, average: best.average, typical: seen.reduce(0) { $0 + $1.average } / Double(seen.count))
    }
}

// MARK: - How often you release

struct ReleaseRhythmCard: View {
    let repository: TrackedRepository

    var body: some View {
        let rhythm = ReleaseRhythm(repository: repository)
        ChartCard(title: "How often releases come out", systemImage: "metronome",
                  takeaway: .rhythm(releaseCount: rhythm.releaseCount, typicalGapDays: rhythm.medianGapDays,
                                    daysSinceLast: rhythm.daysSinceLast, last90Days: rhythm.releasesLast90Days),
                  explanation: explanation(rhythm),
                  table: rhythm.firstWeek.isEmpty ? nil : { ChartTable(columns: ["Release", "Came out", "First 7 days"], rows: rhythm.firstWeek.reversed().map {
                      [$0.tag, $0.published.formatted(date: .abbreviated, time: .omitted), $0.downloads.formatted() + ($0.inProgress ? " so far" : "")]
                  }) }) {
            if !rhythm.firstWeek.isEmpty {
                VStack(alignment: .leading, spacing: Space.s) {
                    Text("Downloads in each release’s first 7 days").font(.subheadline.weight(.medium))
                    Chart(rhythm.firstWeek.suffix(16)) { week in
                        BarMark(x: .value("Release", week.tag), y: .value("Downloads", week.downloads))
                            .foregroundStyle(week.inProgress ? Color.brandAccent.opacity(0.45) : Color.brandAccent)
                            .annotation(position: .top) {
                                Text(week.downloads.compactFormatted).font(.caption2).foregroundStyle(.secondary)
                            }
                    }
                    .chartXScale(domain: rhythm.firstWeek.suffix(16).map(\.tag))
                    .frame(height: 150)
                }
            }
        }
    }

    private func explanation(_ r: ReleaseRhythm) -> String? {
        var parts: [String] = []
        if let gap = r.longestGap, r.releaseCount > 2, gap.days >= 1 {
            parts.append("The longest wait was \(Takeaway.count(Int(gap.days.rounded()), "day")), between \(gap.from) and \(gap.to).")
        }
        if r.firstWeek.contains(where: \.inProgress) { parts.append("The paler bar is less than a week old, so it’s still counting.") }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }
}

// MARK: - Referrers & popular pages

struct TrafficSourcesView: View {
    let referrers: [GHReferrer]
    let paths: [GHPopularPath]

    var body: some View {
        if !referrers.isEmpty || !paths.isEmpty {
            HStack(alignment: .top, spacing: 24) {
                list(title: "Where visitors came from", systemImage: "arrow.turn.down.right",
                     rows: referrers.map { ($0.referrer, $0.count, $0.uniques) })
                list(title: "Pages they looked at", systemImage: "doc.text.magnifyingglass",
                     rows: paths.map { (Self.shortPath($0.path), $0.count, $0.uniques) })
            }
        }
    }

    private func list(title: String, systemImage: String, rows: [(String, Int, Int)]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(title, systemImage: systemImage).font(.subheadline.weight(.medium))
                Spacer()
                Text("Visits · People").font(.callout).foregroundStyle(.secondary)
            }
            if rows.isEmpty {
                Text("None in the last 14 days").font(.callout).foregroundStyle(.secondary)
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
