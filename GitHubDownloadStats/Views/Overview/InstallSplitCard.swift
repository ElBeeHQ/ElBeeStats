import Charts
import SwiftUI

/// New installs vs updates: installers (a DMG) against the archives installed copies update from (Sparkle's zip).
struct InstallSplitCard: View {
    let split: InstallSplit
    @State private var chartWidth: CGFloat = 0

    private let installColor = BrandPalette.series[1]   // ink
    private let updateColor = Color.brandAccent         // amber

    var body: some View {
        ChartCard(title: "New Installs vs Updates", subtitle: "Installers against the files installed copies update from",
                  systemImage: "arrow.down.app") {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 24) {
                    figure("New installs", split.installs, recent: split.installs7d, swatch: installColor,
                           help: "Downloads of installers (.dmg, .pkg, .exe, .msi, .AppImage…): people installing for the first time, or reinstalling.")
                    figure("Updates", split.updates, recent: split.updates7d, swatch: updateColor,
                           help: "Downloads of the archives an updater fetches, such as Sparkle’s .zip beside a .dmg, or .nupkg files: installed copies updating themselves.")
                    if split.installs > 0 {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Updates per install").font(.caption).foregroundStyle(.secondary)
                            Text((Double(split.updates) / Double(split.installs)).formatted(.number.precision(.fractionLength(1))))
                                .font(.title3.weight(.semibold).monospacedDigit())
                        }
                        .help("How many updates each new install has led to so far. Higher means people keep the app and keep it current.")
                    }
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
                        .font(.caption).foregroundStyle(.secondary)
                }

                Text("A release counts as having updates when it ships an archive next to an installer for the same platform (for example ElBee Stats’ .zip beside its .dmg). Change a file’s type in the Assets inspector if it’s been judged wrongly.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func figure(_ title: String, _ total: Int, recent: Int?, swatch: Color, help: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                RoundedRectangle(cornerRadius: 2).fill(swatch).frame(width: 9, height: 9)
                Text(title).font(.caption).foregroundStyle(.secondary)
            }
            Text(total.formatted()).font(.title3.weight(.semibold).monospacedDigit())
            if let recent {
                Text("\(recent.signedFormatted) \(split.isPartial ? "since tracking began" : "in 7 days")")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .help(help)
    }
}
