import Foundation
import SwiftData
import SwiftUI

extension AppModel {
    private func figures(_ repos: [TrackedRepository]) -> [(PersistentIdentifier, RefreshChange.RepoFigures)] {
        repos.filter { !$0.isDeleted }.map { repo in
            (repo.persistentModelID,
             RefreshChange.RepoFigures(name: repo.name, fullName: repo.fullName, downloads: repo.totalDownloads, stars: repo.stargazersCount,
                                       forks: repo.forksCount,
                                       releases: repo.releases.filter { !$0.isDeleted && !$0.draft }.count,
                                       refreshedAt: repo.lastRefreshedAt, isNewlyDiscovered: repo.isNewlyDiscovered))
        }
    }

    private func allRepositories() -> [TrackedRepository] {
        (try? context.fetch(FetchDescriptor<TrackedRepository>())) ?? []
    }

    /// Runs `work` and publishes what it changed as `lastRefreshChange` (see `RefreshChange.compare`).
    private func trackingChanges(scope: String, coversSeveral: Bool, repos: () -> [TrackedRepository],
                                 _ work: () async -> Void) async {
        let before = Dictionary(figures(repos()), uniquingKeysWith: { a, _ in a })
        await work()
        if var change = RefreshChange.compare(scope: scope, before: before, after: figures(repos())) {
            change.coversSeveral = coversSeveral
            publish(change)
        }
    }

    /// Shows `change` until the next refresh replaces it or `RefreshChange.shownFor` passes (kept in memory only).
    func publish(_ change: RefreshChange) {
        lastRefreshChange = change
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(change.expiresAt.timeIntervalSinceNow, 0)))
            guard let self, self.lastRefreshChange?.id == change.id else { return }
            withAnimation(.easeOut(duration: 0.6)) { self.lastRefreshChange = nil }
        }
    }

    // MARK: Refreshes started by the person (toolbar, menus, ⌘R, menu bar)

    func userRefresh(_ repo: TrackedRepository) async {
        await trackingChanges(scope: repo.name, coversSeveral: false, repos: { [repo] }) { await refresh(repo) }
    }

    func userRefreshAccount(_ account: TrackedAccount) async {
        await trackingChanges(scope: "@\(account.login)", coversSeveral: true, repos: { account.repositories }) { await refreshAccount(account) }
    }

    func userRefreshAll() async {
        await trackingChanges(scope: "all repositories", coversSeveral: true, repos: allRepositories) { await refreshAll() }
    }

    func userRefreshSelected() async {
        if let repo = selectedRepository { await userRefresh(repo) }
        else if let account = selectedAccount { await userRefreshAccount(account) }
    }
}

extension RefreshChange {
    /// `repo`'s change, unless it has been refreshed again since (see `isSuperseded`), so the sidebar's "+N"
    /// and the Overview's "Since last refresh" always count from the same snapshot.
    func change(for repo: TrackedRepository) -> RepoChange? {
        isSuperseded(lastRefreshedAt: repo.lastRefreshedAt) ? nil : change(for: repo.fullName)
    }

    /// New downloads across `repos` (an account's), counting only the ones still described by this change.
    func newDownloads(in repos: [TrackedRepository]) -> Int? {
        newDownloads(in: repos.filter { !isSuperseded(lastRefreshedAt: $0.lastRefreshedAt) }.map(\.fullName))
    }
}
