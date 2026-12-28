import Charts
import SwiftUI

/// Releases' first 30 days laid over each other from day 0, to see whether launches are growing.
struct LaunchComparisonCard: View {
    let repository: TrackedRepository

    var body: some View {
        let curves = Self.curves(for: repository)
        ChartCard(title: "How each release started", systemImage: "flag", takeaway: Self.takeaway(curves),
                  explanation: curves.count < 2 ? nil : "Downloads in each release’s first 30 days. The newest is the thickest line. Dashed lines start part-way, because the release was out before ElBee Stats was tracking it.",
                  table: curves.count < 2 ? nil : { Self.table(curves) }) {
            if curves.count < 2 {
                EmptySection("This appears once two releases have come out while ElBee Stats was refreshing, so their first days can be compared.")
            } else {
                content(curves)
            }
        }
    }

    /// The newest release against the one before it, at the newest one's age.
    static func takeaway(_ curves: [LaunchCurve]) -> Takeaway? {
        guard let newest = curves.last, let previous = curves.dropLast().last, let latest = newest.points.last, latest.day >= 1,
              let before = previous.downloads(byDay: latest.day) else { return nil }
        return .launch(newest: newest.tagName, downloads: latest.downloads, previous: previous.tagName, previousDownloads: before, days: latest.day)
    }

    private static func table(_ curves: [LaunchCurve]) -> ChartTable {
        ChartTable(columns: ["Release", "After 1 day", "After 7 days", "After 30 days"], rows: curves.reversed().map { curve in
            [curve.tagName] + [1.0, 7, 30].map { curve.downloads(byDay: $0)?.formatted() ?? "—" }
        })
    }

    @ViewBuilder
    private func content(_ curves: [LaunchCurve]) -> some View {
        let names = curves.map(\.tagName)
        Group {
            Chart(curves) { curve in
                ForEach(curve.points) { p in
                    LineMark(x: .value("Days since release", p.day), y: .value("Downloads", p.downloads),
                             series: .value("Release", curve.tagName))
                        .foregroundStyle(by: .value("Release", curve.tagName))
                        .lineStyle(StrokeStyle(lineWidth: curve.id == curves.last?.id ? 3 : 1.5,
                                               dash: curve.fromLaunch ? [] : [4, 3]))
                        .interpolationMethod(.monotone)
                }
            }
            .chartForegroundStyleScale(domain: names, range: BrandPalette.colors(for: names.reversed()).reversed())
            .chartXScale(domain: 0...30)
            .chartXAxis { AxisMarks(values: [0, 7, 14, 21, 30]) { v in
                AxisGridLine(); AxisValueLabel { if let d = v.as(Int.self) { Text(d == 0 ? "Release" : "Day \(d)") } }
            } }
            .chartYAxis { AxisMarks { v in AxisGridLine(); AxisValueLabel { if let n = v.as(Int.self) { Text(n.compactFormatted) } } } }
            .frame(height: 220)
        }
    }

    static func curves(for repository: TrackedRepository) -> [LaunchCurve] {
        let includeAux = CountingPolicy.includeAuxiliary
        let releases = repository.releases.filter { !$0.draft && !$0.prerelease }.map { release in
            LaunchCurve.ReleaseInput(tagName: release.tagName, publishedAt: release.sortDate,
                                     assetIDs: Set(release.assets.filter { $0.isCounted(includeAuxiliary: includeAux) }.map(\.assetID)))
        }
        let snapshots = repository.snapshots.map { LaunchCurve.SnapshotInput(date: $0.timestamp, counts: $0.assetCounts) }
        return LaunchCurve.curves(releases: releases, snapshots: snapshots)
    }
}
