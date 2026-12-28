import Foundation
import SwiftData

/// Settings › Data: imports the daily snapshot files the history Action commits to a repository of the person's
/// own (`Distribution/history-action`), filling the gaps in each tracked repository's history. Never changes the
/// app's own snapshots (see `HistoryImport.plan`). Runs from the existing scheduler: on launch, then at most every
/// 6 hours, plus Import Now.
extension AppModel {
    static let historyImportInterval: TimeInterval = 6 * 3_600

    struct HistoryImportResult: Sendable {
        var added = 0
        var filesRead = 0
        var failures: [String] = []
        var summary: String {
            var parts = ["\(added.formatted()) \(added == 1 ? "point" : "points") of history added from \(filesRead.formatted()) file\(filesRead == 1 ? "" : "s")"]
            if !failures.isEmpty { parts.append("\(failures.count.formatted()) couldn’t be read") }
            return parts.joined(separator: " · ")
        }
    }

    /// Called by `runScheduledWork`.
    func importHistoryIfDue(now: Date = .now) async {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: SettingsKeys.historyAutoImport) as? Bool ?? true,
              !(defaults.string(forKey: SettingsKeys.historyRepository) ?? "").isEmpty else { return }
        let last = defaults.object(forKey: SettingsKeys.lastHistoryImportAt) as? Date ?? .distantPast
        guard now.timeIntervalSince(last) >= Self.historyImportInterval else { return }
        _ = try? await importHistory()
    }

    /// Reads files newer than the last import (all of them the first time) and adds the snapshots the app lacks.
    @discardableResult
    func importHistory() async throws -> HistoryImportResult {
        let defaults = UserDefaults.standard
        guard let text = defaults.string(forKey: SettingsKeys.historyRepository), let reference = RepositoryReference(text) else {
            throw HistoryError.noRepository
        }
        defaults.set(Date.now, forKey: SettingsKeys.lastHistoryImportAt)
        do {
            let seen = Set(defaults.stringArray(forKey: SettingsKeys.historyImportedPaths) ?? [])
            let paths = try await client.filePaths(owner: reference.owner, name: reference.name, under: "snapshots")
                .filter { $0.hasSuffix(".json") && !seen.contains($0) }
                .sorted()
            var data: [String: Data] = [:]
            for path in paths {
                guard hasQuota(for: 1) else { break }
                data[path] = try await client.fileContents(owner: reference.owner, name: reference.name, path: path)
            }
            let decoded = HistoryImport.decodeAll(data)

            let repos = (try? context.fetch(FetchDescriptor<TrackedRepository>())) ?? []
            let byName = Dictionary(repos.map { ($0.fullName.lowercased(), $0) }, uniquingKeysWith: { a, _ in a })
            let existing = byName.mapValues { $0.snapshots.map(\.timestamp) }
            let planned = HistoryImport.plan(files: decoded.files, tracked: Set(byName.keys), existing: existing)
            for item in planned {
                guard let repo = byName[item.fullName] else { continue }
                // The raw total of every file, as the app's own snapshots store it; files that aren't counted are
                // left out when the total is read (`SnapshotAdjuster`).
                let snapshot = Snapshot(timestamp: item.timestamp, totalDownloads: Snapshot.rawTotal(item.assetCounts), assetCounts: item.assetCounts)
                snapshot.stars = item.stars
                snapshot.forks = item.forks
                snapshot.watchers = item.watchers
                snapshot.openIssues = item.openIssues
                snapshot.source = Snapshot.importedSource
                context.insert(snapshot)
                snapshot.repository = repo
            }
            // Traffic: add days the app doesn't have; its own days and totals are kept.
            for file in decoded.files {
                for entry in file.repositories {
                    guard let repo = byName[entry.fullName.lowercased()], let traffic = entry.traffic else { continue }
                    if let views = traffic.views, !views.isEmpty {
                        let series = TrafficSeries(count: 0, uniques: 0, points: views)
                        repo.views = repo.views?.filling(from: series) ?? series
                    }
                    if let clones = traffic.clones, !clones.isEmpty {
                        let series = TrafficSeries(count: 0, uniques: 0, points: clones)
                        repo.clones = repo.clones?.filling(from: series) ?? series
                    }
                }
            }
            try context.save()
            // Remember files read successfully, so they aren't fetched again; failed ones are retried next time.
            let read = Set(data.keys).subtracting(decoded.failures)
            defaults.set(Array(seen.union(read)).sorted(), forKey: SettingsKeys.historyImportedPaths)
            let result = HistoryImportResult(added: planned.count, filesRead: read.count, failures: decoded.failures)
            defaults.set(result.summary, forKey: SettingsKeys.lastHistoryImportResult)
            return result
        } catch {
            let explained = GitHubAPIError.explaining(error, repository: reference.fullName, isPublic: false)
            defaults.set("Failed: \(explained.localizedDescription)", forKey: SettingsKeys.lastHistoryImportResult)
            throw explained
        }
    }

    /// Imported snapshots from 1.4.0 stored the counted total instead of the raw one, so with "Count update &
    /// checksum files" on, history dipped at each imported day. Puts the raw total back, once.
    func repairImportedTotals() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: SettingsKeys.importedTotalsRepaired) else { return }
        let source = Snapshot.importedSource
        do {
            let imported = try context.fetch(FetchDescriptor<Snapshot>(predicate: #Predicate { $0.source == source }))
            for snapshot in imported {
                let raw = Snapshot.rawTotal(snapshot.assetCounts)
                if snapshot.totalDownloads != raw { snapshot.totalDownloads = raw }
            }
            try context.save()
            // Only once it worked; otherwise it's tried again at the next launch.
            defaults.set(true, forKey: SettingsKeys.importedTotalsRepaired)
        } catch {
            context.rollback()
        }
    }

    enum HistoryError: LocalizedError {
        case noRepository
        var errorDescription: String? { "Enter the history repository as owner/name first." }
    }
}
