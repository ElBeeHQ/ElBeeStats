import Foundation

/// A repository's downloads over the range chosen for its page: how many, against the period before, on which
/// versions and on which busiest day. Everything on the page that says "in the last 30 days" comes from here.
struct RangeStats {
    let range: StatsRange
    let now: Date
    let comparison: PeriodComparison
    let busiest: Takeaway.BusiestDay?
    /// Counted downloads of each published release in the range, newest release first.
    let byRelease: [RepositoryMetrics.ReleaseActivity]
    let latestRelease: ReleaseRecord?
    /// Downloads of update-feed files in the range; nil when there are none, or not enough history.
    let updateChecks: Int?
    let hasFiles: Bool

    init(repository: TrackedRepository, range: StatsRange, now: Date = .now) {
        self.range = range
        self.now = now
        let points = RepositoryMetrics.cumulativeSeries(repository)
        comparison = .make(points: points.map { .init(date: $0.date, total: $0.value) }, range: range, now: now)
        let days = RepositoryMetrics.dailyDeltaSeries(repository).filter { day in range.start(now: now).map { day.date >= $0 } ?? true }
        busiest = Self.busiest(days, releases: repository.releases.filter { !$0.draft }.map { ($0.tagName, $0.sortDate) })

        let includeAux = CountingPolicy.includeAuxiliary
        let assets = repository.allAssets
        hasFiles = assets.contains { $0.isCounted(includeAuxiliary: includeAux) }
        let published = repository.releases.filter { !$0.draft }
        latestRelease = RepositoryMetrics.latest(published)

        let snaps = repository.sortedSnapshots
        let window = range.days.map { Double($0) * 86_400 } ?? .greatestFiniteMagnitude
        guard let (base, _) = RepositoryMetrics.baseline(snaps, window: window, now: now) else {
            byRelease = []
            updateChecks = nil
            return
        }
        let baseCounts = base.assetCounts
        func recent(_ asset: AssetRecord) -> Int { max(asset.downloadCount - (baseCounts[asset.assetID] ?? 0), 0) }
        byRelease = published.map { release in
            .init(release: release, recentDownloads: release.assets.filter { $0.isCounted(includeAuxiliary: includeAux) }.reduce(0) { $0 + recent($1) })
        }.sorted { $0.release.sortDate > $1.release.sortDate }
        let feeds = assets.filter { $0.kind == .updateFeed }
        updateChecks = feeds.isEmpty || includeAux ? nil : feeds.reduce(0) { $0 + recent($1) }
    }

    /// "in the last 30 days", or "since 3 December" when history doesn't reach back that far.
    var period: String {
        if range == .all || comparison.isPartial || comparison.startsEarly, let since = comparison.since { return "since \(Takeaway.day(since))" }
        return range.inThePeriod
    }

    /// The page's lead sentence.
    var takeaway: Takeaway {
        guard hasFiles else {
            return Takeaway("There’s nothing to download here yet.",
                            "GitHub counts downloads only for files attached to a release, and this repository has none.", tone: .unknown)
        }
        return .downloads(comparison, busiest: busiest)
    }

    /// Downloads a day over the range.
    var perDay: Double? {
        guard let current = comparison.current, let since = comparison.since else { return nil }
        return Double(max(current, 0)) / max(now.timeIntervalSince(since) / 86_400, 1)
    }

    var newestReleaseDownloads: Int {
        byRelease.first { $0.release.releaseID == latestRelease?.releaseID }?.recentDownloads ?? 0
    }

    var versionsTakeaway: Takeaway? {
        guard let latestRelease, comparison.current != nil else { return nil }
        return .versions(newestTag: latestRelease.tagName, newest: newestReleaseDownloads,
                         total: byRelease.reduce(0) { $0 + $1.recentDownloads }, period: period,
                         ageDays: now.timeIntervalSince(latestRelease.sortDate) / 86_400)
    }

    /// The busiest single day, only when it clearly stands out, with a release that came out then or just before.
    static func busiest(_ days: [RepositoryMetrics.HistoryPoint], releases: [(tag: String, date: Date)],
                        calendar: Calendar = .current) -> Takeaway.BusiestDay? {
        // A figure that covers several days isn't a busy day.
        let single = days.filter { $0.since == nil }
        guard single.count >= 5, let top = single.max(by: { $0.value < $1.value }) else { return nil }
        let average = Double(single.reduce(0) { $0 + $1.value }) / Double(single.count)
        guard top.value >= 10, Double(top.value) >= average * 1.5 else { return nil }
        let release = releases.compactMap { r -> (tag: String, days: Int)? in
            guard let n = calendar.dateComponents([.day], from: calendar.startOfDay(for: r.date), to: top.date).day, (0...2).contains(n) else { return nil }
            return (r.tag, n)
        }.min { $0.days < $1.days }
        return .init(date: top.date, downloads: top.value, release: release?.tag, isReleaseDay: release?.days == 0)
    }
}

extension RepositoryMetrics {
    /// The newest full release, or the newest pre-release when there's no other.
    static func latest(_ published: [ReleaseRecord]) -> ReleaseRecord? {
        published.filter { !$0.prerelease }.max { $0.sortDate < $1.sortDate } ?? published.max { $0.sortDate < $1.sortDate }
    }

    /// The part of `series` from `start` on. Begins at `start` itself with the value it had then, so a line isn't cut short.
    static func clip(_ series: [HistoryPoint], from start: Date?) -> [HistoryPoint] {
        guard let start, let first = series.firstIndex(where: { $0.date >= start }) else {
            // Nothing new since `start`: a flat line at the last value, or nothing at all.
            guard let start, let last = series.last else { return series }
            return [HistoryPoint(date: start, value: last.value)]
        }
        let inside = Array(series[first...])
        guard first > 0, inside[0].date > start else { return inside }
        return [HistoryPoint(date: start, value: series[first - 1].value)] + inside
    }

    /// Stars over time: GitHub's own dates from before tracking began (when loaded), then every saved point.
    static func starSeries(_ repository: TrackedRepository) -> [HistoryPoint] {
        let saved = communitySeries(repository, \.stars)
        let firstSaved = saved.first?.date ?? .distantFuture
        return repository.starHistory.filter { $0.date < firstSaved }.map { HistoryPoint(date: $0.date, value: $0.stars) } + saved
    }
}
