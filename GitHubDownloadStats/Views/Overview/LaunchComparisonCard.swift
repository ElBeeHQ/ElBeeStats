import Charts
import SwiftUI

/// Releases' first 30 days laid over each other from day 0, to see whether launches are growing.
struct LaunchComparisonCard: View {
    let repository: TrackedRepository

    var body: some View {
        let curves = Self.curves(for: repository)
        ChartCard(title: "Release Launches", subtitle: "Downloads in each release’s first 30 days, from the day it came out",
                  systemImage: "chart.line.uptrend.xyaxis") {
            if curves.count < 2 {
                Text("Appears once two releases have come out while ElBee Stats was refreshing, so their first days can be compared.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            } else {
                content(curves)
            }
        }
    }

    @ViewBuilder
    private func content(_ curves: [LaunchCurve]) -> some View {
        let names = curves.map(\.tagName)
        VStack(alignment: .leading, spacing: 12) {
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

            Grid(alignment: .trailing, horizontalSpacing: 18, verticalSpacing: 4) {
                GridRow {
                    Text("Release").gridColumnAlignment(.leading)
                    Text("Day 1"); Text("Day 7"); Text("Day 30")
                }
                .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                ForEach(curves.reversed()) { curve in
                    GridRow {
                        Text(curve.tagName).gridColumnAlignment(.leading)
                        cell(curve.downloads(byDay: 1)); cell(curve.downloads(byDay: 7)); cell(curve.downloads(byDay: 30))
                    }
                    .font(.callout.monospacedDigit())
                }
            }

            Text("The newest release is drawn thickest. Dashed lines started part-way: tracking began after that release came out.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func cell(_ value: Int?) -> some View {
        Text(value.map { $0.formatted() } ?? "—").foregroundStyle(value == nil ? .tertiary : .primary)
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
