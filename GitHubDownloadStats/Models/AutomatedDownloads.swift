import Foundation

/// Flags downloads that look automated (bots, CI jobs, mirrors re-fetching files) from the gaps between snapshots,
/// and gives an "estimated people" figure: the counted total less what was flagged. It's an estimate shown beside
/// the raw total, never in place of it. Only the time covered by snapshots can be looked at.
///
/// Each gap between two snapshots is checked against three rules, and the largest one that applies is taken
/// (they never add up within one gap):
/// 1. **Rate burst:** far more downloads than the repository's usual rate, away from a release's first days.
/// 2. **Single asset right after a release:** one file of a new release jumps far above all its siblings.
///    Update archives (the zip an updater fetches) are left out, since installed copies really do rush them.
/// 3. **Same jump everywhere:** most files, across releases, rose by exactly the same number, the way a
///    mirror or crawler fetches everything.
nonisolated enum AutomatedDownloads {
    struct Asset: Equatable, Sendable {
        var id: Int
        var release: Int
        var releasePublishedAt: Date?
        /// Fetched by updaters (`InstallRole.update`), so a rush after a release is expected.
        var isUpdateArchive = false
    }

    /// A snapshot: each asset's cumulative download count at a moment.
    struct Point: Equatable, Sendable {
        var timestamp: Date
        var counts: [Int: Int]
    }

    enum Reason: String, Sendable {
        case rateBurst, singleAssetAfterRelease, sameJumpEverywhere

        var title: String {
            switch self {
            case .rateBurst: "Far above the usual rate"
            case .singleAssetAfterRelease: "One file spiked after a release"
            case .sameJumpEverywhere: "Every file rose by the same amount"
            }
        }
    }

    struct Burst: Equatable, Sendable {
        var start: Date
        var end: Date
        /// Counted downloads in the gap.
        var downloads: Int
        /// The part of them that looks automated.
        var automated: Int
        var reason: Reason
    }

    struct Estimate: Equatable, Sendable {
        var total: Int
        var automated: Int
        var bursts: [Burst]
        /// When the snapshots looked at begin (nil with fewer than two).
        var coveredSince: Date?
        var people: Int { max(total - automated, 0) }
    }

    struct Rules: Sendable {
        /// A gap is a burst when it has this many times the usual downloads for its length…
        var burstFactor = 5.0
        /// …and at least this many more than usual.
        var minimumExcess = 50
        /// Gaps needed (away from releases) before there's a usual rate to compare with.
        var minimumGapsForRate = 4
        /// How long after a release its launch rush counts as real.
        var releaseWindow: TimeInterval = 48 * 3_600
        /// A new release's file is a spike when it has this many times its busiest sibling…
        var singleAssetFactor = 10.0
        /// …and at least this many downloads in the gap.
        var singleAssetMinimum = 100
        /// "Same jump everywhere" needs at least this many files…
        var sameJumpMinimumAssets = 4
        /// …making up at least this share of the files that existed at the time.
        var sameJumpShare = 0.6
    }

    static func estimate(points: [Point], assets: [Asset], total: Int, rules: Rules = .init()) -> Estimate {
        let byID = Dictionary(assets.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let sorted = points.sorted { $0.timestamp < $1.timestamp }
        let releaseDates = Set(assets.compactMap(\.releasePublishedAt))

        struct Gap {
            var start: Date, end: Date
            var deltas: [Int: Int]          // counted assets present at both ends
            var downloads: Int
            var hours: Double { end.timeIntervalSince(start) / 3_600 }
        }
        var gaps: [Gap] = []
        for (a, b) in zip(sorted, sorted.dropFirst()) where b.timestamp > a.timestamp {
            var deltas: [Int: Int] = [:]
            for (id, count) in b.counts where byID[id] != nil {
                guard let old = a.counts[id] else { continue }
                deltas[id] = max(count - old, 0)
            }
            gaps.append(Gap(start: a.timestamp, end: b.timestamp, deltas: deltas, downloads: deltas.values.reduce(0, +)))
        }

        func nearRelease(_ gap: Gap) -> Bool {
            releaseDates.contains { gap.end > $0 && gap.start < $0.addingTimeInterval(rules.releaseWindow) }
        }

        // The usual rate: the median downloads per hour over gaps away from release launches.
        let quietRates = gaps.filter { !nearRelease($0) && $0.hours > 0 }.map { Double($0.downloads) / $0.hours }.sorted()
        let usualRate: Double? = quietRates.count >= rules.minimumGapsForRate ? median(quietRates) : nil

        var bursts: [Burst] = []
        for gap in gaps where gap.downloads > 0 {
            var candidates: [(Int, Reason)] = []

            if let usualRate, !nearRelease(gap) {
                let expected = usualRate * gap.hours
                let excess = Int((Double(gap.downloads) - expected).rounded())
                if Double(gap.downloads) > rules.burstFactor * max(expected, 1), excess >= rules.minimumExcess {
                    candidates.append((excess, .rateBurst))
                }
            }

            // One file of a release in its launch window, far above its siblings.
            let byRelease = Dictionary(grouping: gap.deltas.keys.compactMap { byID[$0] }.filter { !$0.isUpdateArchive }, by: \.release)
            for (_, files) in byRelease where files.count >= 3 {
                guard let published = files.first?.releasePublishedAt,
                      gap.end > published, gap.start < published.addingTimeInterval(rules.releaseWindow) else { continue }
                let counts = files.map { gap.deltas[$0.id] ?? 0 }.sorted(by: >)
                let top = counts[0], busiestSibling = counts[1]
                if top >= rules.singleAssetMinimum, Double(top) >= rules.singleAssetFactor * Double(max(busiestSibling, 1)) {
                    candidates.append((top - busiestSibling, .singleAssetAfterRelease))
                }
            }

            // The same rise on most files, across more than one release.
            let groups = Dictionary(grouping: gap.deltas.filter { $0.value > 0 }, by: \.value)
            if let (step, members) = groups.max(by: { $0.value.count < $1.value.count }),
               members.count >= rules.sameJumpMinimumAssets,
               Double(members.count) >= rules.sameJumpShare * Double(gap.deltas.count),
               Set(members.compactMap { byID[$0.key]?.release }).count >= 2 {
                candidates.append((step * members.count, .sameJumpEverywhere))
            }

            if let (amount, reason) = candidates.max(by: { $0.0 < $1.0 }), amount > 0 {
                bursts.append(Burst(start: gap.start, end: gap.end, downloads: gap.downloads,
                                    automated: min(amount, gap.downloads), reason: reason))
            }
        }

        let automated = min(bursts.reduce(0) { $0 + $1.automated }, max(total, 0))
        return Estimate(total: total, automated: automated, bursts: bursts,
                        coveredSince: sorted.count >= 2 ? sorted.first?.timestamp : nil)
    }

    private static func median(_ sorted: [Double]) -> Double {
        let n = sorted.count
        return n % 2 == 1 ? sorted[n / 2] : (sorted[n / 2 - 1] + sorted[n / 2]) / 2
    }
}

extension TrackedRepository {
    /// The automated-downloads estimate over this repository's snapshots, for the counted files.
    func automatedDownloadsEstimate(includeAuxiliary: Bool = CountingPolicy.includeAuxiliary) -> AutomatedDownloads.Estimate {
        let counted = allAssets.filter { $0.isCounted(includeAuxiliary: includeAuxiliary) }
        let assets = counted.compactMap { asset -> AutomatedDownloads.Asset? in
            guard let release = asset.release else { return nil }
            return AutomatedDownloads.Asset(id: asset.assetID, release: release.releaseID,
                                            releasePublishedAt: release.sortDate,
                                            isUpdateArchive: asset.installRole == .update)
        }
        let points = sortedSnapshots.map { AutomatedDownloads.Point(timestamp: $0.timestamp, counts: $0.assetCounts) }
        return AutomatedDownloads.estimate(points: points, assets: assets,
                                           total: counted.reduce(0) { $0 + $1.downloadCount })
    }
}
