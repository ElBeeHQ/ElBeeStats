import Foundation

/// Everything ElBee Stats has saved, as plain values: what a backup file holds. Settings and the token aren't in it.
///
/// Every stored property of every model has a place here (`BackupTests.coversEveryStoredProperty` fails if a new one
/// is missed). Dates keep their full precision, so a restored database is the same as the one backed up.
nonisolated struct BackupDocument: Codable, Equatable, Sendable {
    static let formatName = "ElBee Stats backup"
    static let currentVersion = 1

    var format = Self.formatName
    var version = Self.currentVersion
    var createdAt: Date
    var accounts: [Account]
    var repositories: [Repository]

    struct Account: Codable, Equatable, Sendable {
        var login: String
        var displayName: String?
        var avatarURL: String?
        var htmlURL: String?
        var accountType: String
        var addedAt: Date
        var lastSyncedAt: Date?
        var lastSyncError: String?
        var includeForks: Bool
        var includeArchived: Bool
        var showReposWithoutReleases: Bool
        var excludedRepoNames: [String]
    }

    struct Repository: Codable, Equatable, Sendable {
        var owner: String
        var name: String
        var addedAt: Date
        var lastRefreshedAt: Date?
        var lastError: String?
        var consecutiveFailures: Int
        var githubID: Int?
        var fullName: String
        var repoDescription: String?
        var htmlURL: String?
        var ownerAvatarURL: String?
        var stargazersCount: Int
        var forksCount: Int
        var watchersCount: Int
        var subscribersCount: Int?
        var openIssuesCount: Int
        var defaultBranch: String?
        var pushedAt: Date?
        var licenseName: String?
        var licenseSPDX: String?
        var visibility: String?
        var isFork: Bool
        var isArchived: Bool
        /// The followed account it belongs to, by name.
        var account: String?
        var isNewlyDiscovered: Bool
        var totalDownloads: Int
        var trafficStatusRaw: String
        var trafficMessage: String?
        var trafficClonesData: Data?
        var trafficViewsData: Data?
        var trafficReferrersData: Data?
        var trafficPathsData: Data?
        var trafficFetchedAt: Date?
        var starHistoryData: Data?
        var starHistoryFetchedAt: Date?
        var releases: [Release]
        var snapshots: [SnapshotEntry]
        var notes: [Note]
        var linkedSources: [Source]
    }

    struct Release: Codable, Equatable, Sendable {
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
        var assets: [Asset]
    }

    struct Asset: Codable, Equatable, Sendable {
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
    }

    struct SnapshotEntry: Codable, Equatable, Sendable {
        var timestamp: Date
        var totalDownloads: Int
        var assetCountsData: Data
        var stars: Int?
        var forks: Int?
        var watchers: Int?
        var openIssues: Int?
        var source: String?
    }

    struct Note: Codable, Equatable, Sendable {
        var date: Date
        var text: String
        var createdAt: Date
    }

    struct Source: Codable, Equatable, Sendable {
        var kindRaw: String
        var name: String
        var addedAt: Date
        var lastFetchedAt: Date?
        var lastError: String?
        var countsData: Data?
        var downloadURL: String?
    }

    // MARK: File

    /// `Date`s are written as seconds with every digit, not as ISO 8601 text, which would round them.
    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    static func decoded(from data: Data) throws -> BackupDocument {
        struct Header: Decodable { let format: String?; let version: Int? }
        guard let header = try? JSONDecoder().decode(Header.self, from: data), header.format == formatName, let version = header.version else {
            throw BackupError.notABackup
        }
        guard version <= currentVersion else { throw BackupError.newerVersion }
        do { return try JSONDecoder().decode(BackupDocument.self, from: data) } catch { throw BackupError.damaged }
    }
}

nonisolated enum BackupError: LocalizedError, Equatable {
    case notABackup, newerVersion, damaged

    var errorDescription: String? {
        switch self {
        case .notABackup: "This file isn’t an ElBee Stats backup. Nothing was changed."
        case .newerVersion: "This backup was made by a newer version of ElBee Stats. Update the app, then try again. Nothing was changed."
        case .damaged: "This backup is damaged and can’t be read. Nothing was changed."
        }
    }
}

/// What restoring a backup added.
nonisolated struct RestoreSummary: Equatable, Sendable {
    var accounts = 0
    var repositories = 0
    /// Saved points in time, including those of the repositories added.
    var snapshots = 0
    var notes = 0

    var text: String {
        var parts: [String] = []
        if repositories > 0 { parts.append("\(repositories.formatted()) \(repositories == 1 ? "repository" : "repositories")") }
        if accounts > 0 { parts.append("\(accounts.formatted()) \(accounts == 1 ? "account" : "accounts")") }
        if snapshots > 0 { parts.append("\(snapshots.formatted()) \(snapshots == 1 ? "point" : "points") of history") }
        if notes > 0 { parts.append("\(notes.formatted()) \(notes == 1 ? "note" : "notes")") }
        return parts.isEmpty ? "Everything in this backup is already here." : "Restored \(parts.formatted(.list(type: .and)))."
    }
}
