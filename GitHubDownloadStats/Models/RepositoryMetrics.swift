import Foundation

/// Derived statistics computed from the stored releases and historical snapshots.
///
/// "Counted" assets are real downloads; update feeds and checksum files are excluded from
/// totals and deltas unless the user enables "Count update & checksum files" in Settings.
struct RepositoryMetrics {
    struct WindowDelta {
        let value: Int
        /// True when no snapshot is old enough to cover the full window.
        let isPartial: Bool
        let since: Date
    }

    struct ReleaseActivity: Identifiable {
        let release: ReleaseRecord
        let recentDownloads: Int
        var id: Int { release.releaseID }
    }

    let includeAuxiliary: Bool
    let totalDownloads: Int
    let totalBandwidth: Int64
    let assetCount: Int
    let latestRelease: ReleaseRecord?
    let averagePerDay: Double
    let firstAssetDate: Date?

    /// Downloads of update-feed/metadata files (a rough proxy for update checks by installed copies).
    let updateCheckTotal: Int
    let updateCheckDelta7d: WindowDelta?
    let checksumTotal: Int

    let deltaSincePrevious: Int?
    let previousRefresh: Date?
    let delta24h: WindowDelta?
    let delta7d: WindowDelta?

    /// Counted downloads per release over the last 7 days (or since tracking began), newest release first.
    let recentByRelease: [ReleaseActivity]
    let recentWindow: WindowDelta?

    private let previousCounts: [Int: Int]?

    var latestReleaseDownloads: Int { latestRelease?.totalDownloads ?? 0 }

    /// Share (0…1) of recent counted downloads that went to the latest release.
    var latestReleaseRecentShare: Double? {
        guard let latestRelease else { return nil }
        let total = recentByRelease.reduce(0) { $0 + $1.recentDownloads }
        guard total > 0 else { return nil }
        let latest = recentByRelease.first { $0.release.releaseID == latestRelease.releaseID }?.recentDownloads ?? 0
        return Double(latest) / Double(total)
    }

    init(repository: TrackedRepository, now: Date = .now) {
        let includeAux = CountingPolicy.includeAuxiliary
        includeAuxiliary = includeAux
        let assets = repository.allAssets
        let counted = assets.filter { $0.isCounted(includeAuxiliary: includeAux) }
        let adjuster = SnapshotAdjuster(excluded: Set(assets.filter { !$0.isCounted(includeAuxiliary: includeAux) }.map(\.assetID)))

        assetCount = counted.count
        totalDownloads = counted.reduce(0) { $0 + $1.downloadCount }
        totalBandwidth = assets.reduce(0) { $0 + $1.bandwidth }
        let updateAssets = assets.filter { $0.kind == .updateFeed }
        updateCheckTotal = updateAssets.reduce(0) { $0 + $1.downloadCount }
        checksumTotal = assets.filter { $0.kind == .checksum }.reduce(0) { $0 + $1.downloadCount }

        let published = repository.releases.filter { !$0.draft }
        latestRelease = Self.latest(published)

        firstAssetDate = counted.map(\.createdAt).min()
        if let first = firstAssetDate {
            let days = max(now.timeIntervalSince(first) / 86_400, 1)
            averagePerDay = Double(totalDownloads) / days
        } else {
            averagePerDay = 0
        }

        let snaps = repository.sortedSnapshots
        if snaps.count >= 2 {
            let prev = snaps[snaps.count - 2]
            previousCounts = prev.assetCounts
            previousRefresh = prev.timestamp
            deltaSincePrevious = adjuster.total(snaps[snaps.count - 1]) - adjuster.total(prev)
        } else {
            previousCounts = nil
            previousRefresh = nil
            deltaSincePrevious = nil
        }

        delta24h = Self.baseline(snaps, window: 86_400, now: now).map { base, partial in
            WindowDelta(value: adjuster.total(snaps[snaps.count - 1]) - adjuster.total(base), isPartial: partial, since: base.timestamp)
        }

        let base7 = Self.baseline(snaps, window: 7 * 86_400, now: now)
        delta7d = base7.map { base, partial in
            WindowDelta(value: adjuster.total(snaps[snaps.count - 1]) - adjuster.total(base), isPartial: partial, since: base.timestamp)
        }

        if let (base, partial) = base7 {
            let baseCounts = base.assetCounts
            func recent(_ a: AssetRecord) -> Int { max(a.downloadCount - (baseCounts[a.assetID] ?? 0), 0) }

            updateCheckDelta7d = updateAssets.isEmpty ? nil
                : WindowDelta(value: updateAssets.reduce(0) { $0 + recent($1) }, isPartial: partial, since: base.timestamp)

            let activity = repository.releases.filter { !$0.draft }.map { release in
                ReleaseActivity(release: release,
                                recentDownloads: release.assets.filter { $0.isCounted(includeAuxiliary: includeAux) }
                                    .reduce(0) { $0 + recent($1) })
            }
            recentByRelease = activity.sorted { $0.release.sortDate > $1.release.sortDate }
            let total = activity.reduce(0) { $0 + $1.recentDownloads }
            recentWindow = WindowDelta(value: total, isPartial: partial, since: base.timestamp)
        } else {
            updateCheckDelta7d = nil
            recentByRelease = []
            recentWindow = nil
        }
    }

    /// Change in an asset's downloads since the previous refresh (nil when there is no previous refresh).
    func deltaSincePrevious(for asset: AssetRecord) -> Int? {
        guard let previousCounts else { return nil }
        return asset.downloadCount - (previousCounts[asset.assetID] ?? 0)
    }

    /// The most recent snapshot at least `window` old, else the first one (flagged partial).
    static func baseline(_ snaps: [Snapshot], window: TimeInterval, now: Date) -> (Snapshot, Bool)? {
        guard let base = SnapshotWindow.baselineIndex(times: snaps.map(\.timestamp), window: window, now: now) else { return nil }
        return (snaps[base.index], base.isPartial)
    }

    // MARK: - History series

    struct HistoryPoint: Identifiable {
        let date: Date
        let value: Int
        /// Set when a day's figure covers more than that day, because nothing was saved on the days before it: the
        /// last day that was.
        var since: Date? = nil
        var id: Date { date }
    }

    private static func adjuster(for repository: TrackedRepository) -> SnapshotAdjuster {
        let includeAux = CountingPolicy.includeAuxiliary
        return SnapshotAdjuster(excluded: Set(repository.allAssets.filter { !$0.isCounted(includeAuxiliary: includeAux) }.map(\.assetID)))
    }

    static func cumulativeSeries(_ repository: TrackedRepository) -> [HistoryPoint] {
        let adjuster = adjuster(for: repository)
        return repository.sortedSnapshots.map { HistoryPoint(date: $0.timestamp, value: adjuster.total($0)) }
    }

    /// Per-day download deltas, using the last snapshot of each calendar day.
    static func dailyDeltaSeries(_ repository: TrackedRepository, calendar: Calendar = .current) -> [HistoryPoint] {
        let adjuster = adjuster(for: repository)
        var lastPerDay: [Date: Int] = [:]
        for snap in repository.sortedSnapshots {
            lastPerDay[calendar.startOfDay(for: snap.timestamp)] = adjuster.total(snap)
        }
        let days = lastPerDay.keys.sorted()
        guard days.count >= 2 else { return [] }
        return zip(days.dropFirst(), days).map { day, prev in
            HistoryPoint(date: day, value: (lastPerDay[day] ?? 0) - (lastPerDay[prev] ?? 0),
                         since: calendar.dateComponents([.day], from: prev, to: day).day == 1 ? nil : prev)
        }
    }

    /// Stars/forks/watchers/issues over time from snapshots that recorded them.
    static func communitySeries(_ repository: TrackedRepository, _ keyPath: KeyPath<Snapshot, Int?>) -> [HistoryPoint] {
        repository.sortedSnapshots.compactMap { snap in
            snap[keyPath: keyPath].map { HistoryPoint(date: snap.timestamp, value: $0) }
        }
    }

    // MARK: - Platform breakdown

    struct PlatformSlice: Identifiable {
        let platform: Platform
        let downloads: Int
        let architectures: [(architecture: Architecture, downloads: Int)]
        var id: String { platform.rawValue }
    }

    /// Downloads by platform and CPU architecture, over `.download`-kind assets only.
    static func platformBreakdown(_ assets: [AssetRecord]) -> [PlatformSlice] {
        var byPlatform: [Platform: [Architecture: Int]] = [:]
        for asset in assets where asset.kind == .download && asset.downloadCount > 0 {
            byPlatform[asset.platform, default: [:]][asset.architecture, default: 0] += asset.downloadCount
        }
        return byPlatform.map { platform, archs in
            PlatformSlice(platform: platform,
                          downloads: archs.values.reduce(0, +),
                          architectures: archs.map { ($0.key, $0.value) }.sorted { $0.downloads > $1.downloads })
        }
        .sorted { $0.downloads > $1.downloads }
    }
}

/// Recomputes a snapshot's total with excluded (non-counted) assets removed, so deltas
/// follow the current counting rules even for snapshots recorded before they changed.
struct SnapshotAdjuster {
    let excluded: Set<Int>

    func total(_ snapshot: Snapshot) -> Int {
        guard !excluded.isEmpty else { return snapshot.totalDownloads }
        let counts = snapshot.assetCounts
        return counts.reduce(0) { $0 + (excluded.contains($1.key) ? 0 : $1.value) }
    }
}

// MARK: - Formatting helpers

extension Int {
    var compactFormatted: String { formatted(.number.notation(.compactName)) }
    var signedFormatted: String { (self >= 0 ? "+" : "") + formatted() }
}

extension Int64 {
    var byteFormatted: String { formatted(.byteCount(style: .file)) }
}

extension Double {
    var perDayFormatted: String { formatted(.number.precision(.fractionLength(self < 10 ? 2 : 1))) }
    var percentFormatted: String { formatted(.percent.precision(.fractionLength(1))) }
}
