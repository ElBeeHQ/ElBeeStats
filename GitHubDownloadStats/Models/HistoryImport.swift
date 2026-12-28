import Foundation

/// Reads the daily snapshot files the history Action commits (`Distribution/history-action`) and works out which
/// ones to add to a repository's history. The app's own snapshots always win: a file within `window` of a snapshot
/// the app already has (its own or one imported before) is skipped, so nothing is overwritten or added twice.
nonisolated enum HistoryImport {
    static let supportedFormat = 1
    /// A file this close to a snapshot the app already has is the same moment.
    static let window: TimeInterval = 30 * 60

    enum ImportError: LocalizedError {
        case unsupportedFormat(Int)
        var errorDescription: String? {
            switch self {
            case .unsupportedFormat(let f):
                "This snapshot file is format \(f), newer than this version of ElBee Stats reads. Update ElBee Stats."
            }
        }
    }

    struct File: Decodable, Sendable {
        var format: Int
        var takenAt: Date
        var repositories: [Repo]
    }

    struct Repo: Decodable, Sendable {
        var fullName: String
        var stars: Int?
        var forks: Int?
        var watchers: Int?
        var openIssues: Int?
        var assets: [Asset]
        var traffic: Traffic?

        var assetCounts: [Int: Int] { Dictionary(assets.map { ($0.id, $0.downloads) }, uniquingKeysWith: max) }
    }

    struct Asset: Decodable, Sendable {
        var id: Int
        var name: String
        var releaseID: Int?
        var tag: String?
        var downloads: Int
    }

    struct Traffic: Decodable, Sendable {
        var views: [TrafficPoint]?
        var clones: [TrafficPoint]?
    }

    /// A snapshot to add for a tracked repository.
    struct Planned: Equatable, Sendable {
        var fullName: String
        var timestamp: Date
        var assetCounts: [Int: Int]
        var stars: Int?
        var forks: Int?
        var watchers: Int?
        var openIssues: Int?
    }

    static func decode(_ data: Data) throws -> File {
        let file = try JSONDecoder.iso.decode(File.self, from: data)
        guard file.format <= supportedFormat else { throw ImportError.unsupportedFormat(file.format) }
        return file
    }

    /// Decodes every file; ones that can't be read are listed by path and left out.
    static func decodeAll(_ files: [String: Data]) -> (files: [File], failures: [String]) {
        var decoded: [File] = []
        var failures: [String] = []
        for (path, data) in files.sorted(by: { $0.key < $1.key }) {
            if let file = try? decode(data) { decoded.append(file) } else { failures.append(path) }
        }
        return (decoded, failures)
    }

    /// The snapshots to add. `tracked` and `existing` are keyed by lowercased "owner/name"; `existing` holds the
    /// times of every snapshot the app already has for that repository.
    static func plan(files: [File], tracked: Set<String>, existing: [String: [Date]], window: TimeInterval = window) -> [Planned] {
        var taken = existing.reduce(into: [String: [Date]]()) { $0[$1.key.lowercased(), default: []] += $1.value }
        var planned: [Planned] = []
        for file in files.sorted(by: { $0.takenAt < $1.takenAt }) {
            for repo in file.repositories {
                let key = repo.fullName.lowercased()
                guard tracked.contains(key) else { continue }
                guard !(taken[key] ?? []).contains(where: { abs($0.timeIntervalSince(file.takenAt)) < window }) else { continue }
                taken[key, default: []].append(file.takenAt)
                planned.append(Planned(fullName: key, timestamp: file.takenAt, assetCounts: repo.assetCounts,
                                       stars: repo.stars, forks: repo.forks, watchers: repo.watchers, openIssues: repo.openIssues))
            }
        }
        return planned
    }
}

extension TrafficSeries {
    /// Adds `other`'s days that this series doesn't have; days it has, and its totals, are kept as they are.
    nonisolated func filling(from other: TrafficSeries) -> TrafficSeries {
        var byDay = Dictionary(points.map { ($0.timestamp, $0) }, uniquingKeysWith: { a, _ in a })
        for p in other.points where byDay[p.timestamp] == nil { byDay[p.timestamp] = p }
        return TrafficSeries(count: count, uniques: uniques, points: byDay.values.sorted { $0.timestamp < $1.timestamp })
    }
}
