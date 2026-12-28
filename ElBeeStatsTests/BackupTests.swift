import Foundation
import SwiftData
import Testing
@testable import ElBee_Stats

/// Backups, bringing back what was removed, and opening the database.
@Suite("Backup and storage")
@MainActor
struct BackupTests {
    private func emptyStore() throws -> ModelContainer { try StatsStore.open(StatsStore.configuration(inMemory: true)) }

    /// A store where every optional property of every model has a value, so nothing can be lost unnoticed.
    private func fullStore() throws -> ModelContainer {
        let container = try emptyStore()
        let context = container.mainContext
        // Fractions of a second that ISO 8601 text would round away.
        let date = Date(timeIntervalSinceReferenceDate: 788_123_456.123456)

        let account = TrackedAccount(login: "octo-org", accountType: "Organization")
        context.insert(account)
        account.displayName = "Octo"; account.avatarURL = "https://a"; account.htmlURL = "https://h"
        account.addedAt = date; account.lastSyncedAt = date.addingTimeInterval(5); account.lastSyncError = "none"
        account.includeForks = true; account.includeArchived = false; account.showReposWithoutReleases = true
        account.excludedRepoNames = ["old"]

        let repo = TrackedRepository(owner: "octo-org", name: "tool")
        context.insert(repo)
        repo.account = account
        repo.addedAt = date; repo.lastRefreshedAt = date; repo.lastError = "e"; repo.consecutiveFailures = 2; repo.githubID = 7
        repo.repoDescription = "d"; repo.htmlURL = "https://r"; repo.ownerAvatarURL = "https://o"
        repo.stargazersCount = 11; repo.forksCount = 12; repo.watchersCount = 13; repo.subscribersCount = 14; repo.openIssuesCount = 15
        repo.defaultBranch = "main"; repo.pushedAt = date; repo.licenseName = "MIT License"; repo.licenseSPDX = "MIT"; repo.visibility = "private"
        repo.isFork = true; repo.isArchived = true; repo.isNewlyDiscovered = true; repo.totalDownloads = 99
        repo.trafficStatus = .available; repo.trafficMessage = "m"; repo.trafficFetchedAt = date
        repo.views = TrafficSeries(count: 3, uniques: 2, points: [.init(timestamp: Date(timeIntervalSince1970: 1_700_000_000), count: 3, uniques: 2)])
        repo.clones = TrafficSeries(count: 1, uniques: 1, points: [.init(timestamp: Date(timeIntervalSince1970: 1_700_000_000), count: 1, uniques: 1)])
        repo.referrers = [GHReferrer(referrer: "x", count: 1, uniques: 1)]
        repo.popularPaths = [GHPopularPath(path: "/p", title: "t", count: 1, uniques: 1)]
        repo.starHistory = [StarPoint(date: Date(timeIntervalSince1970: 1_700_000_000), stars: 1)]
        repo.starHistoryFetchedAt = date

        let release = ReleaseRecord(releaseID: 5, tagName: "v1", targetCommitish: "main", createdAt: date, prerelease: true, draft: true, htmlURL: "https://rel")
        context.insert(release)
        release.name = "One"; release.publishedAt = date; release.authorLogin = "a"; release.authorAvatarURL = "https://av"; release.body = "notes"
        release.reactionsData = Data("{}".utf8)
        release.repository = repo
        let asset = AssetRecord(assetID: 6, name: "t.dmg", downloadCount: 99, size: 10, contentType: "x", state: "uploaded",
                                createdAt: date, updatedAt: date.addingTimeInterval(1), browserDownloadURL: "https://dl")
        context.insert(asset)
        asset.label = "l"; asset.digest = "sha256:0"; asset.uploaderLogin = "u"; asset.uploaderAvatarURL = "https://ua"
        asset.uploaderHTMLURL = "https://uh"; asset.kindOverride = .checksum
        asset.release = release

        for i in 0..<3 {
            let snapshot = Snapshot(timestamp: date.addingTimeInterval(Double(i) * 3_600.5), totalDownloads: 90 + i, assetCounts: [6: 90 + i])
            context.insert(snapshot)
            snapshot.stars = 1; snapshot.forks = 2; snapshot.watchers = 3; snapshot.openIssues = 4; snapshot.source = Snapshot.importedSource
            snapshot.repository = repo
        }
        let note = ChartNote(date: date, text: "Launch")
        context.insert(note)
        note.createdAt = date.addingTimeInterval(9)
        note.repository = repo
        let source = LinkedSource(kind: .homebrewFormula, name: "tool")
        context.insert(source)
        source.addedAt = date; source.lastFetchedAt = date; source.lastError = "e"; source.counts = ["30d": 4]; source.downloadURL = "https://s"
        source.repository = repo
        try context.save()
        return container
    }

    /// The parts that must match; `createdAt` is when the backup was made.
    private func contents(_ container: ModelContainer) throws -> BackupDocument {
        var document = try BackupService.document(of: container.mainContext)
        document.createdAt = .distantPast
        return document
    }

    @Test func restoresExactly() throws {
        let original = try fullStore()
        let file = try BackupService.document(of: original.mainContext).encoded()
        let copy = try emptyStore()
        let summary = try BackupService.restore(.decoded(from: file), into: copy.mainContext)
        #expect(summary == RestoreSummary(accounts: 1, repositories: 1, snapshots: 3, notes: 1))
        #expect(try contents(copy) == contents(original))
    }

    /// Adding a stored property to a model without adding it to the backup fails here.
    @Test func coversEveryStoredProperty() throws {
        let document = try contents(fullStore())
        let repo = try #require(document.repositories.first)
        let entries: [String: Any] = [
            "TrackedAccount": try #require(document.accounts.first), "TrackedRepository": repo,
            "ReleaseRecord": try #require(repo.releases.first), "AssetRecord": try #require(repo.releases.first?.assets.first),
            "Snapshot": try #require(repo.snapshots.first), "ChartNote": try #require(repo.notes.first),
            "LinkedSource": try #require(repo.linkedSources.first),
        ]
        for entity in StatsStore.schema.entities {
            let mirror = Mirror(reflecting: try #require(entries[entity.name], "\(entity.name) isn’t in the backup"))
            let backedUp = Dictionary(mirror.children.compactMap { child in child.label.map { ($0, child.value) } }, uniquingKeysWith: { a, _ in a })
            for attribute in entity.attributes where !attribute.isTransient {
                let value = try #require(backedUp[attribute.name], "\(entity.name).\(attribute.name) isn’t backed up")
                // The full store sets everything, so a nil here means the value wasn't copied.
                #expect(!"\(value)".hasPrefix("nil"), "\(entity.name).\(attribute.name) is empty")
            }
        }
    }

    @Test func restoringTwiceAddsNothing() throws {
        let store = try fullStore()
        let before = try contents(store)
        let summary = try BackupService.restore(before, into: store.mainContext)
        #expect(summary == RestoreSummary())
        #expect(summary.text == "Everything in this backup is already here.")
        #expect(try contents(store) == before)
    }

    @Test func fillsInWhatsMissingAndKeepsWhatsHere() throws {
        let store = try fullStore()
        let backup = try contents(store)
        let context = store.mainContext
        let repo = try #require(try context.fetch(FetchDescriptor<TrackedRepository>()).first)
        // Since the backup: newer figures, one new point, one older point lost, the note deleted.
        repo.stargazersCount = 500
        context.delete(repo.sortedSnapshots[0])
        let newer = Snapshot(timestamp: .now, totalDownloads: 200, assetCounts: [6: 200])
        context.insert(newer)
        newer.repository = repo
        repo.notes.forEach(context.delete)
        // Two later days of visitors, and the backup's day gone.
        let later = [1, 2].map { TrafficPoint(timestamp: Date(timeIntervalSince1970: 1_700_000_000 + $0 * 86_400), count: 8, uniques: 4) }
        repo.views = TrafficSeries(count: 16, uniques: 8, points: later)
        try context.save()

        let summary = try BackupService.restore(backup, into: context)
        #expect(summary == RestoreSummary(snapshots: 1, notes: 1))
        #expect(repo.stargazersCount == 500)
        #expect(repo.snapshots.count == 4)
        #expect(repo.views?.points.map(\.count) == [3, 8, 8] && repo.views?.count == 16)
        #expect(repo.sortedSnapshots.last?.totalDownloads == 200)
    }

    @Test func refusesOtherFiles() throws {
        #expect(throws: BackupError.notABackup) { try BackupDocument.decoded(from: Data("{}".utf8)) }
        #expect(throws: BackupError.notABackup) { try BackupDocument.decoded(from: Data("not json".utf8)) }
        var newer = try contents(fullStore())
        newer.version = BackupDocument.currentVersion + 1
        #expect(throws: BackupError.newerVersion) { try BackupDocument.decoded(from: newer.encoded()) }
        let cut = Data(#"{"format":"ElBee Stats backup","version":1,"accounts":[]}"#.utf8)
        #expect(throws: BackupError.damaged) { try BackupDocument.decoded(from: cut) }
    }

    // MARK: Undo

    @Test func removingARepositoryCanBeUndone() throws {
        let store = try fullStore()
        let model = AppModel(context: store.mainContext)
        let before = try contents(store)
        let repo = try #require(try store.mainContext.fetch(FetchDescriptor<TrackedRepository>()).first)
        let undo = UndoManager()
        undo.groupsByEvent = false
        undo.beginUndoGrouping()
        model.remove(repo, undoManager: undo)
        undo.endUndoGrouping()
        #expect(try contents(store).repositories.isEmpty)
        #expect(try contents(store).accounts.first?.excludedRepoNames == ["old", "tool"])

        undo.undo()
        #expect(model.lastRemoval == nil && model.pendingRemovals.isEmpty)
        var after = try contents(store)
        // Totals are worked out again from the files, as at every launch.
        after.repositories[0].totalDownloads = before.repositories[0].totalDownloads
        #expect(after == before)
    }

    @Test(arguments: [true, false])
    func removingAnAccountCanBeUndone(keepRepositories: Bool) throws {
        let store = try fullStore()
        let model = AppModel(context: store.mainContext)
        let before = try contents(store)
        let account = try #require(try store.mainContext.fetch(FetchDescriptor<TrackedAccount>()).first)
        model.removeAccount(account, keepRepositories: keepRepositories)
        #expect(try contents(store).repositories.count == (keepRepositories ? 1 : 0))
        let removal = try #require(model.lastRemoval)
        model.undo(removal)
        model.undo(removal) // The banner's button and ⌘Z do the same thing; the second does nothing.
        var after = try contents(store)
        after.repositories[0].totalDownloads = before.repositories[0].totalDownloads
        #expect(after == before)
    }

    // MARK: Opening the database

    private func temporaryStore() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "ElBeeStatsTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appending(path: "default.store")
    }

    /// 1.4 and 1.5 opened the database with this unnamed schema. 2.0 must find everything in it.
    @Test func opensADatabaseFrom15Unchanged() throws {
        let url = try temporaryStore()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let expected = try contents(fullStore())
        do {
            let old = Schema([TrackedAccount.self, TrackedRepository.self, ReleaseRecord.self, AssetRecord.self, Snapshot.self, ChartNote.self, LinkedSource.self])
            let container = try ModelContainer(for: old, configurations: ModelConfiguration(schema: old, url: url))
            try BackupService.restore(expected, into: container.mainContext)
        }
        let opened = try StatsStore.open(StatsStore.configuration(url: url))
        #expect(try contents(opened) == expected)
    }

    /// Updating straight from 1.3, which had no linked sources and didn't record where a snapshot came from.
    @Test func opensADatabaseFrom13() throws {
        let url = try temporaryStore()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let date = Date(timeIntervalSinceReferenceDate: 750_000_000.25)
        do {
            let schema = StoreFrom13.schema
            let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
            let context = container.mainContext
            let account = StoreFrom13.TrackedAccount(login: "octo-org", accountType: "Organization")
            context.insert(account)
            let repo = StoreFrom13.TrackedRepository(owner: "octo-org", name: "tool")
            context.insert(repo)
            repo.account = account
            repo.stargazersCount = 42
            let release = StoreFrom13.ReleaseRecord(releaseID: 5, tagName: "v1", targetCommitish: "main", createdAt: date, prerelease: false, draft: false, htmlURL: "https://r")
            context.insert(release)
            release.repository = repo
            let asset = StoreFrom13.AssetRecord(assetID: 6, name: "t.dmg", downloadCount: 99, size: 10, contentType: "x", state: "uploaded",
                                                createdAt: date, updatedAt: date, browserDownloadURL: "https://dl")
            context.insert(asset)
            asset.release = release
            let snapshot = StoreFrom13.Snapshot(timestamp: date, totalDownloads: 90, assetCounts: [6: 90])
            context.insert(snapshot)
            snapshot.repository = repo
            let note = StoreFrom13.ChartNote(date: date, text: "Launch")
            context.insert(note)
            note.repository = repo
            try context.save()
        }
        let opened = try StatsStore.open(StatsStore.configuration(url: url))
        let repo = try #require(try opened.mainContext.fetch(FetchDescriptor<TrackedRepository>()).first)
        #expect(repo.account?.login == "octo-org" && repo.stargazersCount == 42)
        #expect(repo.releases.first?.assets.first?.downloadCount == 99)
        #expect(repo.snapshots.map(\.timestamp) == [date] && repo.snapshots.first?.assetCounts == [6: 90])
        #expect(repo.snapshots.first?.source == nil && repo.linkedSources.isEmpty)
        #expect(repo.notes.map(\.text) == ["Launch"])
    }

    @Test func usesTheSameFileAsBefore() {
        let old = Schema([TrackedAccount.self, TrackedRepository.self, ReleaseRecord.self, AssetRecord.self, Snapshot.self, ChartNote.self, LinkedSource.self])
        #expect(StatsStore.configuration().url == ModelConfiguration(schema: old, isStoredInMemoryOnly: false).url)
    }

    @Test func anUnreadableDatabaseIsKeptAside() throws {
        let url = try temporaryStore()
        let folder = url.deletingLastPathComponent()
        defer { try? FileManager.default.removeItem(at: folder) }
        let damaged = Data("This isn’t a database, and must survive.".utf8)
        try damaged.write(to: url)
        #expect(throws: (any Error).self) { try StatsStore.open(StatsStore.configuration(url: url)) }
        #expect(try Data(contentsOf: url) == damaged)

        let kept = try StatsStore.setAside(at: url)
        #expect(!FileManager.default.fileExists(atPath: url.path))
        #expect(try Data(contentsOf: kept) == damaged)
        // The next launch starts a new one.
        let fresh = try StatsStore.open(StatsStore.configuration(url: url))
        #expect(try contents(fresh).repositories.isEmpty)
    }
}
