import Charts
import SwiftUI

/// New installs vs updates: installers (a DMG) against the archives installed copies update from (Sparkle's zip).
struct InstallSplitCard: View {
    let split: InstallSplit
    @State private var chartWidth: CGFloat = 0

    private let installColor = BrandPalette.series[1]   // ink
    private let updateColor = Color.brandAccent         // amber

    var body: some View {
        ChartCard(title: "New installs and updates", systemImage: "arrow.down.app", takeaway: .installs(new: split.installs, updates: split.updates),
                  explanation: "Installers, such as a .dmg, count as new installs. The files an installed copy fetches to update itself, such as the .zip beside it, count as updates. If a file is in the wrong group, change it in Releases › All Files.",
                  table: { ChartTable(columns: ["Release", InstallRole.install.title, InstallRole.update.title], rows: split.releases.reversed().map {
                      [$0.tagName, $0.installs.formatted(), $0.updates.formatted()]
                  }) }) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 24) {
                    figure("New installs", split.installs, recent: split.installs7d, swatch: installColor)
                    figure("Updates", split.updates, recent: split.updates7d, swatch: updateColor)
                    Spacer()
                }

                // Like Downloads per Release: labels stay level and whole, so a narrow card shows only the
                // newest releases whose labels fit, and says so.
                let tags = split.releases.map(\.tagName)
                let fit = ReleaseWindow(count: tags.count, plotWidth: chartWidth - ReleaseDownloadsChart.yAxisAllowance,
                                        labelWidth: ReleaseDownloadsChart.widestLabel(tags)).visibleCount
                let rows = Array(split.releases.suffix(fit))
                Chart(rows) { row in
                    BarMark(x: .value("Release", row.tagName), y: .value("Downloads", row.installs))
                        .foregroundStyle(by: .value("Type", InstallRole.install.title))
                    BarMark(x: .value("Release", row.tagName), y: .value("Downloads", row.updates))
                        .foregroundStyle(by: .value("Type", InstallRole.update.title))
                }
                .chartForegroundStyleScale([InstallRole.install.title: installColor, InstallRole.update.title: updateColor])
                .chartXScale(domain: rows.map(\.tagName))
                .chartLegend(.hidden) // the swatches above are the legend
                .chartXAxis {
                    AxisMarks { v in
                        AxisValueLabel {
                            if let tag = v.as(String.self) {
                                Text(tag).font(ReleaseDownloadsChart.labelFont).lineLimit(1).fixedSize()
                            }
                        }
                    }
                }
                .chartYAxis {
                    AxisMarks { v in
                        AxisGridLine()
                        AxisValueLabel { if let n = v.as(Int.self) { Text(n.compactFormatted) } }
                    }
                }
                .frame(height: 180)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { chartWidth = $0 }

                if rows.count < split.releases.count {
                    Text("The newest \(rows.count) of the last \(split.releases.count) releases with updates. Make the window wider to see more.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func figure(_ title: String, _ total: Int, recent: Int?, swatch: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                RoundedRectangle(cornerRadius: 2).fill(swatch).frame(width: 9, height: 9)
                Text(title).font(.callout).foregroundStyle(.secondary)
            }
            Text(total.formatted()).font(.title3.weight(.semibold).monospacedDigit())
            if let recent {
                Text("\(recent.signedFormatted) \(split.isPartial ? "since ElBee Stats started" : "in the last 7 days")")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
