import Charts
import SwiftUI

/// A fixed-size, self-contained summary card rendered to an image for sharing.
/// Uses the ElBee icon palette (cream, ink, amber) as fixed colours, so it renders the same in light and dark mode.
struct ShareCardView: View {
    let repository: TrackedRepository
    let metrics: RepositoryMetrics

    static let size = CGSize(width: 960, height: 540)

    private let ink = Color.iconAntenna                // #262A3E
    private let muted = Color.hex(0x5A5A63)            // text-3 (Light)
    private let accent = Color.brandAmber              // #FFB020
    private let accentText = Color.hex(0x9A5B00)       // accent-text (Light)
    private let tileFill = Color.white.opacity(0.7)

    var body: some View {
        let history = RepositoryMetrics.cumulativeSeries(repository)
        let markers = ReleaseMarker.range(of: history.map(\.date)).map {
            ReleaseMarker.markers(for: repository, in: $0, limit: 8)
        } ?? []

        VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(repository.fullName).font(.system(size: 34, weight: .bold)).foregroundStyle(ink)
                    if let description = repository.repoDescription, !description.isEmpty {
                        Text(description).font(.system(size: 17)).foregroundStyle(muted).lineLimit(1)
                    }
                }
                Spacer()
                BrandLockup(size: 22, firstWordColor: ink)
            }

            HStack(spacing: 14) {
                tile("Total downloads", metrics.totalDownloads.formatted())
                tile("Last 7 days", metrics.delta7d.map { $0.value.signedFormatted } ?? "—")
                tile("Latest release", metrics.latestRelease.map { "\($0.tagName)" } ?? "—",
                     detail: metrics.latestRelease.map { "\($0.totalDownloads.formatted()) downloads" })
                tile("Per day", metrics.averagePerDay.perDayFormatted, detail: "on average")
            }

            if history.count >= 2 {
                Chart {
                    ForEach(history) { p in
                        AreaMark(x: .value("Time", p.date), y: .value("Downloads", p.value))
                            .foregroundStyle(.linearGradient(colors: [Color.brandHoney.opacity(0.55), Color.brandHoney.opacity(0.05)],
                                                             startPoint: .top, endPoint: .bottom))
                        LineMark(x: .value("Time", p.date), y: .value("Downloads", p.value))
                            .foregroundStyle(Color.brandEmber)
                            .lineStyle(StrokeStyle(lineWidth: 3))
                    }
                    ReleaseMarkerContent(markers: markers, releaseColor: accentText, prereleaseColor: muted)
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .chartYAxis {
                    AxisMarks { v in
                        AxisGridLine().foregroundStyle(muted.opacity(0.2))
                        AxisValueLabel { if let n = v.as(Int.self) { Text(n.compactFormatted).foregroundStyle(muted) } }
                    }
                }
                .chartXAxis {
                    AxisMarks { _ in AxisValueLabel().foregroundStyle(muted) }
                }
            } else {
                ReleaseBarsView(repository: repository, accent: accent, muted: muted)
            }

            HStack {
                Label("Downloads of release assets on GitHub", systemImage: "arrow.down.circle.fill")
                Spacer()
                Text(Date.now.formatted(date: .abbreviated, time: .omitted))
            }
            .font(.system(size: 14))
            .foregroundStyle(muted)
        }
        .padding(36)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(LinearGradient(colors: [.iconCream, .iconCreamDeep], startPoint: .top, endPoint: .bottom))
        .environment(\.colorScheme, .light)
    }

    private func tile(_ title: String, _ value: String, detail: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 14, weight: .medium)).foregroundStyle(muted)
            Text(value).font(.system(size: 28, weight: .semibold).monospacedDigit()).foregroundStyle(ink)
                .lineLimit(1).minimumScaleFactor(0.5)
            Text(detail ?? " ").font(.system(size: 13)).foregroundStyle(muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(tileFill, in: RoundedRectangle(cornerRadius: 12))
    }
}

/// Fallback when there isn't enough snapshot history: downloads of the most recent releases.
private struct ReleaseBarsView: View {
    let repository: TrackedRepository
    let accent: Color
    let muted: Color

    var body: some View {
        let releases = Array(repository.chronologicalReleases.filter { !$0.draft }.suffix(12))
        if releases.isEmpty {
            Spacer()
        } else {
            Chart(releases, id: \.releaseID) { r in
                BarMark(x: .value("Release", r.tagName), y: .value("Downloads", r.totalDownloads))
                    .foregroundStyle(accent.gradient)
            }
            .chartXScale(domain: releases.map(\.tagName))
            .chartXAxis { AxisMarks { _ in AxisValueLabel().foregroundStyle(muted) } }
            .chartYAxis {
                AxisMarks { v in
                    AxisGridLine().foregroundStyle(muted.opacity(0.2))
                    AxisValueLabel { if let n = v.as(Int.self) { Text(n.compactFormatted).foregroundStyle(muted) } }
                }
            }
        }
    }
}
