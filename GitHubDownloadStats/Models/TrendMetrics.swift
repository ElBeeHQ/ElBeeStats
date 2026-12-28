import Foundation

// MARK: - Trends & forecasts

struct TrendSummary {
    struct DailyPoint: Identifiable {
        let date: Date
        let downloads: Int
        let movingAverage: Double
        var id: Date { date }
    }

    /// Current pace in counted downloads per day.
    let ratePerDay: Double
    /// Human-readable description of where `ratePerDay` came from.
    let rateBasis: String
    let projected30Days: Int
    let nextMilestone: Int?
    let milestoneETA: Date?
    let daily: [DailyPoint]

    init(repository: TrackedRepository, metrics: RepositoryMetrics, now: Date = .now) {
        if let window = metrics.delta7d, now.timeIntervalSince(window.since) >= 86_400 {
            let days = now.timeIntervalSince(window.since) / 86_400
            ratePerDay = Double(max(window.value, 0)) / days
            rateBasis = window.isPartial
                ? "going by the downloads since \(Takeaway.day(window.since))"
                : "going by the last 7 days"
        } else {
            ratePerDay = metrics.averagePerDay
            rateBasis = "the average since the first release, until there’s enough history for a recent pace"
        }
        projected30Days = Int((ratePerDay * 30).rounded())

        let total = metrics.totalDownloads
        nextMilestone = Self.milestones.first { $0 > total }
        if let m = nextMilestone, ratePerDay > 0 {
            milestoneETA = now.addingTimeInterval(Double(m - total) / ratePerDay * 86_400)
        } else {
            milestoneETA = nil
        }

        daily = Self.withAverage(RepositoryMetrics.dailyDeltaSeries(repository))
    }

    /// Each day with the average of the week that ends on it.
    static func withAverage(_ series: [RepositoryMetrics.HistoryPoint]) -> [DailyPoint] {
        series.enumerated().map { index, point in
            let windowStart = point.date.addingTimeInterval(-6 * 86_400)
            let window = series[...index].filter { $0.date >= windowStart }
            let average = Double(window.reduce(0) { $0 + $1.value }) / Double(max(window.count, 1))
            return DailyPoint(date: point.date, downloads: point.value, movingAverage: average)
        }
    }

    /// 10, 25, 50, 100, 250, 500, 1k … 1B.
    static let milestones: [Int] = (1...9).flatMap { exp -> [Int] in
        let base = Int(pow(10.0, Double(exp)))
        return [base, base * 5 / 2, base * 5]
    }
}

// MARK: - Release rhythm

struct ReleaseRhythm {
    struct FirstWeek: Identifiable {
        let tag: String
        let published: Date
        let downloads: Int
        /// True when the release is younger than 7 days (count so far).
        let inProgress: Bool
        var id: String { tag }
    }

    let releaseCount: Int
    let averageGapDays: Double?
    let medianGapDays: Double?
    let longestGap: (days: Double, from: String, to: String)?
    let daysSinceLast: Double?
    let releasesLast90Days: Int
    /// Counted downloads in each release's first 7 days, oldest first (only where snapshots cover it).
    let firstWeek: [FirstWeek]

    init(repository: TrackedRepository, now: Date = .now) {
        let published = repository.chronologicalReleases.filter { !$0.draft }
        let stable = published.filter { !$0.prerelease }
        let cadence = stable.count >= 2 ? stable : published
        releaseCount = published.count

        let gaps = zip(cadence.dropFirst(), cadence).map { next, prev in
            (days: next.sortDate.timeIntervalSince(prev.sortDate) / 86_400, from: prev.tagName, to: next.tagName)
        }
        if gaps.isEmpty {
            averageGapDays = nil
            medianGapDays = nil
            longestGap = nil
        } else {
            averageGapDays = gaps.reduce(0) { $0 + $1.days } / Double(gaps.count)
            let sorted = gaps.map(\.days).sorted()
            medianGapDays = sorted.count % 2 == 1 ? sorted[sorted.count / 2]
                : (sorted[sorted.count / 2 - 1] + sorted[sorted.count / 2]) / 2
            longestGap = gaps.max { $0.days < $1.days }
        }
        daysSinceLast = published.last.map { now.timeIntervalSince($0.sortDate) / 86_400 }
        releasesLast90Days = published.filter { now.timeIntervalSince($0.sortDate) <= 90 * 86_400 }.count

        // First-week downloads from the snapshot closest to publish + 7 days.
        let includeAux = CountingPolicy.includeAuxiliary
        let snaps = repository.sortedSnapshots
        var decoded: [ObjectIdentifier: [Int: Int]] = [:]
        func counts(_ s: Snapshot) -> [Int: Int] {
            if let c = decoded[ObjectIdentifier(s)] { return c }
            let c = s.assetCounts
            decoded[ObjectIdentifier(s)] = c
            return c
        }
        var weeks: [FirstWeek] = []
        for release in published {
            let start = release.sortDate
            let target = start.addingTimeInterval(7 * 86_400)
            let snapshot: Snapshot?
            let inProgress = now < target
            if inProgress {
                snapshot = snaps.last.flatMap { $0.timestamp > start ? $0 : nil }
            } else {
                snapshot = snaps
                    .filter { abs($0.timestamp.timeIntervalSince(target)) <= 1.5 * 86_400 }
                    .min { abs($0.timestamp.timeIntervalSince(target)) < abs($1.timestamp.timeIntervalSince(target)) }
            }
            guard let snapshot else { continue }
            let c = counts(snapshot)
            let downloads = release.assets.filter { $0.isCounted(includeAuxiliary: includeAux) }
                .reduce(0) { $0 + (c[$1.assetID] ?? 0) }
            weeks.append(FirstWeek(tag: release.tagName, published: start, downloads: downloads, inProgress: inProgress))
        }
        firstWeek = weeks
    }
}

// MARK: - Busiest days of the week

struct WeekdayActivity: Identifiable {
    let weekday: Int
    let symbol: String
    let name: String
    let average: Double
    let samples: Int
    var id: Int { weekday }

    /// Average counted downloads per weekday, from consecutive-day snapshot pairs only.
    /// Returns nil until at least 7 such days have been observed.
    static func compute(_ repository: TrackedRepository, calendar: Calendar = .current) -> [WeekdayActivity]? {
        let points = RepositoryMetrics.cumulativeSeries(repository)
        var lastPerDay: [Date: Int] = [:]
        for p in points { lastPerDay[calendar.startOfDay(for: p.date)] = p.value }
        let days = lastPerDay.keys.sorted()

        var sums: [Int: (total: Int, count: Int)] = [:]
        for (prev, day) in zip(days, days.dropFirst()) {
            guard calendar.dateComponents([.day], from: prev, to: day).day == 1 else { continue }
            let weekday = calendar.component(.weekday, from: day)
            let delta = (lastPerDay[day] ?? 0) - (lastPerDay[prev] ?? 0)
            sums[weekday, default: (0, 0)].total += delta
            sums[weekday, default: (0, 0)].count += 1
        }
        guard sums.values.reduce(0, { $0 + $1.count }) >= 7 else { return nil }

        let symbols = calendar.shortWeekdaySymbols
        return (0..<7).map { offset in
            let weekday = (calendar.firstWeekday - 1 + offset) % 7 + 1
            let entry = sums[weekday]
            return WeekdayActivity(weekday: weekday, symbol: symbols[weekday - 1], name: calendar.weekdaySymbols[weekday - 1],
                                   average: entry.map { Double($0.total) / Double($0.count) } ?? 0,
                                   samples: entry?.count ?? 0)
        }
    }
}

// MARK: - Account dashboard

struct AccountSummary {
    struct RepoStat: Identifiable {
        let repository: TrackedRepository
        let downloads: Int
        let delta7d: Int?
        let perDay: Double
        var id: ObjectIdentifier { ObjectIdentifier(repository) }
    }

    let repos: [RepoStat]
    let totalDownloads: Int
    let delta7d: Int
    let hasDeltaHistory: Bool
    let updateChecks: Int
    let totalBandwidth: Int64
    let reposWithReleases: Int
    /// Combined counted downloads across the account's repositories, one point per day.
    let combinedHistory: [RepositoryMetrics.HistoryPoint]

    init(account: TrackedAccount, now: Date = .now, calendar: Calendar = .current) {
        let repositories = account.repositories.filter(account.isVisible)
        let stats = repositories.map { repo -> RepoStat in
            let m = RepositoryMetrics(repository: repo, now: now)
            return RepoStat(repository: repo, downloads: m.totalDownloads, delta7d: m.delta7d?.value, perDay: m.averagePerDay)
        }
        repos = stats.sorted { $0.downloads > $1.downloads }
        totalDownloads = stats.reduce(0) { $0 + $1.downloads }
        delta7d = stats.reduce(0) { $0 + ($1.delta7d ?? 0) }
        hasDeltaHistory = stats.contains { $0.delta7d != nil }
        updateChecks = repositories.reduce(0) { total, repo in
            total + repo.allAssets.filter { $0.kind == .updateFeed }.reduce(0) { $0 + $1.downloadCount }
        }
        totalBandwidth = repositories.reduce(0) { total, repo in total + repo.allAssets.reduce(0) { $0 + $1.bandwidth } }
        reposWithReleases = repositories.filter { !$0.releases.isEmpty }.count

        // Per repo: last total per day. Forward-fill gaps, and back-fill before a repo's first snapshot
        // so adding a repository later doesn't show up as a sudden jump in downloads.
        var perRepo: [[Date: Int]] = []
        var allDays = Set<Date>()
        for repo in repositories {
            var byDay: [Date: Int] = [:]
            for p in RepositoryMetrics.cumulativeSeries(repo) { byDay[calendar.startOfDay(for: p.date)] = p.value }
            guard !byDay.isEmpty else { continue }
            perRepo.append(byDay)
            allDays.formUnion(byDay.keys)
        }
        let days = allDays.sorted()
        var lastValues = perRepo.map { dict in dict.keys.min().flatMap { dict[$0] } ?? 0 }
        combinedHistory = days.map { day in
            for i in perRepo.indices { if let v = perRepo[i][day] { lastValues[i] = v } }
            return RepositoryMetrics.HistoryPoint(date: day, value: lastValues.reduce(0, +))
        }
    }
}
