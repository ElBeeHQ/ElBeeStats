import Foundation

/// Each release's cumulative downloads by day since it came out, from the snapshots, so launches can be laid over
/// each other from day 0.
nonisolated struct LaunchCurve: Identifiable, Equatable {
    struct Point: Equatable, Identifiable {
        let day: Double
        let downloads: Int
        var id: Double { day }
    }

    let tagName: String
    let publishedAt: Date
    let points: [Point]
    /// False when tracking began after the release came out, so the curve starts part-way.
    let fromLaunch: Bool
    var id: String { tagName }

    /// Downloads reached by `day`, if the snapshots reach that far.
    func downloads(byDay day: Double) -> Int? {
        guard let last = points.last, last.day >= day, let first = points.first, first.day <= day else { return nil }
        guard let after = points.firstIndex(where: { $0.day >= day }) else { return nil }
        let upper = points[after]
        guard after > 0, upper.day > day else { return upper.downloads }
        let lower = points[after - 1]
        let fraction = (day - lower.day) / (upper.day - lower.day)
        return lower.downloads + Int((Double(upper.downloads - lower.downloads) * fraction).rounded())
    }

    struct ReleaseInput {
        let tagName: String
        let publishedAt: Date
        /// Asset IDs counted for this release.
        let assetIDs: Set<Int>
    }

    struct SnapshotInput {
        let date: Date
        let counts: [Int: Int]
    }

    /// Curves for the `limit` most recent releases that have at least two points within `days` of release.
    static func curves(releases: [ReleaseInput], snapshots: [SnapshotInput], days: Double = 30, limit: Int = 6) -> [LaunchCurve] {
        let snaps = snapshots.sorted { $0.date < $1.date }
        let curves: [LaunchCurve] = releases.sorted { $0.publishedAt > $1.publishedAt }.compactMap { release in
            let end = release.publishedAt.addingTimeInterval(days * 86_400)
            let trackedBefore = snaps.contains { $0.date <= release.publishedAt }
            var points: [Point] = trackedBefore ? [Point(day: 0, downloads: 0)] : []
            // A snapshot without any of the release's files was taken before they were seen, not a drop to zero.
            for snap in snaps where snap.date > release.publishedAt && snap.date <= end
                && release.assetIDs.contains(where: { snap.counts[$0] != nil }) {
                let total = release.assetIDs.reduce(0) { $0 + (snap.counts[$1] ?? 0) }
                points.append(Point(day: snap.date.timeIntervalSince(release.publishedAt) / 86_400, downloads: total))
            }
            guard points.count >= 2 else { return nil }
            return LaunchCurve(tagName: release.tagName, publishedAt: release.publishedAt, points: points, fromLaunch: trackedBefore)
        }
        return Array(curves.prefix(limit).reversed())
    }
}
