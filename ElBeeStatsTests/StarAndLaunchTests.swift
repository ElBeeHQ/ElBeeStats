import Foundation
import Testing
@testable import ElBee_Stats

@Suite("Star history and release launches")
struct StarAndLaunchTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    func daysAgo(_ d: Double) -> Date { now.addingTimeInterval(-d * 86_400) }

    @Test func readsSmallRepositoriesInFull() {
        #expect(StarHistory.pagesToFetch(stars: 0) == [])
        #expect(StarHistory.pagesToFetch(stars: 1) == [1])
        #expect(StarHistory.pagesToFetch(stars: 2_400) == Array(1...24))
    }

    @Test func samplesLargeRepositories() {
        let pages = StarHistory.pagesToFetch(stars: 100_000)
        #expect(pages.count == StarHistory.samplePages)
        #expect(pages.first == 1)
        #expect(pages.last == StarHistory.maxPages)
    }

    @Test func completeHistoryHasAPointPerDayAndEndsToday() {
        let pages: [Int: [Date]] = [1: [daysAgo(30), daysAgo(30).addingTimeInterval(60), daysAgo(10)]]
        let points = StarHistory.points(pages: pages, complete: true, currentStars: 3, now: now)
        #expect(points.map(\.stars) == [2, 3, 3])
        #expect(points.last?.date == now)
    }

    @Test func sampledHistoryUsesEachPagesFirstStar() {
        let pages: [Int: [Date]] = [1: [daysAgo(300)], 200: [daysAgo(100)], 400: [daysAgo(5)]]
        let points = StarHistory.points(pages: pages, complete: false, currentStars: 55_000, now: now)
        #expect(points.map(\.stars) == [1, 19_901, 39_901, 55_000])
    }

    @Test func launchCurvesStartAtReleaseWhenTrackedBefore() throws {
        let releases = [
            LaunchCurve.ReleaseInput(tagName: "v1", publishedAt: daysAgo(20), assetIDs: [1]),
            LaunchCurve.ReleaseInput(tagName: "v2", publishedAt: daysAgo(5), assetIDs: [2]),
        ]
        let snapshots = [
            LaunchCurve.SnapshotInput(date: daysAgo(21), counts: [:]),
            LaunchCurve.SnapshotInput(date: daysAgo(19), counts: [1: 40]),
            LaunchCurve.SnapshotInput(date: daysAgo(13), counts: [1: 90]),
            LaunchCurve.SnapshotInput(date: daysAgo(4), counts: [1: 120, 2: 70]),
            LaunchCurve.SnapshotInput(date: now, counts: [1: 130, 2: 150]),
        ]
        let curves = LaunchCurve.curves(releases: releases, snapshots: snapshots)
        #expect(curves.map(\.tagName) == ["v1", "v2"])
        let v1 = try #require(curves.first)
        #expect(v1.fromLaunch)
        #expect(v1.points.first == .init(day: 0, downloads: 0))
        #expect(v1.downloads(byDay: 1) == 40)
        #expect(v1.downloads(byDay: 7) == 90)
        #expect(v1.downloads(byDay: 30) == nil) // only 20 days so far
        #expect(curves.last?.downloads(byDay: 1) == 70)
        #expect(v1.downloads(byDay: 4) == 65) // halfway between day 1 (40) and day 7 (90)
    }

    @Test func launchCurveStartsPartWayWhenTrackingBeganLater() throws {
        let curves = LaunchCurve.curves(
            releases: [.init(tagName: "v1", publishedAt: daysAgo(10), assetIDs: [1])],
            snapshots: [.init(date: daysAgo(8), counts: [1: 50]), .init(date: daysAgo(6), counts: [1: 60])])
        let v1 = try #require(curves.first)
        #expect(!v1.fromLaunch)
        #expect(v1.points.map(\.downloads) == [50, 60])
    }
}
