import AppKit
import Foundation
import SwiftData
import Testing
@testable import ElBee_Stats

/// Builds an in-memory repository with one release (a real download plus an update feed)
/// and snapshots taken 10 days ago, 2 days ago and now.
@MainActor
struct Fixture {
    let container: ModelContainer
    let repo: TrackedRepository
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    init() throws {
        let schema = Schema([TrackedAccount.self, TrackedRepository.self, ReleaseRecord.self, AssetRecord.self, Snapshot.self, ChartNote.self, LinkedSource.self])
        container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        let context = container.mainContext

        repo = TrackedRepository(owner: "octocat", name: "hello")
        context.insert(repo)

        let created = now.addingTimeInterval(-20 * 86_400)
        let release = ReleaseRecord(releaseID: 1, tagName: "v1.0", targetCommitish: "main", createdAt: created,
                                    prerelease: false, draft: false, htmlURL: "https://github.com/octocat/hello/releases/v1.0")
        release.publishedAt = now.addingTimeInterval(-5 * 86_400)
        context.insert(release)
        release.repository = repo

        let dmg = AssetRecord(assetID: 10, name: "Hello-1.0-arm64.dmg", downloadCount: 300, size: 1_000,
                              contentType: "application/x-apple-diskimage", state: "uploaded",
                              createdAt: created, updatedAt: created, browserDownloadURL: "https://x/dmg")
        let feed = AssetRecord(assetID: 11, name: "latest-mac.yml", downloadCount: 5_000, size: 10,
                               contentType: "text/yaml", state: "uploaded",
                               createdAt: created, updatedAt: created, browserDownloadURL: "https://x/yml")
        for asset in [dmg, feed] { context.insert(asset); asset.release = release }

        for (daysAgo, dmgCount, feedCount) in [(10.0, 100, 1_000), (2.0, 250, 4_000), (0.0, 300, 5_000)] {
            let snap = Snapshot(timestamp: now.addingTimeInterval(-daysAgo * 86_400),
                                totalDownloads: dmgCount + feedCount, assetCounts: [10: dmgCount, 11: feedCount])
            context.insert(snap)
            snap.repository = repo
        }
        try context.save()
    }
}

@Suite("Repository metrics")
@MainActor
struct MetricsTests {
    // Tests read (never write) the user's "count update & checksum files" setting.
    let includeAux = CountingPolicy.includeAuxiliary

    @Test func totalsRespectCountingPolicy() throws {
        let f = try Fixture()
        let m = RepositoryMetrics(repository: f.repo, now: f.now)
        #expect(m.totalDownloads == (includeAux ? 5_300 : 300))
        #expect(m.updateCheckTotal == 5_000)
        #expect(m.totalBandwidth == 300 * 1_000 + 5_000 * 10)
        #expect(m.latestRelease?.tagName == "v1.0")
    }

    @Test func deltasUseSnapshotBaselines() throws {
        let f = try Fixture()
        let m = RepositoryMetrics(repository: f.repo, now: f.now)
        // 7-day baseline is the 10-day-old snapshot (the newest one at least 7 days old).
        #expect(m.delta7d?.value == (includeAux ? 4_200 : 200))
        #expect(m.delta7d?.isPartial == false)
        // 24-hour baseline is the 2-day-old snapshot.
        #expect(m.delta24h?.value == (includeAux ? 1_050 : 50))
        #expect(m.deltaSincePrevious == (includeAux ? 1_050 : 50))
        #expect(m.updateCheckDelta7d?.value == 4_000)
    }

    @Test func historySeriesExcludeUncountedFiles() throws {
        let f = try Fixture()
        let series = RepositoryMetrics.cumulativeSeries(f.repo)
        #expect(series.map(\.value) == (includeAux ? [1_100, 4_250, 5_300] : [100, 250, 300]))
    }

    @Test func platformBreakdownUsesDownloadsOnly() throws {
        let f = try Fixture()
        let slices = RepositoryMetrics.platformBreakdown(f.repo.allAssets)
        #expect(slices.count == 1)
        #expect(slices.first?.platform == .macOS)
        #expect(slices.first?.architectures.first?.architecture == .arm64)
        #expect(slices.first?.downloads == 300)
    }

    @Test func releaseMarkersOnlyInRange() throws {
        let f = try Fixture()
        let inRange = ReleaseMarker.markers(for: f.repo, in: f.now.addingTimeInterval(-10 * 86_400)...f.now)
        #expect(inRange.map(\.tag) == ["v1.0"])
        let outOfRange = ReleaseMarker.markers(for: f.repo, in: f.now.addingTimeInterval(-3 * 86_400)...f.now)
        #expect(outOfRange.isEmpty)
    }

    @Test func shareCardRendersAtTwiceSize() throws {
        let f = try Fixture()
        let image = try #require(ShareService.renderCard(for: f.repo))
        let png = try #require(ShareService.pngData(image))
        let rep = try #require(NSBitmapImageRep(data: png))
        #expect(rep.pixelsWide == Int(ShareCardView.size.width * 2))
        #expect(rep.pixelsHigh == Int(ShareCardView.size.height * 2))
        // Attached to the test results (visible in Xcode's report) for a visual check.
        Attachment.record(png, named: "share-card.png")
    }
}
