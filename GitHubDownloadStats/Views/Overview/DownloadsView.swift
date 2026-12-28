import SwiftUI

/// Everything about how often files are downloaded: first the chosen range, then all time.
struct DownloadsView: View {
    let repository: TrackedRepository
    let metrics: RepositoryMetrics
    @AppStorage(SettingsKeys.statsRange) private var range = StatsRange.month
    @AppStorage(SettingsKeys.estimateAutomatedDownloads) private var estimateAutomatedDownloads = false

    var body: some View {
        let stats = RangeStats(repository: repository, range: range)
        let split = InstallSplit(repository: repository)

        PageScroll {
            RangePicker()
            RefreshProblem(repository: repository)

            ChartCard(title: "Downloads", systemImage: "arrow.down.circle", takeaway: stats.takeaway,
                      explanation: "Dashed lines are releases. Solid lines are your notes.",
                      table: stats.comparison.current == nil ? nil : { HistoryChart.table(repository, range: range) }, isLead: true) {
                if stats.hasFiles { HistoryChart(repository: repository, range: range) }
            }

            if stats.hasFiles {
                FigureRow(figures: figures(stats))
                TrendCard(repository: repository, metrics: metrics)
                SourcesSection(repository: repository, range: range)

                Text("Since the first release").font(.title2.bold()).padding(.top, Space.l)
                    .accessibilityAddTraits(.isHeader)
                SideBySide {
                    PlatformBreakdownCard(repository: repository, metrics: metrics)
                    WeekdayCard(repository: repository)
                }
                if split.isAvailable { InstallSplitCard(split: split) }
                FigureRow(figures: allTime)
            }
        }
    }

    private func figures(_ stats: RangeStats) -> [FigureRow.Figure] {
        var figures = [
            FigureRow.Figure(title: "New downloads", value: stats.comparison.current?.signedFormatted ?? "—",
                             note: stats.comparison.current == nil ? "Appears after the next refresh" : stats.period.capitalisedFirst,
                             isRise: (stats.comparison.current ?? 0) > 0),
            FigureRow.Figure(title: "A day, on average", value: stats.perDay?.perDayFormatted ?? "—",
                             note: "\(metrics.averagePerDay.perDayFormatted) since the first release"),
            FigureRow.Figure(title: "All downloads", value: metrics.totalDownloads.formatted(),
                             note: metrics.firstAssetDate.map { "Since \($0.formatted(date: .abbreviated, time: .omitted))" } ?? ""),
        ]
        if estimateAutomatedDownloads { figures.append(peopleFigure) }
        return figures
    }

    /// The counted total less the downloads that look automated (`AutomatedDownloads`). Always labelled an estimate.
    private var peopleFigure: FigureRow.Figure {
        let estimate = repository.automatedDownloadsEstimate()
        let note: String
        if let since = estimate.coveredSince {
            let date = since.formatted(date: .abbreviated, time: .omitted)
            note = estimate.automated > 0 ? "An estimate. \(estimate.automated.formatted()) since \(date) look like bots or scripts."
                : "An estimate. Nothing since \(date) looks like bots or scripts."
        } else {
            note = "An estimate that needs more history."
        }
        return .init(title: "By people, about", value: "≈ \(estimate.people.formatted())", note: note)
    }

    private var allTime: [FigureRow.Figure] {
        var figures = [FigureRow.Figure(title: "Data downloaded (estimate)", value: metrics.totalBandwidth.byteFormatted,
                                        note: "Each file’s downloads × its size")]
        if metrics.updateCheckTotal > 0 && !metrics.includeAuxiliary {
            let recent = metrics.updateCheckDelta7d.map { ", \($0.value.formatted()) of them \($0.isPartial ? "since \(Takeaway.day($0.since))" : "in the last 7 days")" } ?? ""
            figures.append(.init(title: "Apps checking for updates", value: metrics.updateCheckTotal.formatted(),
                                 note: "Times an installed copy looked for a new version\(recent). Not counted as downloads."))
        }
        return figures
    }
}

extension String {
    /// "in the last 30 days" → "In the last 30 days".
    var capitalisedFirst: String { prefix(1).uppercased() + dropFirst() }
}
