import Charts
import SwiftUI

/// A published release drawn as a dashed vertical line on time-based charts.
struct ReleaseMarker: Identifiable {
    let tag: String
    let date: Date
    let prerelease: Bool
    var id: String { tag + date.description }

    /// Non-draft releases published within `range`, most recent `limit` only (to keep charts readable).
    static func markers(for repository: TrackedRepository, in range: ClosedRange<Date>, limit: Int = 12) -> [ReleaseMarker] {
        repository.releases
            .filter { !$0.draft && $0.publishedAt != nil }
            .map { ReleaseMarker(tag: $0.tagName, date: $0.sortDate, prerelease: $0.prerelease) }
            .filter { range.contains($0.date) }
            .sorted { $0.date > $1.date }
            .prefix(limit)
            .reversed()
    }

    static func range(of dates: [Date], padDays: Int = 0) -> ClosedRange<Date>? {
        guard let first = dates.min(), let last = dates.max() else { return nil }
        let pad = TimeInterval(padDays) * 86_400
        return first.addingTimeInterval(-pad)...last.addingTimeInterval(pad)
    }
}

/// Chart content for release markers. Labels are shown only when there are few enough to fit.
struct ReleaseMarkerContent: ChartContent {
    let markers: [ReleaseMarker]
    var unit: Calendar.Component? = nil
    /// Fixed colours for artwork rendered off-screen (the share card), where appearance-based colours don't resolve.
    var releaseColor: Color? = nil
    var prereleaseColor: Color? = nil

    private func lineStyle(_ m: ReleaseMarker) -> AnyShapeStyle {
        m.prerelease ? AnyShapeStyle((prereleaseColor ?? .secondary).opacity(0.5))
                     : AnyShapeStyle((releaseColor ?? .brandAccentLine).opacity(0.7))
    }

    private func labelStyle(_ m: ReleaseMarker) -> AnyShapeStyle {
        m.prerelease ? AnyShapeStyle(prereleaseColor ?? .secondary) : AnyShapeStyle(releaseColor ?? .brandAccentText)
    }

    var body: some ChartContent {
        ForEach(markers) { marker in
            rule(marker)
                .foregroundStyle(lineStyle(marker))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: marker.prerelease ? [2, 3] : [4, 3]))
                .annotation(position: .top, alignment: .leading, spacing: 2,
                            overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                    if markers.count <= 6 {
                        Text(marker.tag)
                            .font(.caption2)
                            .foregroundStyle(labelStyle(marker))
                            .lineLimit(1)
                    }
                }
        }
    }

    private func rule(_ marker: ReleaseMarker) -> RuleMark {
        if let unit {
            RuleMark(x: .value("Release", marker.date, unit: unit))
        } else {
            RuleMark(x: .value("Release", marker.date))
        }
    }
}
