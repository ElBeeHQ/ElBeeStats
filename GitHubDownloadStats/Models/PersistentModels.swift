import Foundation
import SwiftData

/// A repository the user tracks, with its last-known overview metadata.
@Model
final class TrackedRepository {
    var owner: String
    var name: String
    var addedAt: Date
    var lastRefreshedAt: Date?
    var lastError: String?
    /// Refresh failures in a row (rate limiting excluded); reset on success.
    var consecutiveFailures: Int = 0

    // Overview (GET /repos/{owner}/{repo})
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

    /// The followed account this repository was discovered through (nil when added individually).
    var account: TrackedAccount?
    /// Set when a background account check discovers this repository; cleared once it's viewed.
    var isNewlyDiscovered: Bool = false

    /// Cached cumulative total for the sidebar badge.
    var totalDownloads: Int = 0

    // Traffic (requires a PAT with push access)
    var trafficStatusRaw: String = "unauthenticated"
    var trafficMessage: String?
    var trafficClonesData: Data?
    var trafficViewsData: Data?
    var trafficReferrersData: Data?
    var trafficPathsData: Data?
    var trafficFetchedAt: Date?

    /// Star history rebuilt from GitHub's stargazer dates: JSON-encoded `[StarPoint]`.
    var starHistoryData: Data?
    var starHistoryFetchedAt: Date?

    @Relationship(deleteRule: .cascade, inverse: \ReleaseRecord.repository)
    var releases: [ReleaseRecord] = []

    @Relationship(deleteRule: .cascade, inverse: \Snapshot.repository)
    var snapshots: [Snapshot] = []

    /// The user's own notes on the charts ("Posted on Reddit").
    @Relationship(deleteRule: .cascade, inverse: \ChartNote.repository)
    var notes: [ChartNote] = []

    /// Other places people get it (Homebrew), shown beside GitHub downloads.
    @Relationship(deleteRule: .cascade, inverse: \LinkedSource.repository)
    var linkedSources: [LinkedSource] = []

    init(owner: String, name: String) {
        self.owner = owner
        self.name = name
        self.fullName = "\(owner)/\(name)"
        self.addedAt = .now
    }
}

extension TrackedRepository {
    var trafficStatus: TrafficStatus {
        get { TrafficStatus(rawValue: trafficStatusRaw) ?? .unauthenticated }
        set { trafficStatusRaw = newValue.rawValue }
    }

    var clones: TrafficSeries? {
        get { trafficClonesData.flatMap { try? JSONDecoder.iso.decode(TrafficSeries.self, from: $0) } }
        set { trafficClonesData = newValue.flatMap { try? JSONEncoder.iso.encode($0) } }
    }

    var views: TrafficSeries? {
        get { trafficViewsData.flatMap { try? JSONDecoder.iso.decode(TrafficSeries.self, from: $0) } }
        set { trafficViewsData = newValue.flatMap { try? JSONEncoder.iso.encode($0) } }
    }

    /// Top referring sites over the last 14 days (latest refresh).
    var referrers: [GHReferrer] {
        get { trafficReferrersData.flatMap { try? JSONDecoder().decode([GHReferrer].self, from: $0) } ?? [] }
        set { trafficReferrersData = try? JSONEncoder().encode(newValue) }
    }

    /// Most-viewed pages over the last 14 days (latest refresh).
    var popularPaths: [GHPopularPath] {
        get { trafficPathsData.flatMap { try? JSONDecoder().decode([GHPopularPath].self, from: $0) } ?? [] }
        set { trafficPathsData = try? JSONEncoder().encode(newValue) }
    }

    var starHistory: [StarPoint] {
        get { starHistoryData.flatMap { try? JSONDecoder.iso.decode([StarPoint].self, from: $0) } ?? [] }
        set { starHistoryData = try? JSONEncoder.iso.encode(newValue) }
    }

    var allAssets: [AssetRecord] { releases.flatMap(\.assets) }

    var sortedSnapshots: [Snapshot] { snapshots.sorted { $0.timestamp < $1.timestamp } }

    /// Releases ordered oldest → newest.
    var chronologicalReleases: [ReleaseRecord] {
        releases.sorted { $0.sortDate < $1.sortDate }
    }
}

/// A followed GitHub user or organization whose repositories are all tracked,
/// with periodic checks for newly created repositories.
@Model
final class TrackedAccount {
    var login: String
    var displayName: String?
    var avatarURL: String?
    var htmlURL: String?
    /// "User" or "Organization".
    var accountType: String
    var addedAt: Date
    var lastSyncedAt: Date?
    var lastSyncError: String?

    var includeForks: Bool = false
    var includeArchived: Bool = true
    var showReposWithoutReleases: Bool = false
    /// Repositories the user removed; they won't be re-added by later checks.
    var excludedRepoNames: [String] = []

    @Relationship(deleteRule: .nullify, inverse: \TrackedRepository.account)
    var repositories: [TrackedRepository] = []

    init(login: String, accountType: String) {
        self.login = login
        self.accountType = accountType
        self.addedAt = .now
    }
}

extension TrackedAccount {
    var isOrganization: Bool { accountType == "Organization" }

    /// Whether a repository should appear under this account in the sidebar.
    func isVisible(_ repo: TrackedRepository) -> Bool {
        if repo.isFork && !includeForks { return false }
        if repo.isArchived && !includeArchived { return false }
        if !showReposWithoutReleases && repo.lastRefreshedAt != nil && repo.releases.isEmpty { return false }
        return true
    }
}

/// A GitHub release and its notes.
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

extension ReleaseRecord {
    /// Downloads of counted assets (excludes update feeds/checksums unless enabled in Settings).
    var totalDownloads: Int {
        let includeAux = CountingPolicy.includeAuxiliary
        return assets.reduce(0) { $0 + ($1.isCounted(includeAuxiliary: includeAux) ? $1.downloadCount : 0) }
    }
    /// Every asset's downloads, including update feeds and checksums.
    var rawDownloads: Int { assets.reduce(0) { $0 + $1.downloadCount } }
    /// Bytes served across every asset.
    var totalBandwidth: Int64 { assets.reduce(0) { $0 + $1.bandwidth } }
    var sortDate: Date { publishedAt ?? createdAt }
    var reactions: GHReactions? {
        get { reactionsData.flatMap { try? JSONDecoder().decode(GHReactions.self, from: $0) } }
        set { reactionsData = newValue.flatMap { try? JSONEncoder().encode($0) } }
    }
    var displayName: String {
        if let name, !name.isEmpty { return name }
        return tagName
    }
}

/// A single downloadable release asset.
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
    /// User override of the automatically detected `AssetKind` (nil = automatic).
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

extension AssetRecord {
    /// Estimated bytes served: `download_count * size`.
    var bandwidth: Int64 { Int64(downloadCount) * Int64(size) }

    /// Average downloads per day since the asset was uploaded (minimum one-day window).
    func downloadsPerDay(now: Date = .now) -> Double {
        let days = max(now.timeIntervalSince(createdAt) / 86_400, 1)
        return Double(downloadCount) / days
    }

    /// Fraction (0…1) of the parent release's counted downloads this asset accounts for
    /// (0 for assets that aren't counted).
    var shareOfRelease: Double {
        guard isCounted(includeAuxiliary: CountingPolicy.includeAuxiliary),
              let total = release?.totalDownloads, total > 0 else { return 0 }
        return Double(downloadCount) / Double(total)
    }

    var detectedKind: AssetKind { AssetClassifier.kind(of: name) }
    var kindOverride: AssetKind? {
        get { kindOverrideRaw.flatMap(AssetKind.init(rawValue:)) }
        set { kindOverrideRaw = newValue?.rawValue }
    }
    var kind: AssetKind { kindOverride ?? detectedKind }
    var platform: Platform { AssetClassifier.platform(of: name) }
    /// New install or update; only meaningful for counted downloads.
    var installRole: InstallRole {
        guard kind == .download else { return .unknown }
        return AssetClassifier.installRole(of: name, siblings: release?.assets.map(\.name) ?? [])
    }
    var architecture: Architecture { AssetClassifier.architecture(of: name) }

    func isCounted(includeAuxiliary: Bool) -> Bool { includeAuxiliary || kind == .download }

    /// File-type bucket, aware of compound extensions such as `.tar.gz`.
    var fileExtension: String { FileType.extensionOf(name) }

    /// SHA-256 hex without the `sha256:` prefix.
    var sha256: String? {
        guard let digest else { return nil }
        if let r = digest.range(of: "sha256:") { return String(digest[r.upperBound...]) }
        return digest
    }
}

/// Something the user noted on a date ("Featured in a newsletter"), drawn on the time-based charts so spikes can be
/// matched with their cause.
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

/// A point-in-time record of cumulative download counts, captured at every refresh.
@Model
final class Snapshot {
    var timestamp: Date
    var totalDownloads: Int
    /// JSON-encoded `[assetID: downloadCount]`.
    var assetCountsData: Data

    // Community counts at the time of the snapshot (nil for snapshots taken before this was recorded).
    var stars: Int?
    var forks: Int?
    var watchers: Int?
    var openIssues: Int?

    /// Where the snapshot came from: nil for the app's own refreshes, `importedSource` for the history Action's
    /// daily files (Settings › History). Imported snapshots never replace the app's own.
    var source: String?

    var repository: TrackedRepository?

    static let importedSource = "action"

    /// What `totalDownloads` holds: every file's downloads, counted or not.
    static func rawTotal(_ assetCounts: [Int: Int]) -> Int { assetCounts.values.reduce(0, +) }
    var isImported: Bool { source == Self.importedSource }

    init(timestamp: Date, totalDownloads: Int, assetCounts: [Int: Int]) {
        self.timestamp = timestamp
        self.totalDownloads = totalDownloads
        self.assetCountsData = (try? JSONEncoder().encode(assetCounts)) ?? Data()
    }

    /// Decoded once and kept, instead of decoding the JSON on every read (charts read it for every snapshot).
    /// The cache is an object that's never replaced, so filling it doesn't count as a change to the snapshot.
    @Transient private var countsCache = AssetCountsCache()

    var assetCounts: [Int: Int] { countsCache.counts(for: assetCountsData) }
}

/// `Snapshot.assetCounts`, decoded from the stored data the first time it's read and again only if the data changes.
nonisolated final class AssetCountsCache {
    private var data: Data?
    private var decoded: [Int: Int] = [:]
    private(set) var decodeCount = 0

    func counts(for data: Data) -> [Int: Int] {
        if data != self.data {
            decoded = (try? JSONDecoder().decode([Int: Int].self, from: data)) ?? [:]
            self.data = data
            decodeCount += 1
        }
        return decoded
    }
}

extension JSONDecoder {
    nonisolated static var iso: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    nonisolated static var github: JSONDecoder {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        d.dateDecodingStrategy = .iso8601
        return d
    }
}

extension JSONEncoder {
    nonisolated static var iso: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }
}
