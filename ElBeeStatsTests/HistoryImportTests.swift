import Foundation
import Testing
@testable import ElBee_Stats

/// Importing the daily snapshot files the history Action commits (Distribution/history-action).
@Suite("History import")
struct HistoryImportTests {
    let day = 86_400.0
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func file(_ taken: Date, _ repos: [(String, [Int: Int])], traffic: Bool = false) -> Data {
        let iso = ISO8601DateFormatter()
        let entries = repos.map { name, counts in
            let assets = counts.sorted { $0.key < $1.key }.map {
                #"{"id":\#($0.key),"name":"App-\#($0.key).dmg","releaseID":9,"tag":"v1.0","downloads":\#($0.value)}"#
            }.joined(separator: ",")
            let trafficJSON = traffic
                ? #"{"views":[{"timestamp":"\#(iso.string(from: taken.addingTimeInterval(-day)))","count":40,"uniques":12}],"clones":null}"#
                : "null"
            return #"{"fullName":"\#(name)","stars":120,"forks":8,"watchers":9,"openIssues":3,"assets":[\#(assets)],"traffic":\#(trafficJSON)}"#
        }.joined(separator: ",")
        return Data(#"{"format":1,"takenAt":"\#(iso.string(from: taken))","repositories":[\#(entries)]}"#.utf8)
    }

    @Test func decodesTheActionsFormat() throws {
        let decoded = try HistoryImport.decode(file(t0, [("example-org/app", [123: 4_512, 124: 900])], traffic: true))
        #expect(decoded.format == 1)
        #expect(decoded.takenAt == t0)
        let repo = try #require(decoded.repositories.first)
        #expect(repo.fullName == "example-org/app")
        #expect(repo.assetCounts == [123: 4_512, 124: 900])
        #expect(repo.stars == 120)
        #expect(repo.traffic?.views?.first?.count == 40)
        #expect(repo.traffic?.clones == nil)
    }

    @Test func aNewerFormatIsRefused() {
        let data = Data(#"{"format":2,"takenAt":"2026-11-20T03:17:42Z","repositories":[]}"#.utf8)
        #expect(throws: HistoryImport.ImportError.self) { try HistoryImport.decode(data) }
    }

    @Test func fillsGapsAndSkipsTimesTheAppAlreadyHas() throws {
        let files = try [0.0, 1, 2, 3].map { try HistoryImport.decode(file(t0.addingTimeInterval($0 * day), [("example-org/app", [123: 100])])) }
        // The app took its own snapshot 10 minutes after day 1's file, and one 2 hours after day 2's.
        let existing = ["example-org/app": [t0.addingTimeInterval(day + 600), t0.addingTimeInterval(2 * day + 7_200)]]
        let planned = HistoryImport.plan(files: files, tracked: ["example-org/app"], existing: existing)
        #expect(planned.map(\.timestamp) == [t0, t0.addingTimeInterval(2 * day), t0.addingTimeInterval(3 * day)])
    }

    @Test func importingTwiceAddsNothing() throws {
        let files = try [0.0, 1].map { try HistoryImport.decode(file(t0.addingTimeInterval($0 * day), [("example-org/app", [123: 100])])) }
        let first = HistoryImport.plan(files: files, tracked: ["example-org/app"], existing: [:])
        #expect(first.count == 2)
        let again = HistoryImport.plan(files: files, tracked: ["example-org/app"], existing: ["example-org/app": first.map(\.timestamp)])
        #expect(again.isEmpty)
    }

    @Test func duplicateFilesInOneBatchCountOnce() throws {
        // Two runs of the workflow 5 minutes apart (a manual run beside the scheduled one).
        let files = try [0.0, 300].map { try HistoryImport.decode(file(t0.addingTimeInterval($0), [("example-org/app", [123: 100])])) }
        #expect(HistoryImport.plan(files: files, tracked: ["example-org/app"], existing: [:]).count == 1)
    }

    @Test func untrackedRepositoriesAreSkippedAndNamesIgnoreCase() throws {
        let f = try HistoryImport.decode(file(t0, [("Example-Org/App", [123: 100]), ("someone/else", [5: 1])]))
        let planned = HistoryImport.plan(files: [f], tracked: ["example-org/app"], existing: [:])
        #expect(planned.map(\.fullName) == ["example-org/app"])
        #expect(planned.first?.assetCounts == [123: 100])
        #expect(planned.first?.stars == 120)
    }

    @Test func trafficOnlyFillsDaysTheAppDoesntHave() {
        let own = TrafficSeries(count: 10, uniques: 3, points: [.init(timestamp: t0, count: 10, uniques: 3)])
        let imported = TrafficSeries(count: 99, uniques: 99, points: [.init(timestamp: t0, count: 99, uniques: 99),
                                                                     .init(timestamp: t0.addingTimeInterval(-day), count: 7, uniques: 2)])
        let merged = own.filling(from: imported)
        #expect(merged.points.map(\.count) == [7, 10])      // the app's own day kept, the missing day added
        #expect(merged.count == 10)                         // the app's own totals kept
    }

    @Test func badFileIsReportedNotFatal() {
        let results = HistoryImport.decodeAll(["snapshots/2026/11/a.json": Data("not json".utf8),
                                               "snapshots/2026/11/b.json": file(t0, [("example-org/app", [123: 1])])])
        #expect(results.files.count == 1)
        #expect(results.failures == ["snapshots/2026/11/a.json"])
    }

    @Test func workflowInTheAppMatchesTheDistributedFile() throws {
        let url = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Distribution/history-action/elbee-stats-snapshot.yml")
        // Only checkable where the source tree is (the tests run from it).
        guard let onDisk = try? String(contentsOf: url, encoding: .utf8) else { return }
        #expect(HistoryActionFiles.workflow == onDisk)
    }

    @Test func repositoryListIsTheActionsConfig() throws {
        let json = HistoryActionFiles.repositoryList(["example-org/app", "example-org/cli"])
        let decoded = try JSONDecoder().decode([String: [String]].self, from: Data(json.utf8))
        #expect(decoded["repositories"] == ["example-org/app", "example-org/cli"])
    }
}
