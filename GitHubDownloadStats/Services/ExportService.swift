import AppKit
import Foundation
import UniformTypeIdentifiers

enum ExportFormat: String, CaseIterable, Identifiable {
    case csv = "CSV"
    case json = "JSON"
    var id: String { rawValue }
    var contentType: UTType { self == .csv ? .commaSeparatedText : .json }
    var fileExtension: String { self == .csv ? "csv" : "json" }
}

/// Builds CSV/JSON exports of a repository's full dataset and presents an `NSSavePanel`.
enum ExportService {

    // MARK: Codable export document

    struct Document: Codable {
        struct Repo: Codable {
            let fullName: String
            let description: String?
            let htmlURL: String?
            let stars: Int
            let forks: Int
            let watchers: Int
            let subscribers: Int?
            let openIssues: Int
            let defaultBranch: String?
            let pushedAt: Date?
            let license: String?
            let visibility: String?
            let lastRefreshedAt: Date?
        }
        struct Summary: Codable {
            let totalDownloads: Int
            let totalBandwidthBytes: Int64
            let assetCount: Int
            let releaseCount: Int
            let latestReleaseTag: String?
            let latestReleaseDownloads: Int
            let averageDownloadsPerDay: Double
            let deltaSincePreviousRefresh: Int?
            let delta24h: Int?
            let delta7d: Int?
            let updateCheckDownloads: Int
            let checksumDownloads: Int
            let countsUpdateAndChecksumFiles: Bool
            let latestReleaseShareOfRecentDownloads: Double?
        }
        struct Asset: Codable {
            let id: Int
            let name: String
            let label: String?
            let downloadCount: Int
            let size: Int
            let contentType: String
            let state: String
            let createdAt: Date
            let updatedAt: Date
            let browserDownloadURL: String
            let digest: String?
            let uploaderLogin: String?
            let uploaderAvatarURL: String?
            let bandwidthBytes: Int64
            let downloadsPerDay: Double
            let shareOfRelease: Double
            let deltaSincePreviousRefresh: Int?
            let kind: String
            let countedInTotals: Bool
            let platform: String
            let architecture: String
        }
        struct Release: Codable {
            let id: Int
            let tagName: String
            let name: String?
            let targetCommitish: String
            let publishedAt: Date?
            let createdAt: Date
            let prerelease: Bool
            let draft: Bool
            let author: String?
            let htmlURL: String
            let body: String?
            let totalDownloads: Int
            let totalBandwidthBytes: Int64
            let reactions: GHReactions?
            let assets: [Asset]
        }
        struct SnapshotEntry: Codable {
            let timestamp: Date
            let totalDownloads: Int
            let stars: Int?
            let forks: Int?
            let watchers: Int?
            let openIssues: Int?
            let assetCounts: [String: Int]
        }
        let exportedAt: Date
        let repository: Repo
        let summary: Summary
        let releases: [Release]
        let snapshots: [SnapshotEntry]
        let clones: TrafficSeries?
        let views: TrafficSeries?
        let referrers: [GHReferrer]
        let popularPaths: [GHPopularPath]
    }

    static func document(for repo: TrackedRepository, now: Date = .now) -> Document {
        let m = RepositoryMetrics(repository: repo, now: now)
        let releases = repo.chronologicalReleases.reversed().map { r in
            Document.Release(
                id: r.releaseID, tagName: r.tagName, name: r.name, targetCommitish: r.targetCommitish,
                publishedAt: r.publishedAt, createdAt: r.createdAt, prerelease: r.prerelease, draft: r.draft,
                author: r.authorLogin, htmlURL: r.htmlURL, body: r.body,
                totalDownloads: r.totalDownloads, totalBandwidthBytes: r.totalBandwidth, reactions: r.reactions,
                assets: r.assets.sorted { $0.downloadCount > $1.downloadCount }.map { a in
                    Document.Asset(
                        id: a.assetID, name: a.name, label: a.label, downloadCount: a.downloadCount,
                        size: a.size, contentType: a.contentType, state: a.state,
                        createdAt: a.createdAt, updatedAt: a.updatedAt,
                        browserDownloadURL: a.browserDownloadURL, digest: a.digest,
                        uploaderLogin: a.uploaderLogin, uploaderAvatarURL: a.uploaderAvatarURL,
                        bandwidthBytes: a.bandwidth, downloadsPerDay: a.downloadsPerDay(now: now),
                        shareOfRelease: a.shareOfRelease,
                        deltaSincePreviousRefresh: m.deltaSincePrevious(for: a),
                        kind: a.kind.rawValue, countedInTotals: a.isCounted(includeAuxiliary: m.includeAuxiliary),
                        platform: a.platform.rawValue, architecture: a.architecture.rawValue)
                })
        }
        return Document(
            exportedAt: now,
            repository: .init(
                fullName: repo.fullName, description: repo.repoDescription, htmlURL: repo.htmlURL,
                stars: repo.stargazersCount, forks: repo.forksCount, watchers: repo.watchersCount,
                subscribers: repo.subscribersCount, openIssues: repo.openIssuesCount,
                defaultBranch: repo.defaultBranch, pushedAt: repo.pushedAt, license: repo.licenseName,
                visibility: repo.visibility, lastRefreshedAt: repo.lastRefreshedAt),
            summary: .init(
                totalDownloads: m.totalDownloads, totalBandwidthBytes: m.totalBandwidth,
                assetCount: m.assetCount, releaseCount: repo.releases.count,
                latestReleaseTag: m.latestRelease?.tagName, latestReleaseDownloads: m.latestReleaseDownloads,
                averageDownloadsPerDay: m.averagePerDay, deltaSincePreviousRefresh: m.deltaSincePrevious,
                delta24h: m.delta24h?.value, delta7d: m.delta7d?.value,
                updateCheckDownloads: m.updateCheckTotal, checksumDownloads: m.checksumTotal,
                countsUpdateAndChecksumFiles: m.includeAuxiliary,
                latestReleaseShareOfRecentDownloads: m.latestReleaseRecentShare),
            releases: Array(releases),
            snapshots: repo.sortedSnapshots.map { s in
                .init(timestamp: s.timestamp, totalDownloads: s.totalDownloads,
                      stars: s.stars, forks: s.forks, watchers: s.watchers, openIssues: s.openIssues,
                      assetCounts: Dictionary(uniqueKeysWithValues: s.assetCounts.map { (String($0.key), $0.value) }))
            },
            clones: repo.clones,
            views: repo.views,
            referrers: repo.referrers,
            popularPaths: repo.popularPaths)
    }

    static func jsonData(for repo: TrackedRepository) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(document(for: repo))
    }

    /// One row per asset, with release and derived columns.
    static func csvString(for repo: TrackedRepository) -> String {
        let doc = document(for: repo)
        let header = [
            "repository", "release_id", "tag_name", "release_name", "target_commitish", "release_published_at",
            "release_created_at", "prerelease", "draft", "release_author", "release_url",
            "asset_id", "asset_name", "label", "download_count", "size_bytes", "content_type", "state",
            "asset_created_at", "asset_updated_at", "browser_download_url", "digest",
            "uploader_login", "bandwidth_bytes", "downloads_per_day", "share_of_release", "delta_since_previous_refresh",
            "kind", "counted_in_totals", "platform", "architecture",
        ]
        let iso = ISO8601DateFormatter()
        func d(_ date: Date?) -> String { date.map { iso.string(from: $0) } ?? "" }

        var lines = [header.joined(separator: ",")]
        for r in doc.releases {
            for a in r.assets {
                let fields: [String] = [
                    doc.repository.fullName, String(r.id), r.tagName, r.name ?? "", r.targetCommitish,
                    d(r.publishedAt), d(r.createdAt), String(r.prerelease), String(r.draft), r.author ?? "", r.htmlURL,
                    String(a.id), a.name, a.label ?? "", String(a.downloadCount), String(a.size), a.contentType, a.state,
                    d(a.createdAt), d(a.updatedAt), a.browserDownloadURL, a.digest ?? "",
                    a.uploaderLogin ?? "", String(a.bandwidthBytes),
                    String(format: "%.4f", a.downloadsPerDay), String(format: "%.6f", a.shareOfRelease),
                    a.deltaSincePreviousRefresh.map(String.init) ?? "",
                    a.kind, String(a.countedInTotals), a.platform, a.architecture,
                ]
                lines.append(fields.map(escape).joined(separator: ","))
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// Quotes a field when it needs it. Text that starts like a formula (`=`, `+`, `-`, `@`, a tab or a return)
    /// gets a leading `'`, so a spreadsheet shows it instead of running it; numbers such as -5 are left as they are.
    static func escape(_ field: String) -> String {
        var field = field
        if let first = field.first, "=+-@\t\r".contains(first), Double(field) == nil { field = "'" + field }
        guard field.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    /// Presents a save panel and writes the export. Returns the written URL, or nil if cancelled.
    @discardableResult
    static func export(_ repo: TrackedRepository, as format: ExportFormat) throws -> URL? {
        let panel = NSSavePanel()
        panel.title = "Export \(repo.fullName)"
        panel.allowedContentTypes = [format.contentType]
        panel.canCreateDirectories = true
        let stamp = Date.now.formatted(.iso8601.year().month().day())
        panel.nameFieldStringValue = "\(repo.owner)-\(repo.name)-downloads-\(stamp).\(format.fileExtension)"
        guard panel.runModal() == .OK, let url = panel.url else { return nil }

        let data: Data
        switch format {
        case .csv: data = Data(csvString(for: repo).utf8)
        case .json: data = try jsonData(for: repo)
        }
        try data.write(to: url, options: .atomic)
        return url
    }
}
