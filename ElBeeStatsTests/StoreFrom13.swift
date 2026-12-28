import Foundation
import SwiftData

/// The database models exactly as 1.3.0 had them, to write a store the way it did (see `BackupTests`). SwiftData names
/// each table after the class, so these match the app's. Never change them.
enum StoreFrom13 {
    static var schema: Schema {
        Schema([TrackedAccount.self, TrackedRepository.self, ReleaseRecord.self, AssetRecord.self, Snapshot.self, ChartNote.self])
    }

    @Model
    final class TrackedRepository {
        var owner: String
        var name: String
        var addedAt: Date
        var lastRefreshedAt: Date?
        var lastError: String?
        var consecutiveFailures: Int = 0

        var githubID: Int?
        var fullName: String
        var repoDescription: String?
        var htmlURL: String?
        var ownerAvatarURL: String?
        var stargazersCount: Int = 0
        var forksCount: Int = 0
        var watchersCount: Int = 0
        var subscribersCount: Int?
        var openIssuesCount: Int = 0
        var defaultBranch: String?
        var pushedAt: Date?
        var licenseName: String?
        var licenseSPDX: String?
        var visibility: String?
        var isFork: Bool = false
        var isArchived: Bool = false

        var account: TrackedAccount?
        var isNewlyDiscovered: Bool = false

        var totalDownloads: Int = 0

        var trafficStatusRaw: String = "unauthenticated"
        var trafficMessage: String?
        var trafficClonesData: Data?
        var trafficViewsData: Data?
        var trafficReferrersData: Data?
        var trafficPathsData: Data?
        var trafficFetchedAt: Date?

        var starHistoryData: Data?
        var starHistoryFetchedAt: Date?

        @Relationship(deleteRule: .cascade, inverse: \ReleaseRecord.repository)
        var releases: [ReleaseRecord] = []

        @Relationship(deleteRule: .cascade, inverse: \Snapshot.repository)
        var snapshots: [Snapshot] = []

        @Relationship(deleteRule: .cascade, inverse: \ChartNote.repository)
        var notes: [ChartNote] = []

        init(owner: String, name: String) {
            self.owner = owner
            self.name = name
            self.fullName = "\(owner)/\(name)"
            self.addedAt = .now
        }
    }

    @Model
    final class TrackedAccount {
        var login: String
        var displayName: String?
        var avatarURL: String?
        var htmlURL: String?
        var accountType: String
        var addedAt: Date
        var lastSyncedAt: Date?
        var lastSyncError: String?

        var includeForks: Bool = false
        var includeArchived: Bool = true
        var showReposWithoutReleases: Bool = false
        var excludedRepoNames: [String] = []

        @Relationship(deleteRule: .nullify, inverse: \TrackedRepository.account)
        var repositories: [TrackedRepository] = []

        init(login: String, accountType: String) {
            self.login = login
            self.accountType = accountType
            self.addedAt = .now
        }
    }

    @Model
    final class ReleaseRecord {
        var releaseID: Int
        var tagName: String
        var name: String?
        var targetCommitish: String
        var publishedAt: Date?
        var createdAt: Date
        var prerelease: Bool
        var draft: Bool
        var authorLogin: String?
        var authorAvatarURL: String?
        var htmlURL: String
        var body: String?
        var reactionsData: Data?

        var repository: TrackedRepository?

        @Relationship(deleteRule: .cascade, inverse: \AssetRecord.release)
        var assets: [AssetRecord] = []

        init(releaseID: Int, tagName: String, targetCommitish: String, createdAt: Date,
             prerelease: Bool, draft: Bool, htmlURL: String) {
            self.releaseID = releaseID
            self.tagName = tagName
            self.targetCommitish = targetCommitish
            self.createdAt = createdAt
            self.prerelease = prerelease
            self.draft = draft
            self.htmlURL = htmlURL
        }
    }

    @Model
    final class AssetRecord {
        var assetID: Int
        var name: String
        var label: String?
        var downloadCount: Int
        var size: Int
        var contentType: String
        var state: String
        var createdAt: Date
        var updatedAt: Date
        var browserDownloadURL: String
        var digest: String?
        var uploaderLogin: String?
        var uploaderAvatarURL: String?
        var uploaderHTMLURL: String?
        var kindOverrideRaw: String?

        var release: ReleaseRecord?

        init(assetID: Int, name: String, downloadCount: Int, size: Int, contentType: String,
             state: String, createdAt: Date, updatedAt: Date, browserDownloadURL: String) {
            self.assetID = assetID
            self.name = name
            self.downloadCount = downloadCount
            self.size = size
            self.contentType = contentType
            self.state = state
            self.createdAt = createdAt
            self.updatedAt = updatedAt
            self.browserDownloadURL = browserDownloadURL
        }
    }

    @Model
    final class ChartNote {
        var date: Date
        var text: String
        var createdAt: Date
        var repository: TrackedRepository?

        init(date: Date, text: String) {
            self.date = date
            self.text = text
            self.createdAt = .now
        }
    }

    @Model
    final class Snapshot {
        var timestamp: Date
        var totalDownloads: Int
        var assetCountsData: Data

        var stars: Int?
        var forks: Int?
        var watchers: Int?
        var openIssues: Int?

        var repository: TrackedRepository?

        init(timestamp: Date, totalDownloads: Int, assetCounts: [Int: Int]) {
            self.timestamp = timestamp
            self.totalDownloads = totalDownloads
            self.assetCountsData = (try? JSONEncoder().encode(assetCounts)) ?? Data()
        }
    }
}
