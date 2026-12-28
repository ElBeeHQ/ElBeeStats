import AppKit
import Foundation
import SwiftData
import UniformTypeIdentifiers

/// Backs up everything ElBee Stats has saved, and puts it back. GitHub doesn't keep download history, so a lost
/// database can't be downloaded again.
///
/// Restoring only adds: what's here already is never changed or removed, so restoring twice does no harm.
enum BackupService {

    // MARK: Making one

    static func document(of context: ModelContext, now: Date = .now) throws -> BackupDocument {
        let accounts = try context.fetch(FetchDescriptor<TrackedAccount>(sortBy: [SortDescriptor(\.addedAt), SortDescriptor(\.login)]))
        let repositories = try context.fetch(FetchDescriptor<TrackedRepository>(sortBy: [SortDescriptor(\.addedAt), SortDescriptor(\.fullName)]))
        return BackupDocument(createdAt: now, accounts: accounts.map(entry), repositories: repositories.map(entry))
    }

    static func entry(_ a: TrackedAccount) -> BackupDocument.Account {
        .init(login: a.login, displayName: a.displayName, avatarURL: a.avatarURL, htmlURL: a.htmlURL, accountType: a.accountType,
              addedAt: a.addedAt, lastSyncedAt: a.lastSyncedAt, lastSyncError: a.lastSyncError, includeForks: a.includeForks,
              includeArchived: a.includeArchived, showReposWithoutReleases: a.showReposWithoutReleases,
              excludedRepoNames: a.excludedRepoNames)
    }

    static func entry(_ r: TrackedRepository) -> BackupDocument.Repository {
        .init(owner: r.owner, name: r.name, addedAt: r.addedAt, lastRefreshedAt: r.lastRefreshedAt, lastError: r.lastError,
              consecutiveFailures: r.consecutiveFailures, githubID: r.githubID, fullName: r.fullName,
              repoDescription: r.repoDescription, htmlURL: r.htmlURL, ownerAvatarURL: r.ownerAvatarURL,
              stargazersCount: r.stargazersCount, forksCount: r.forksCount, watchersCount: r.watchersCount,
              subscribersCount: r.subscribersCount, openIssuesCount: r.openIssuesCount, defaultBranch: r.defaultBranch,
              pushedAt: r.pushedAt, licenseName: r.licenseName, licenseSPDX: r.licenseSPDX, visibility: r.visibility,
              isFork: r.isFork, isArchived: r.isArchived, account: r.account?.login, isNewlyDiscovered: r.isNewlyDiscovered,
              totalDownloads: r.totalDownloads, trafficStatusRaw: r.trafficStatusRaw, trafficMessage: r.trafficMessage,
              trafficClonesData: r.trafficClonesData, trafficViewsData: r.trafficViewsData,
              trafficReferrersData: r.trafficReferrersData, trafficPathsData: r.trafficPathsData,
              trafficFetchedAt: r.trafficFetchedAt, starHistoryData: r.starHistoryData, starHistoryFetchedAt: r.starHistoryFetchedAt,
              releases: r.releases.sorted { $0.releaseID < $1.releaseID }.map(entry),
              snapshots: r.sortedSnapshots.map(entry),
              notes: r.notes.sorted { ($0.date, $0.createdAt) < ($1.date, $1.createdAt) }.map(entry),
              linkedSources: r.linkedSources.sorted { ($0.addedAt, $0.name) < ($1.addedAt, $1.name) }.map(entry))
    }

    private static func entry(_ r: ReleaseRecord) -> BackupDocument.Release {
        .init(releaseID: r.releaseID, tagName: r.tagName, name: r.name, targetCommitish: r.targetCommitish,
              publishedAt: r.publishedAt, createdAt: r.createdAt, prerelease: r.prerelease, draft: r.draft,
              authorLogin: r.authorLogin, authorAvatarURL: r.authorAvatarURL, htmlURL: r.htmlURL, body: r.body,
              reactionsData: r.reactionsData, assets: r.assets.sorted { $0.assetID < $1.assetID }.map(entry))
    }

    private static func entry(_ a: AssetRecord) -> BackupDocument.Asset {
        .init(assetID: a.assetID, name: a.name, label: a.label, downloadCount: a.downloadCount, size: a.size,
              contentType: a.contentType, state: a.state, createdAt: a.createdAt, updatedAt: a.updatedAt,
              browserDownloadURL: a.browserDownloadURL, digest: a.digest, uploaderLogin: a.uploaderLogin,
              uploaderAvatarURL: a.uploaderAvatarURL, uploaderHTMLURL: a.uploaderHTMLURL, kindOverrideRaw: a.kindOverrideRaw)
    }

    private static func entry(_ s: Snapshot) -> BackupDocument.SnapshotEntry {
        .init(timestamp: s.timestamp, totalDownloads: s.totalDownloads, assetCountsData: s.assetCountsData, stars: s.stars,
              forks: s.forks, watchers: s.watchers, openIssues: s.openIssues, source: s.source)
    }

    private static func entry(_ n: ChartNote) -> BackupDocument.Note { .init(date: n.date, text: n.text, createdAt: n.createdAt) }

    private static func entry(_ s: LinkedSource) -> BackupDocument.Source {
        .init(kindRaw: s.kindRaw, name: s.name, addedAt: s.addedAt, lastFetchedAt: s.lastFetchedAt, lastError: s.lastError,
              countsData: s.countsData, downloadURL: s.downloadURL)
    }

    // MARK: Putting one back

    /// Adds what `document` has and `context` lacks. A repository tracked here keeps its own details and gains the
    /// history and notes it's missing. Saves once, at the end; if that fails, nothing is changed.
    @discardableResult
    static func restore(_ document: BackupDocument, into context: ModelContext) throws -> RestoreSummary {
        var summary = RestoreSummary()
        do {
            var accounts = Dictionary(try context.fetch(FetchDescriptor<TrackedAccount>()).map { ($0.login.lowercased(), $0) },
                                      uniquingKeysWith: { a, _ in a })
            for entry in document.accounts where accounts[entry.login.lowercased()] == nil {
                accounts[entry.login.lowercased()] = insertAccount(entry, into: context)
                summary.accounts += 1
            }

            var repositories = Dictionary(try context.fetch(FetchDescriptor<TrackedRepository>()).map { ($0.fullName.lowercased(), $0) },
                                          uniquingKeysWith: { a, _ in a })
            for entry in document.repositories {
                let account = entry.account.flatMap { accounts[$0.lowercased()] }
                let repository: TrackedRepository
                if let here = repositories[entry.fullName.lowercased()] {
                    repository = here
                    fillIn(here, from: entry)
                } else {
                    repository = insertRepository(entry, into: context)
                    repositories[entry.fullName.lowercased()] = repository
                    summary.repositories += 1
                    // It was removed here earlier; it's wanted again, so account checks mustn't skip it.
                    account?.excludedRepoNames.removeAll { $0.caseInsensitiveCompare(entry.name) == .orderedSame }
                }
                if repository.account == nil { repository.account = account }
                summary.snapshots += addSnapshots(entry.snapshots, to: repository, in: context)
                summary.notes += addNotes(entry.notes, to: repository, in: context)
                addSources(entry.linkedSources, to: repository, in: context)
            }
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
        return summary
    }

    private static func insertAccount(_ e: BackupDocument.Account, into context: ModelContext) -> TrackedAccount {
        let account = TrackedAccount(login: e.login, accountType: e.accountType)
        context.insert(account)
        account.displayName = e.displayName
        account.avatarURL = e.avatarURL
        account.htmlURL = e.htmlURL
        account.addedAt = e.addedAt
        account.lastSyncedAt = e.lastSyncedAt
        account.lastSyncError = e.lastSyncError
        account.includeForks = e.includeForks
        account.includeArchived = e.includeArchived
        account.showReposWithoutReleases = e.showReposWithoutReleases
        account.excludedRepoNames = e.excludedRepoNames
        return account
    }

    private static func insertRepository(_ e: BackupDocument.Repository, into context: ModelContext) -> TrackedRepository {
        let r = TrackedRepository(owner: e.owner, name: e.name)
        context.insert(r)
        r.addedAt = e.addedAt
        r.lastRefreshedAt = e.lastRefreshedAt
        r.lastError = e.lastError
        r.consecutiveFailures = e.consecutiveFailures
        r.githubID = e.githubID
        r.fullName = e.fullName
        r.repoDescription = e.repoDescription
        r.htmlURL = e.htmlURL
        r.ownerAvatarURL = e.ownerAvatarURL
        r.stargazersCount = e.stargazersCount
        r.forksCount = e.forksCount
        r.watchersCount = e.watchersCount
        r.subscribersCount = e.subscribersCount
        r.openIssuesCount = e.openIssuesCount
        r.defaultBranch = e.defaultBranch
        r.pushedAt = e.pushedAt
        r.licenseName = e.licenseName
        r.licenseSPDX = e.licenseSPDX
        r.visibility = e.visibility
        r.isFork = e.isFork
        r.isArchived = e.isArchived
        r.isNewlyDiscovered = e.isNewlyDiscovered
        r.totalDownloads = e.totalDownloads
        r.trafficStatusRaw = e.trafficStatusRaw
        r.trafficMessage = e.trafficMessage
        r.trafficClonesData = e.trafficClonesData
        r.trafficViewsData = e.trafficViewsData
        r.trafficReferrersData = e.trafficReferrersData
        r.trafficPathsData = e.trafficPathsData
        r.trafficFetchedAt = e.trafficFetchedAt
        r.starHistoryData = e.starHistoryData
        r.starHistoryFetchedAt = e.starHistoryFetchedAt
        for release in e.releases {
            let record = ReleaseRecord(releaseID: release.releaseID, tagName: release.tagName, targetCommitish: release.targetCommitish,
                                       createdAt: release.createdAt, prerelease: release.prerelease, draft: release.draft, htmlURL: release.htmlURL)
            context.insert(record)
            record.name = release.name
            record.publishedAt = release.publishedAt
            record.authorLogin = release.authorLogin
            record.authorAvatarURL = release.authorAvatarURL
            record.body = release.body
            record.reactionsData = release.reactionsData
            record.repository = r
            for asset in release.assets {
                let file = AssetRecord(assetID: asset.assetID, name: asset.name, downloadCount: asset.downloadCount, size: asset.size,
                                       contentType: asset.contentType, state: asset.state, createdAt: asset.createdAt,
                                       updatedAt: asset.updatedAt, browserDownloadURL: asset.browserDownloadURL)
                context.insert(file)
                file.label = asset.label
                file.digest = asset.digest
                file.uploaderLogin = asset.uploaderLogin
                file.uploaderAvatarURL = asset.uploaderAvatarURL
                file.uploaderHTMLURL = asset.uploaderHTMLURL
                file.kindOverrideRaw = asset.kindOverrideRaw
                file.release = record
            }
        }
        return r
    }

    /// Things GitHub can't give again, for a repository that's tracked here: older traffic days, the star history and
    /// the person's own file classifications. What's here wins.
    private static func fillIn(_ r: TrackedRepository, from e: BackupDocument.Repository) {
        func series(_ data: Data?) -> TrafficSeries? { data.flatMap { try? JSONDecoder.iso.decode(TrafficSeries.self, from: $0) } }
        /// `here` with the days it's missing, or nil when it has them all, so nothing is written for no change.
        func filled(_ here: TrafficSeries?, from data: Data?) -> TrafficSeries? {
            guard let older = series(data) else { return nil }
            guard let here else { return older }
            let result = here.filling(from: older)
            return result.points.count == here.points.count ? nil : result
        }
        if let views = filled(r.views, from: e.trafficViewsData) { r.views = views }
        if let clones = filled(r.clones, from: e.trafficClonesData) { r.clones = clones }
        if r.starHistoryData == nil {
            r.starHistoryData = e.starHistoryData
            r.starHistoryFetchedAt = e.starHistoryFetchedAt
        }
        let overrides = Dictionary(e.releases.flatMap(\.assets).compactMap { a in a.kindOverrideRaw.map { (a.assetID, $0) } },
                                   uniquingKeysWith: { a, _ in a })
        guard !overrides.isEmpty else { return }
        for asset in r.allAssets where asset.kindOverrideRaw == nil { asset.kindOverrideRaw = overrides[asset.assetID] }
    }

    private static func addSnapshots(_ entries: [BackupDocument.SnapshotEntry], to r: TrackedRepository, in context: ModelContext) -> Int {
        let here = Set(r.snapshots.map(\.timestamp))
        let missing = entries.filter { !here.contains($0.timestamp) }
        for e in missing {
            let snapshot = Snapshot(timestamp: e.timestamp, totalDownloads: e.totalDownloads, assetCounts: [:])
            context.insert(snapshot)
            snapshot.assetCountsData = e.assetCountsData
            snapshot.stars = e.stars
            snapshot.forks = e.forks
            snapshot.watchers = e.watchers
            snapshot.openIssues = e.openIssues
            snapshot.source = e.source
            snapshot.repository = r
        }
        return missing.count
    }

    private static func addNotes(_ entries: [BackupDocument.Note], to r: TrackedRepository, in context: ModelContext) -> Int {
        let missing = entries.filter { e in !r.notes.contains { $0.date == e.date && $0.text == e.text } }
        for e in missing {
            let note = ChartNote(date: e.date, text: e.text)
            context.insert(note)
            note.createdAt = e.createdAt
            note.repository = r
        }
        return missing.count
    }

    private static func addSources(_ entries: [BackupDocument.Source], to r: TrackedRepository, in context: ModelContext) {
        for e in entries where !r.linkedSources.contains(where: { $0.kindRaw == e.kindRaw && $0.name == e.name }) {
            let source = LinkedSource(kind: LinkedSourceKind(rawValue: e.kindRaw) ?? .homebrewCask, name: e.name)
            context.insert(source)
            source.kindRaw = e.kindRaw
            source.addedAt = e.addedAt
            source.lastFetchedAt = e.lastFetchedAt
            source.lastError = e.lastError
            source.countsData = e.countsData
            source.downloadURL = e.downloadURL
            source.repository = r
        }
    }

    // MARK: Files

    /// Asks where to save, then writes a backup. Returns false if cancelled.
    static func save(from context: ModelContext) throws -> Bool {
        let panel = NSSavePanel()
        panel.title = "Back Up ElBee Stats"
        panel.message = "Includes the names of any private repositories you track. Your settings and GitHub token aren’t included."
        panel.allowedContentTypes = [.json]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = "ElBee Stats Backup \(Date.now.formatted(.iso8601.year().month().day())).json"
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        try document(of: context).encoded().write(to: url, options: .atomic)
        return true
    }

    /// Asks for a backup and restores it. Returns nil if cancelled.
    static func chooseAndRestore(into context: ModelContext) throws -> RestoreSummary? {
        let panel = NSOpenPanel()
        panel.title = "Restore a Backup"
        panel.prompt = "Restore"
        panel.message = "Adds what’s missing. Nothing you have now is changed or removed."
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return try restore(BackupDocument.decoded(from: Data(contentsOf: url)), into: context)
    }
}
