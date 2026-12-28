import Foundation
import Observation
import SwiftData

enum DetailTab: String, CaseIterable, Identifiable {
    /// What happened lately, in one page.
    case overview = "Overview"
    /// Everything about how often files are downloaded.
    case downloads = "Downloads"
    /// Release notes, files and how each release did.
    case releases = "Releases"
    /// Stars, forks, watchers and visitors.
    case audience = "Audience"
    var id: String { rawValue }
}

/// App-wide view model: owns the API client, selection state, and the refresh pipeline
/// that upserts releases/assets and records a historical snapshot on every refresh.
@Observable
final class AppModel {
    let context: ModelContext
    let rateLimit = RateLimitStatus()
    @ObservationIgnored let client: GitHubAPIClient

    var hasToken: Bool
    var selectedRepositoryID: PersistentIdentifier?
    var detailTab: DetailTab = .overview
    var isShowingAddSheet = false
    /// The repository the "Link Homebrew…" sheet is open for (see `AppModel+Sources`).
    var linkSourceTargetID: PersistentIdentifier?
    var refreshingIDs: Set<PersistentIdentifier> = []
    var syncingAccountIDs: Set<PersistentIdentifier> = []
    var loadingStarHistoryIDs: Set<PersistentIdentifier> = []
    /// Why each repository's star history couldn't be loaded, shown in its chart's place.
    var starHistoryErrors: [PersistentIdentifier: String] = [:]
    /// Something the person asked for that couldn't be done and has no place of its own on a page.
    var alert: AppAlert?
    /// Repositories and accounts removed since launch, so each can be brought back (see `AppModel+Removal`).
    @ObservationIgnored var pendingRemovals: [Removal] = []
    /// The last one, while its Undo banner shows.
    var lastRemoval: Removal?
    /// Set to move the keyboard to the sidebar's filter (⌘F).
    var isFilteringSidebar = false
    /// Shown when a bulk refresh stops early to avoid exhausting the API quota.
    var quotaPausedUntil: Date?
    /// What the most recent refresh the person started changed (see `AppModel+RefreshChange`).
    var lastRefreshChange: RefreshChange?

    /// Login of the token's owner (cached; nil = not yet looked up).
    @ObservationIgnored private var authenticatedLogin: String??
    @ObservationIgnored private var pendingAccountLogins: Set<String> = []
    /// Set once the "token rejected" notification has been shown for the current token.
    @ObservationIgnored var didNotifyTokenRejected = false
    @ObservationIgnored var schedulerTask: Task<Void, Never>?
    /// When GitHub last refused traffic for a repository (403: the token has no push access). Traffic for it is
    /// then skipped for `trafficRetryInterval`, or until the token changes or the repository is refreshed on its own.
    @ObservationIgnored var trafficRefusedAt: [PersistentIdentifier: Date] = [:]
    static let trafficRetryInterval: TimeInterval = 24 * 3600
    /// Set by a view that has `openWindow` (menu bar label / main window), used to reopen the main window.
    @ObservationIgnored var openMainWindow: (() -> Void)?
    let notifications = NotificationService()

    init(context: ModelContext) {
        self.context = context
        // Tests never touch the Keychain (avoids access prompts and keeps the real token out of tests).
        let token = AppEnvironment.usesThrowawayState ? nil : KeychainHelper.read()
        self.hasToken = token != nil
        self.client = GitHubAPIClient(rateLimit: rateLimit, token: token)
        notifications.onOpenRepository = { [weak self] fullName in
            if let fullName { self?.openRepository(fullName: fullName) } else { self?.showMainWindow() }
        }
    }

    // MARK: Token

    /// Removes the stored token; requests then use public access.
    func removeToken() throws {
        try KeychainHelper.delete()
        client.token = nil
        hasToken = false
        authenticatedLogin = nil
        trafficRefusedAt = [:]
    }

    /// Checks the token with GitHub and stores it only if GitHub accepts it, so a mistyped or expired
    /// token never replaces a working one. Returns the token owner's login.
    @discardableResult
    func setToken(_ token: String) async throws -> String {
        let trimmed = token.filter { !$0.isWhitespace && !$0.isNewline }
        guard !trimmed.isEmpty else { throw TokenError.empty }
        let probe = GitHubAPIClient(rateLimit: RateLimitStatus(), token: trimmed)
        let login: String
        do {
            login = try await probe.authenticatedUser().login
        } catch GitHubAPIError.unauthorized, GitHubAPIError.tokenRequired {
            throw TokenError.rejected
        }
        try KeychainHelper.save(trimmed)
        client.token = trimmed
        hasToken = true
        trafficRefusedAt = [:]
        didNotifyTokenRejected = false
        authenticatedLogin = .some(login)
        await updateRateLimit()
        return login
    }

    private func isTokenOwner(_ login: String) async -> Bool {
        guard client.isAuthenticated else { return false }
        if authenticatedLogin == nil {
            authenticatedLogin = .some(try? await client.authenticatedUser().login)
        }
        guard let owner = authenticatedLogin ?? nil else { return false }
        return owner.caseInsensitiveCompare(login) == .orderedSame
    }

    /// Requests a refresh will need: releases (+ overview if not supplied) + 4 traffic calls with a token.
    private func requestsPerRefresh(hasOverview: Bool) -> Int {
        (hasOverview ? 1 : 2) + (client.isAuthenticated ? 4 : 0)
    }

    /// False when the known remaining quota can't cover `needed` requests before it resets.
    func hasQuota(for needed: Int) -> Bool {
        guard let remaining = rateLimit.remaining, let reset = rateLimit.reset, reset > .now else { return true }
        if remaining >= needed { return true }
        quotaPausedUntil = reset
        return false
    }

    /// Checks the token and refreshes the quota display. Returns a human-readable status.
    func verifyToken() async -> (message: String, isError: Bool) {
        do {
            let core = try await client.fetchRateLimit()
            if hasToken, !client.isAuthenticated {
                return ("GitHub rejected the stored token, so ElBee Stats is using public access (\(core.remaining.formatted()) of \(core.limit.formatted()) requests remaining). Save a new token.", true)
            }
            if client.isAuthenticated {
                let user = try await client.authenticatedUser()
                return ("Connected as \(user.login), with \(core.remaining.formatted()) of \(core.limit.formatted()) requests remaining.", false)
            }
            return ("Using public access, with \(core.remaining.formatted()) of \(core.limit.formatted()) requests remaining.", false)
        } catch {
            return (error.localizedDescription, true)
        }
    }

    func updateRateLimit() async {
        _ = try? await client.fetchRateLimit()
    }

    // MARK: Repositories

    /// The selection holds either a repository or an account ID. `registeredModel(for:)` force-casts,
    /// so check the entity type first.
    var selectedRepository: TrackedRepository? {
        guard let id = selectedRepositoryID, id.entityName == String(describing: TrackedRepository.self) else { return nil }
        return context.registeredModel(for: id)
    }

    func isRefreshing(_ repo: TrackedRepository) -> Bool {
        refreshingIDs.contains(repo.persistentModelID)
    }

    func addRepository(input: String) async throws -> TrackedRepository {
        guard let ref = RepositoryReference(input) else {
            throw AddRepositoryError.invalidFormat
        }
        let existing = try context.fetch(FetchDescriptor<TrackedRepository>())
        if let dup = existing.first(where: { $0.fullName.caseInsensitiveCompare(ref.fullName) == .orderedSame }) {
            selectedRepositoryID = dup.persistentModelID
            throw AddRepositoryError.duplicate(dup.fullName)
        }

        // Validate before persisting so typos don't leave empty rows behind.
        let info = try await client.repository(owner: ref.owner, name: ref.name)
        let repo = TrackedRepository(owner: info.owner.login, name: info.name)
        context.insert(repo)
        apply(info, to: repo)
        try context.save()
        selectedRepositoryID = repo.persistentModelID
        await refresh(repo, overview: info)
        return repo
    }

    var selectedAccount: TrackedAccount? {
        guard let id = selectedRepositoryID, id.entityName == String(describing: TrackedAccount.self) else { return nil }
        return context.registeredModel(for: id)
    }

    func refreshSelected() async {
        if let repo = selectedRepository { await refresh(repo) }
        else if let account = selectedAccount { await refreshAccount(account) }
    }

    /// Checks an account for new repositories, then refreshes the rest of its repositories.
    func refreshAccount(_ account: TrackedAccount) async {
        quotaPausedUntil = nil
        let result = await syncAccount(account, markNew: true)
        for repo in account.repositories where !result.refreshedIDs.contains(repo.persistentModelID) {
            let overview = result.overviews[repo.fullName.lowercased()]
            guard hasQuota(for: requestsPerRefresh(hasOverview: overview != nil)) else { break }
            await refresh(repo, overview: overview, isRequested: false)
        }
    }

    /// Checks every followed account for new repositories, then refreshes every tracked repository.
    /// Stops early (and sets `quotaPausedUntil`) rather than exhausting the API quota.
    func refreshAll() async {
        quotaPausedUntil = nil
        UserDefaults.standard.set(Date.now, forKey: SettingsKeys.lastAutoRefreshAt)
        var overviews: [String: GHRepository] = [:]
        var alreadyRefreshed: Set<PersistentIdentifier> = []
        for account in fetchAccounts() {
            let result = await syncAccount(account, markNew: true)
            overviews.merge(result.overviews) { a, _ in a }
            alreadyRefreshed.formUnion(result.refreshedIDs)
        }
        let repos = (try? context.fetch(FetchDescriptor<TrackedRepository>(sortBy: [SortDescriptor(\.addedAt)]))) ?? []
        for repo in repos where !alreadyRefreshed.contains(repo.persistentModelID) {
            let overview = overviews[repo.fullName.lowercased()]
            guard hasQuota(for: requestsPerRefresh(hasOverview: overview != nil)) else { break }
            await refresh(repo, overview: overview, isRequested: false)
        }
    }

    // MARK: Followed accounts

    private func fetchAccounts() -> [TrackedAccount] {
        (try? context.fetch(FetchDescriptor<TrackedAccount>(sortBy: [SortDescriptor(\.addedAt)]))) ?? []
    }

    func isSyncing(_ account: TrackedAccount) -> Bool {
        syncingAccountIDs.contains(account.persistentModelID)
    }

    /// Validates the login, starts following it, and adds its repositories in the background.
    func addAccount(login: String, includeForks: Bool) async throws {
        func existing(_ name: String) -> TrackedAccount? {
            fetchAccounts().first { $0.login.caseInsensitiveCompare(name) == .orderedSame }
        }
        let key = login.lowercased()
        if let found = existing(login) { throw AddRepositoryError.duplicateAccount(found.login) }
        guard !pendingAccountLogins.contains(key) else { throw AddRepositoryError.duplicateAccount(login) }
        pendingAccountLogins.insert(key)
        defer { pendingAccountLogins.remove(key) }

        let info = try await client.account(login: login)
        // Re-check after the network round trip in case another add finished meanwhile.
        if let found = existing(info.login) { throw AddRepositoryError.duplicateAccount(found.login) }
        let account = TrackedAccount(login: info.login, accountType: info.type)
        account.displayName = info.name
        account.avatarURL = info.avatarUrl
        account.htmlURL = info.htmlUrl
        account.includeForks = includeForks
        let defaults = UserDefaults.standard
        account.includeArchived = defaults.object(forKey: SettingsKeys.newAccountArchived) as? Bool ?? account.includeArchived
        // Accounts added before 2.0 keep hiding these; the sidebar's filter shows them.
        account.showReposWithoutReleases = defaults.object(forKey: SettingsKeys.newAccountWithoutReleases) as? Bool ?? true
        context.insert(account)
        try context.save()
        Task { await syncAccount(account, markNew: false) }
    }

    struct AccountSyncResult {
        var overviews: [String: GHRepository] = [:]
        var refreshedIDs: Set<PersistentIdentifier> = []
        var newCount = 0
    }

    /// Lists the account's repositories, adds any that aren't tracked yet (refreshing them),
    /// and links already-tracked ones. Returns the listed overviews keyed by lowercased full name,
    /// so callers can refresh without a second `GET /repos/{owner}/{repo}` per repository.
    @discardableResult
    func syncAccount(_ account: TrackedAccount, markNew: Bool) async -> AccountSyncResult {
        let id = account.persistentModelID
        guard !syncingAccountIDs.contains(id) else { return AccountSyncResult() }
        syncingAccountIDs.insert(id)
        defer { syncingAccountIDs.remove(id) }

        var result = AccountSyncResult()
        do {
            let login = account.login
            let ownsToken = await isTokenOwner(login)
            let listed = try await client.ownedRepositories(login: login, isAuthenticatedUser: ownsToken)
            guard account.modelContext != nil, !account.isDeleted else { return result }

            let excluded = Set(account.excludedRepoNames.map { $0.lowercased() })
            let wanted = listed.filter { info in
                (account.includeForks || !(info.fork ?? false))
                    && (account.includeArchived || !(info.archived ?? false))
                    && !excluded.contains(info.name.lowercased())
            }
            result.overviews = Dictionary(listed.map { ($0.fullName.lowercased(), $0) }, uniquingKeysWith: { a, _ in a })

            let tracked = (try? context.fetch(FetchDescriptor<TrackedRepository>())) ?? []
            var byName = Dictionary(tracked.map { ($0.fullName.lowercased(), $0) }, uniquingKeysWith: { a, _ in a })
            var added: [(TrackedRepository, GHRepository)] = []
            for info in wanted {
                if let repo = byName[info.fullName.lowercased()] {
                    if repo.account == nil { repo.account = account }
                    continue
                }
                let repo = TrackedRepository(owner: info.owner.login, name: info.name)
                context.insert(repo)
                repo.account = account
                apply(info, to: repo)
                repo.isNewlyDiscovered = markNew
                byName[info.fullName.lowercased()] = repo
                added.append((repo, info))
            }
            account.lastSyncedAt = .now
            account.lastSyncError = nil
            result.newCount = added.count
            try context.save()
            if markNew { notifyNewRepositories(added.map(\.0), account: account) }

            // Newest-pushed first, so the most active repositories fill in first.
            for (repo, info) in added.sorted(by: { ($0.1.pushedAt ?? .distantPast) > ($1.1.pushedAt ?? .distantPast) }) {
                guard hasQuota(for: requestsPerRefresh(hasOverview: true)) else { break }
                await refresh(repo, overview: info, isRequested: false)
                result.refreshedIDs.insert(repo.persistentModelID)
            }
        } catch {
            guard account.modelContext != nil, !account.isDeleted else { return result }
            account.lastSyncError = error.localizedDescription
            try? context.save()
        }
        return result
    }

    /// Checks accounts whose last check is older than `intervalMinutes` for new repositories.
    func syncAccountsIfDue(intervalMinutes: Int) async {
        let cutoff = Date.now.addingTimeInterval(-Double(intervalMinutes) * 60)
        for account in fetchAccounts() where (account.lastSyncedAt ?? .distantPast) < cutoff {
            await syncAccount(account, markNew: true)
        }
    }

    /// Merges any accounts that share a login (keeps the oldest; moves repositories and exclusions).
    func mergeDuplicateAccounts() {
        let groups = Dictionary(grouping: fetchAccounts()) { $0.login.lowercased() }
        var changed = false
        for (_, group) in groups where group.count > 1 {
            let keeper = group[0]
            for duplicate in group.dropFirst() {
                for repo in duplicate.repositories { repo.account = keeper }
                for name in duplicate.excludedRepoNames where !keeper.excludedRepoNames.contains(name) {
                    keeper.excludedRepoNames.append(name)
                }
                context.delete(duplicate)
                changed = true
            }
        }
        if changed { try? context.save() }
    }

    func syncAllAccounts() async {
        for account in fetchAccounts() { await syncAccount(account, markNew: true) }
    }

    /// Fetches overview, all releases (paginated), and traffic; then records a snapshot. A failure goes into the
    /// repository's `lastError`, which its page and sidebar row show. `isRequested` is true when the person asked for
    /// this one repository, so traffic GitHub refused earlier is asked for again.
    func refresh(_ repo: TrackedRepository, overview: GHRepository? = nil, isRequested: Bool = true) async {
        let id = repo.persistentModelID
        guard !refreshingIDs.contains(id) else { return }
        refreshingIDs.insert(id)
        defer { refreshingIDs.remove(id) }

        let owner = repo.owner, name = repo.name
        do {
            let info: GHRepository
            if let overview { info = overview } else { info = try await client.repository(owner: owner, name: name) }
            let releases = try await client.releases(owner: owner, name: name)
            guard repo.modelContext != nil, !repo.isDeleted else { return }

            let isFirstRefresh = repo.lastRefreshedAt == nil
            apply(info, to: repo)
            let newReleaseTags = apply(releases, to: repo)
            recordSnapshot(for: repo, notify: !isFirstRefresh)
            await refreshTraffic(for: repo, retryRefused: isRequested)
            await refreshLinkedSources(for: repo)

            repo.lastRefreshedAt = .now
            repo.lastError = nil
            repo.consecutiveFailures = 0
            try context.save()
            if !isFirstRefresh {
                notifyNewReleases(newReleaseTags, in: repo)
                checkForSpike(repo)
            }
        } catch {
            guard repo.modelContext != nil, !repo.isDeleted else { return }
            let explained = GitHubAPIError.explaining(error, repository: repo.fullName, isPublic: repo.visibility == "public")
            repo.lastError = explained.localizedDescription
            if case GitHubAPIError.rateLimited = error {
                // Quota exhaustion is temporary; don't count it as a failure.
            } else {
                repo.consecutiveFailures += 1
                notifyFailureIfNeeded(repo, error: explained)
            }
            try? context.save()
        }
        notifyTokenRejectedIfNeeded()
    }

    // MARK: Upserts

    private func apply(_ info: GHRepository, to repo: TrackedRepository) {
        repo.githubID = info.id
        repo.owner = info.owner.login
        repo.name = info.name
        repo.fullName = info.fullName
        repo.repoDescription = info.description
        repo.htmlURL = info.htmlUrl
        repo.ownerAvatarURL = info.owner.avatarUrl
        repo.stargazersCount = info.stargazersCount
        repo.forksCount = info.forksCount
        repo.watchersCount = info.watchersCount
        // Repository lists omit subscribers_count; keep the last known value.
        if let subscribers = info.subscribersCount { repo.subscribersCount = subscribers }
        repo.isFork = info.fork ?? repo.isFork
        repo.isArchived = info.archived ?? repo.isArchived
        repo.openIssuesCount = info.openIssuesCount
        repo.defaultBranch = info.defaultBranch
        repo.pushedAt = info.pushedAt
        repo.licenseName = info.license?.name
        repo.licenseSPDX = info.license?.spdxId
        repo.visibility = info.visibility
    }

    /// Upserts releases; returns the tags of newly seen (non-draft) releases.
    @discardableResult
    private func apply(_ releases: [GHRelease], to repo: TrackedRepository) -> [String] {
        var created: [String] = []
        var existing: [Int: ReleaseRecord] = [:]
        for r in repo.releases { existing[r.releaseID] = r }
        let incomingIDs = Set(releases.map(\.id))

        for stale in repo.releases where !incomingIDs.contains(stale.releaseID) {
            context.delete(stale)
        }

        for gh in releases {
            let record: ReleaseRecord
            if let found = existing[gh.id] {
                record = found
            } else {
                record = ReleaseRecord(releaseID: gh.id, tagName: gh.tagName, targetCommitish: gh.targetCommitish,
                                       createdAt: gh.createdAt, prerelease: gh.prerelease, draft: gh.draft,
                                       htmlURL: gh.htmlUrl)
                context.insert(record)
                record.repository = repo
                if !gh.draft { created.append(gh.tagName) }
            }
            record.tagName = gh.tagName
            record.name = gh.name
            record.targetCommitish = gh.targetCommitish
            record.publishedAt = gh.publishedAt
            record.createdAt = gh.createdAt
            record.prerelease = gh.prerelease
            record.draft = gh.draft
            record.authorLogin = gh.author?.login
            record.authorAvatarURL = gh.author?.avatarUrl
            record.htmlURL = gh.htmlUrl
            record.body = gh.body
            record.reactions = gh.reactions
            apply(gh.assets, to: record)
        }
        return created
    }

    private func apply(_ assets: [GHAsset], to release: ReleaseRecord) {
        var existing: [Int: AssetRecord] = [:]
        for a in release.assets { existing[a.assetID] = a }
        let incomingIDs = Set(assets.map(\.id))
        for stale in release.assets where !incomingIDs.contains(stale.assetID) {
            context.delete(stale)
        }
        for gh in assets {
            let record: AssetRecord
            if let found = existing[gh.id] {
                record = found
            } else {
                record = AssetRecord(assetID: gh.id, name: gh.name, downloadCount: gh.downloadCount, size: gh.size,
                                     contentType: gh.contentType, state: gh.state, createdAt: gh.createdAt,
                                     updatedAt: gh.updatedAt, browserDownloadURL: gh.browserDownloadUrl)
                context.insert(record)
                record.release = release
            }
            record.name = gh.name
            record.label = gh.label
            record.downloadCount = gh.downloadCount
            record.size = gh.size
            record.contentType = gh.contentType
            record.state = gh.state
            record.createdAt = gh.createdAt
            record.updatedAt = gh.updatedAt
            record.browserDownloadURL = gh.browserDownloadUrl
            record.digest = gh.digest
            record.uploaderLogin = gh.uploader?.login
            record.uploaderAvatarURL = gh.uploader?.avatarUrl
            record.uploaderHTMLURL = gh.uploader?.htmlUrl
        }
    }

    private func recordSnapshot(for repo: TrackedRepository, notify: Bool) {
        let assets = repo.releases.filter { !$0.isDeleted }.flatMap(\.assets).filter { !$0.isDeleted }
        let counts = Dictionary(assets.map { ($0.assetID, $0.downloadCount) }, uniquingKeysWith: { a, _ in a })
        let snapshot = Snapshot(timestamp: .now, totalDownloads: Snapshot.rawTotal(counts), assetCounts: counts)
        snapshot.stars = repo.stargazersCount
        snapshot.forks = repo.forksCount
        snapshot.watchers = repo.subscribersCount ?? repo.watchersCount
        snapshot.openIssues = repo.openIssuesCount
        context.insert(snapshot)
        snapshot.repository = repo
        let newTotal = countedTotal(assets)
        if notify { notifyMilestone(repo, from: repo.totalDownloads, to: newTotal) }
        repo.totalDownloads = newTotal
    }

    private func countedTotal(_ assets: [AssetRecord]) -> Int {
        let includeAux = CountingPolicy.includeAuxiliary
        return assets.reduce(0) { $0 + ($1.isCounted(includeAuxiliary: includeAux) ? $1.downloadCount : 0) }
    }

    /// Updates cached sidebar totals after the counting rules change (setting or per-asset override).
    func recomputeCountedTotals() {
        let repos = (try? context.fetch(FetchDescriptor<TrackedRepository>())) ?? []
        for repo in repos {
            let total = countedTotal(repo.allAssets)
            if repo.totalDownloads != total { repo.totalDownloads = total }
        }
        try? context.save()
    }

    // MARK: Star history

    /// Rebuilds the repository's star history from GitHub's dated stargazer list (see `StarHistory`).
    /// Costs one request per page read: all pages up to 2,400 stars, a sample of 24 beyond that.
    func loadStarHistory(for repo: TrackedRepository) async {
        let id = repo.persistentModelID
        guard !loadingStarHistoryIDs.contains(id) else { return }
        loadingStarHistoryIDs.insert(id)
        defer { loadingStarHistoryIDs.remove(id) }

        starHistoryErrors[id] = nil

        let pagesWanted = StarHistory.pagesToFetch(stars: repo.stargazersCount)
        guard hasQuota(for: pagesWanted.count) else {
            starHistoryErrors[id] = "This needs \(pagesWanted.count) requests to GitHub, more than you have left this hour. Try again after the limit resets\(rateLimit.reset.map { " at \($0.formatted(date: .omitted, time: .shortened))" } ?? "")."
            return
        }
        do {
            var pages: [Int: [Date]] = [:]
            for page in pagesWanted {
                pages[page] = try await client.stargazerDates(owner: repo.owner, name: repo.name, page: page)
            }
            guard repo.modelContext != nil, !repo.isDeleted else { return }
            repo.starHistory = StarHistory.points(pages: pages, complete: pagesWanted.last == pagesWanted.count,
                                                  currentStars: repo.stargazersCount, now: .now)
            repo.starHistoryFetchedAt = .now
            try context.save()
        } catch {
            let explained = GitHubAPIError.explaining(error, repository: repo.fullName, isPublic: repo.visibility == "public")
            starHistoryErrors[id] = "The star history couldn’t be loaded. \(explained.localizedDescription)"
        }
    }

    /// `retryRefused`: ask again even if GitHub refused traffic for this repository recently.
    private func refreshTraffic(for repo: TrackedRepository, retryRefused: Bool, now: Date = .now) async {
        guard client.isAuthenticated else {
            repo.trafficStatus = .unauthenticated
            repo.trafficMessage = "Traffic data requires a GitHub Personal Access Token with push access to this repository. Add one in Settings (⌘,)."
            return
        }
        let id = repo.persistentModelID
        if !retryRefused, repo.trafficStatus == .forbidden, let refused = trafficRefusedAt[id],
           now.timeIntervalSince(refused) < Self.trafficRetryInterval {
            return // Keep the message; asking again would only spend requests on another 403.
        }
        trafficRefusedAt[id] = nil
        do {
            let clones = try await client.clones(owner: repo.owner, name: repo.name)
            let views = try await client.views(owner: repo.owner, name: repo.name)
            let newClones = TrafficSeries(count: clones.count, uniques: clones.uniques,
                                          points: clones.clones.map { .init(timestamp: $0.timestamp, count: $0.count, uniques: $0.uniques) })
            let newViews = TrafficSeries(count: views.count, uniques: views.uniques,
                                         points: views.views.map { .init(timestamp: $0.timestamp, count: $0.count, uniques: $0.uniques) })
            repo.clones = repo.clones?.merging(newClones) ?? newClones
            repo.views = repo.views?.merging(newViews) ?? newViews
            // Referrers/paths are optional extras; keep the last good values if these calls fail.
            if let referrers = try? await client.referrers(owner: repo.owner, name: repo.name) { repo.referrers = referrers }
            if let paths = try? await client.popularPaths(owner: repo.owner, name: repo.name) { repo.popularPaths = paths }
            repo.trafficStatus = .available
            repo.trafficMessage = nil
            repo.trafficFetchedAt = .now
        } catch GitHubAPIError.forbidden, GitHubAPIError.notFound, GitHubAPIError.unauthorized, GitHubAPIError.tokenRequired {
            repo.trafficStatus = .forbidden
            trafficRefusedAt[id] = now
            repo.trafficMessage = "Your token doesn’t have push access to \(repo.fullName). GitHub only exposes clone and view traffic to collaborators with push access (classic token: “repo” scope; fine-grained: “Administration: read”)."
        } catch {
            repo.trafficStatus = .error
            repo.trafficMessage = "Traffic unavailable: \(error.localizedDescription)"
        }
    }
}

enum TokenError: LocalizedError {
    case empty
    case rejected

    var errorDescription: String? {
        switch self {
        case .empty: return "Enter a token."
        case .rejected: return "GitHub didn’t accept this token, so it wasn’t saved. Check that it was copied in full and hasn’t expired or been revoked."
        }
    }
}

enum AddRepositoryError: LocalizedError {
    case invalidFormat
    case duplicate(String)
    case duplicateAccount(String)

    var errorDescription: String? {
        switch self {
        case .invalidFormat: return "Enter owner/repo, a username, or a GitHub URL."
        case .duplicate(let name): return "\(name) is already being tracked."
        case .duplicateAccount(let login): return "You’re already following @\(login)."
        }
    }
}
