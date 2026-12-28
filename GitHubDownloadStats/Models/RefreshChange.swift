import Foundation

/// What changed across a refresh the person started: the difference between each repository's
/// numbers just before the refresh and just after it.
struct RefreshChange: Equatable, Identifiable {
    /// One repository's numbers at a moment, as read before or after a refresh.
    struct RepoFigures: Equatable {
        var name: String
        /// "owner/name": tells apart repositories of the same name. Defaults to `name`.
        var fullName: String?
        var downloads: Int
        var stars: Int
        var forks: Int
        /// Published (non-draft) releases.
        var releases: Int
        var refreshedAt: Date?
        var isNewlyDiscovered = false
    }

    /// What one repository changed.
    struct RepoChange: Equatable, Identifiable {
        var name: String
        var fullName: String
        var downloads = 0
        var stars = 0
        var forks = 0
        var newReleases = 0
        var id: String { fullName }

        var hasChanges: Bool { downloads != 0 || stars != 0 || forks != 0 || newReleases != 0 }
        var parts: [String] {
            RefreshChange.parts(downloads: downloads, stars: stars, forks: forks, newReleases: newReleases, newRepositories: 0)
        }
        var summary: String { parts.joined(separator: " · ") }
    }

    let id = UUID()
    var finishedAt: Date = .now
    /// "elbee-player", "@elbeehq" or "all repositories".
    var scope: String
    var downloads = 0
    var stars = 0
    var forks = 0
    var newReleases = 0
    var newRepositories = 0
    /// Repositories compared (refreshed successfully, present before and after).
    var repositoriesCompared = 0
    /// The refresh covered several repositories (Refresh All or an account), not just one.
    var coversSeveral = false
    /// Each compared repository that changed, most new downloads first.
    var repositories: [RepoChange] = []

    var hasChanges: Bool {
        downloads != 0 || stars != 0 || forks != 0 || newReleases != 0 || newRepositories != 0
    }

    /// Non-zero parts, e.g. ["+128 downloads", "+3 stars", "1 new release"].
    var parts: [String] {
        Self.parts(downloads: downloads, stars: stars, forks: forks, newReleases: newReleases, newRepositories: newRepositories)
    }

    var summary: String { hasChanges ? parts.joined(separator: " · ") : "No change since the last refresh" }

    /// `summary` that wraps only between its parts, so "1 new release" is never split across lines.
    var wrappingSummary: String {
        hasChanges ? parts.map { $0.replacingOccurrences(of: " ", with: "\u{00A0}") }.joined(separator: " · ") : summary
    }

    /// When the per-repository figures stop being shown in the sidebar and menu bar.
    var expiresAt: Date { finishedAt.addingTimeInterval(Self.shownFor) }
    static let shownFor: TimeInterval = 3_600

    /// What `fullName` changed in this refresh, if it changed.
    func change(for fullName: String) -> RepoChange? {
        repositories.first { $0.fullName.caseInsensitiveCompare(fullName) == .orderedSame }
    }

    /// A repository refreshed again after this change (a scheduled refresh, say) has moved on: its own
    /// "since last refresh" now starts from that later snapshot, so this change no longer describes it.
    func isSuperseded(lastRefreshedAt: Date?) -> Bool {
        guard let lastRefreshedAt else { return false }
        return lastRefreshedAt > finishedAt.addingTimeInterval(1)
    }

    /// New downloads across `fullNames` (an account's repositories), nil when none went up.
    func newDownloads(in fullNames: [String]) -> Int? {
        let sum = fullNames.compactMap { change(for: $0)?.downloads }.filter { $0 > 0 }.reduce(0, +)
        return sum > 0 ? sum : nil
    }

    fileprivate static func parts(downloads: Int, stars: Int, forks: Int, newReleases: Int, newRepositories: Int) -> [String] {
        var result: [String] = []
        func counted(_ value: Int, _ singular: String, _ plural: String) -> String {
            "\(value.signedFormatted) \(abs(value) == 1 ? singular : plural)"
        }
        if downloads != 0 { result.append(counted(downloads, "download", "downloads")) }
        if stars != 0 { result.append(counted(stars, "star", "stars")) }
        if forks != 0 { result.append(counted(forks, "fork", "forks")) }
        if newReleases > 0 { result.append("\(newReleases.formatted()) new release\(newReleases == 1 ? "" : "s")") }
        if newRepositories > 0 { result.append("\(newRepositories.formatted()) new repositor\(newRepositories == 1 ? "y" : "ies")") }
        return result
    }

    /// Compares each repository's figures before and after a refresh. Only repositories that were
    /// already tracked and actually refreshed are compared, so a newly added repository's lifetime
    /// downloads don't show up as "new" downloads; it's counted under new repositories instead.
    /// Returns nil when nothing could be compared (every refresh failed, or all were first-ever).
    static func compare<Key: Hashable>(scope: String, finishedAt: Date = .now,
                                       before: [Key: RepoFigures], after: [(Key, RepoFigures)]) -> RefreshChange? {
        var change = RefreshChange(finishedAt: finishedAt, scope: scope)
        for (key, new) in after {
            guard let old = before[key] else {
                if new.refreshedAt != nil || new.isNewlyDiscovered { change.newRepositories += 1 }
                continue
            }
            // Skip repositories whose refresh failed or never ran (e.g. paused for API quota).
            guard let refreshed = new.refreshedAt, refreshed != old.refreshedAt else { continue }
            // A first-ever refresh fills in everything, which isn't "since the last refresh".
            guard old.refreshedAt != nil else { continue }
            change.repositoriesCompared += 1
            let repo = RepoChange(name: new.name, fullName: new.fullName ?? new.name, downloads: new.downloads - old.downloads, stars: new.stars - old.stars,
                                  forks: new.forks - old.forks, newReleases: max(0, new.releases - old.releases))
            change.downloads += repo.downloads
            change.stars += repo.stars
            change.forks += repo.forks
            change.newReleases += repo.newReleases
            if repo.hasChanges { change.repositories.append(repo) }
        }
        change.repositories.sort { ($0.downloads, $1.name) > ($1.downloads, $0.name) }
        guard change.repositoriesCompared > 0 || change.newRepositories > 0 else { return nil }
        return change
    }
}
