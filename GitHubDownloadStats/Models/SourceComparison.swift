import Foundation

/// A rolling window Homebrew reports installs for.
nonisolated enum SourceWindow: Int, CaseIterable, Identifiable, Sendable {
    case days30 = 30, days90 = 90, days365 = 365

    var id: Int { rawValue }
    var days: Int { rawValue }
    /// The key in a source's counts.
    var key: String { "\(rawValue)d" }
    var title: String { "\(rawValue) days" }
    var interval: TimeInterval { TimeInterval(rawValue) * 86_400 }
}

/// Whether a download URL is a release file of `repositoryFullName` on GitHub (`https://github.com/owner/repo/releases/download/…`),
/// in which case GitHub's own download count already includes every install that comes from it.
nonisolated func isIncludedInGitHub(downloadURL: String?, repositoryFullName: String) -> Bool {
    guard let downloadURL, let url = URL(string: downloadURL.trimmingCharacters(in: .whitespaces)),
          url.host()?.lowercased() == "github.com" else { return false }
    let parts = url.pathComponents.filter { $0 != "/" }
    guard parts.count >= 5, parts[2].lowercased() == "releases", parts[3].lowercased() == "download" else { return false }
    return "\(parts[0])/\(parts[1])".lowercased() == repositoryFullName.lowercased()
}

/// Picks the snapshot a window is measured from, shared by `RepositoryMetrics.baseline` and `SourceComparison`.
nonisolated enum SnapshotWindow {
    /// Index of the most recent time at least `window` before `now` (not partial), else the first (partial).
    /// `times` must be oldest first; nil with fewer than two.
    static func baselineIndex(times: [Date], window: TimeInterval, now: Date) -> (index: Int, isPartial: Bool)? {
        guard times.count >= 2 else { return nil }
        let cutoff = now.addingTimeInterval(-window)
        if let index = times.lastIndex(where: { $0 <= cutoff }) { return (index, false) }
        return (0, true)
    }
}

/// GitHub downloads and other sources' installs over the same window, and the two put together.
/// Pure arithmetic over plain values, so it is easy to test.
nonisolated struct SourceComparison: Sendable {
    /// A snapshot's date and counted downloads (see `SnapshotAdjuster`).
    struct Point: Sendable {
        let date: Date
        let total: Int
    }

    struct Input: Sendable {
        let title: String
        let counts: [String: Int]
        let includedInGitHub: Bool
    }

    struct Figure: Sendable, Identifiable {
        let title: String
        /// nil when the source has no figure for this window.
        let installs: Int?
        let includedInGitHub: Bool
        var id: String { title }
    }

    let window: SourceWindow
    /// GitHub downloads in the window; nil until there are two snapshots.
    let githubDownloads: Int?
    /// The snapshots don't reach back the whole window, so the figure covers less.
    let githubIsPartial: Bool
    /// When the GitHub figure starts counting from.
    let githubSince: Date?
    let sources: [Figure]

    /// GitHub plus every source that isn't already in GitHub's count; nil when GitHub's figure isn't known.
    var everyWay: Int? {
        guard let githubDownloads else { return nil }
        return githubDownloads + sources.filter { !$0.includedInGitHub }.reduce(0) { $0 + ($1.installs ?? 0) }
    }

    /// The installs added on top of GitHub's downloads.
    var addedInstalls: Int { sources.filter { !$0.includedInGitHub }.reduce(0) { $0 + ($1.installs ?? 0) } }

    /// `points` oldest first.
    static func make(window: SourceWindow, points: [Point], sources: [Input], now: Date) -> SourceComparison {
        var github: Int?
        var partial = false
        var since: Date?
        if let base = SnapshotWindow.baselineIndex(times: points.map(\.date), window: window.interval, now: now) {
            github = max(points[points.count - 1].total - points[base.index].total, 0)
            partial = base.isPartial
            since = points[base.index].date
        }
        let figures = sources.map {
            Figure(title: $0.title, installs: $0.counts[window.key], includedInGitHub: $0.includedInGitHub)
        }
        return SourceComparison(window: window, githubDownloads: github, githubIsPartial: partial, githubSince: since, sources: figures)
    }
}

extension SourceComparison {
    /// The comparison for a tracked repository, from its snapshots (counted the way the rest of the app counts them).
    static func make(window: SourceWindow, repository: TrackedRepository, now: Date = .now) -> SourceComparison {
        let includeAux = CountingPolicy.includeAuxiliary
        let adjuster = SnapshotAdjuster(excluded: Set(repository.allAssets.filter { !$0.isCounted(includeAuxiliary: includeAux) }.map(\.assetID)))
        let points = repository.sortedSnapshots.map { Point(date: $0.timestamp, total: adjuster.total($0)) }
        let inputs = repository.linkedSources.sorted { $0.addedAt < $1.addedAt }.map {
            Input(title: $0.displayTitle, counts: $0.counts, includedInGitHub: $0.isIncludedInGitHub)
        }
        return make(window: window, points: points, sources: inputs, now: now)
    }
}
