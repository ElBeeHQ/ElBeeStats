import Foundation
import Testing
@testable import ElBee_Stats

/// The rules that flag downloads that look automated (bots, CI, mirrors) and the "estimated people" figure.
@Suite("Automated downloads")
struct AutomatedDownloadsTests {
    typealias AD = AutomatedDownloads
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    func at(_ hours: Double) -> Date { t0.addingTimeInterval(hours * 3_600) }

    /// Release 1 (old, published long before): assets 10 (dmg) and 11 (zip for updates).
    /// Release 2 (published at hour 100): assets 20 (arm64 dmg), 21 (x86 dmg), 22 (linux tar), 23 (update zip).
    var assets: [AD.Asset] {
        [AD.Asset(id: 10, release: 1, releasePublishedAt: at(-1_000)),
         AD.Asset(id: 11, release: 1, releasePublishedAt: at(-1_000), isUpdateArchive: true),
         AD.Asset(id: 20, release: 2, releasePublishedAt: at(100)),
         AD.Asset(id: 21, release: 2, releasePublishedAt: at(100)),
         AD.Asset(id: 22, release: 2, releasePublishedAt: at(100)),
         AD.Asset(id: 23, release: 2, releasePublishedAt: at(100), isUpdateArchive: true)]
    }

    /// Hourly snapshots where each listed asset gains `perHour[id]` every hour, from `start` for `hours` hours,
    /// continuing from `from`.
    func steady(from: [Int: Int], start: Double, hours: Int, perHour: [Int: Int]) -> [AD.Point] {
        (0...hours).map { h in
            AD.Point(timestamp: at(start + Double(h)),
                     counts: from.merging(perHour.mapValues { $0 * h }, uniquingKeysWith: +))
        }
    }

    func total(_ points: [AD.Point]) -> Int { points.last!.counts.values.reduce(0, +) }

    @Test func steadyDownloadsAreAllPeople() {
        let points = steady(from: [10: 500, 11: 200], start: 0, hours: 24, perHour: [10: 3, 11: 1])
        let estimate = AD.estimate(points: points, assets: assets, total: total(points))
        #expect(estimate.automated == 0)
        #expect(estimate.people == estimate.total)
        #expect(estimate.bursts.isEmpty)
    }

    @Test func burstFarAboveTheUsualRateIsFlagged() throws {
        var points = steady(from: [10: 500, 11: 200], start: 0, hours: 24, perHour: [10: 3, 11: 1])
        // One hour with 400 more downloads of the old dmg than usual.
        var last = points.last!.counts
        last[10]! += 3 + 400
        last[11]! += 1
        points.append(AD.Point(timestamp: at(25), counts: last))
        let estimate = AD.estimate(points: points, assets: assets, total: total(points))
        let burst = try #require(estimate.bursts.first)
        #expect(burst.reason == .rateBurst)
        #expect(estimate.automated == 400)              // 404 that hour, 4 usual
        #expect(estimate.people == estimate.total - 400)
    }

    @Test func launchDayRushIsNotFlagged() {
        // Steady before; after release 2 at hour 100, every new asset gets lots of downloads in proportion.
        var points = steady(from: [10: 500, 11: 200], start: 96, hours: 4, perHour: [10: 3, 11: 1])
        let base = points.last!.counts.merging([20: 0, 21: 0, 22: 0, 23: 0], uniquingKeysWith: +)
        points += steady(from: base, start: 100, hours: 12, perHour: [10: 3, 11: 1, 20: 60, 21: 20, 22: 10, 23: 150]).dropFirst()
        let estimate = AD.estimate(points: points, assets: assets, total: total(points))
        #expect(estimate.automated == 0)
    }

    @Test func singleAssetSpikeRightAfterAReleaseIsFlagged() throws {
        let before = steady(from: [10: 500, 11: 200, 20: 0, 21: 0, 22: 0, 23: 0], start: 96, hours: 4, perHour: [10: 3, 11: 1])
        var last = before.last!.counts
        // In the first hour after release 2, one asset jumps by 2,000 while its siblings get a handful.
        last[10]! += 3; last[11]! += 1
        last[20]! += 2_000; last[21]! += 12; last[22]! += 5; last[23]! += 40
        let points = before + [AD.Point(timestamp: at(101), counts: last)]
        let estimate = AD.estimate(points: points, assets: assets, total: total(points))
        let burst = try #require(estimate.bursts.first)
        #expect(burst.reason == .singleAssetAfterRelease)
        #expect(estimate.automated == 2_000 - 12)       // above its busiest sibling
    }

    @Test func updateArchiveRushAfterAReleaseIsNotFlagged() {
        // Installed copies fetch the update zip right after a release: real people, not a bot.
        let before = steady(from: [10: 500, 11: 200, 20: 0, 21: 0, 22: 0, 23: 0], start: 96, hours: 4, perHour: [10: 3, 11: 1])
        var last = before.last!.counts
        last[10]! += 3; last[11]! += 1
        last[20]! += 20; last[21]! += 8; last[22]! += 3; last[23]! += 3_000
        let points = before + [AD.Point(timestamp: at(101), counts: last)]
        let estimate = AD.estimate(points: points, assets: assets, total: total(points))
        #expect(estimate.automated == 0)
    }

    @Test func sameJumpOnEveryAssetIsFlagged() throws {
        // A mirror fetches every file, old and new, 7 times each between two snapshots.
        let start = [10: 500, 11: 200, 20: 300, 21: 100, 22: 50, 23: 900]
        var points = steady(from: start, start: 300, hours: 24, perHour: [10: 1, 20: 2])
        var last = points.last!.counts
        for id in last.keys { last[id]! += 7 }
        points.append(AD.Point(timestamp: at(325), counts: last))
        let estimate = AD.estimate(points: points, assets: assets, total: total(points))
        let burst = try #require(estimate.bursts.first)
        #expect(burst.reason == .sameJumpEverywhere)
        #expect(estimate.automated == 7 * 6)
    }

    @Test func aFewAssetsSharingASmallJumpAreNotFlagged() {
        // Two of six assets happen to get 1 download each: ordinary for a quiet repository.
        let start = [10: 500, 11: 200, 20: 300, 21: 100, 22: 50, 23: 900]
        var points = steady(from: start, start: 300, hours: 24, perHour: [20: 1])
        var last = points.last!.counts
        last[21]! += 1; last[22]! += 1
        points.append(AD.Point(timestamp: at(325), counts: last))
        #expect(AD.estimate(points: points, assets: assets, total: total(points)).automated == 0)
    }

    @Test func tooLittleHistoryForAUsualRate() {
        // Three snapshots aren't enough to know what's usual, so a big gap isn't called a burst.
        let points = [AD.Point(timestamp: at(0), counts: [10: 100]), AD.Point(timestamp: at(1), counts: [10: 102]),
                      AD.Point(timestamp: at(2), counts: [10: 900])]
        #expect(AD.estimate(points: points, assets: assets, total: 900).automated == 0)
    }

    @Test func estimateIsNeverBelowZeroOrAboveTheTotal() {
        var points = steady(from: [10: 500, 11: 200], start: 0, hours: 24, perHour: [10: 3, 11: 1])
        var last = points.last!.counts
        last[10]! += 5_000
        points.append(AD.Point(timestamp: at(25), counts: last))
        // A total smaller than what was flagged (e.g. files deleted since): people stays at 0.
        let estimate = AD.estimate(points: points, assets: assets, total: 100)
        #expect(estimate.people == 0)
        #expect(estimate.automated <= 100)
    }

    @Test func countsOnlyTheAssetsItIsGiven() {
        // Asset 99 (an update feed, not counted) jumps; it isn't in `assets`, so it's ignored.
        var points = steady(from: [10: 500, 99: 0], start: 0, hours: 24, perHour: [10: 3, 99: 1])
        var last = points.last!.counts
        last[99]! += 10_000; last[10]! += 3
        points.append(AD.Point(timestamp: at(25), counts: last))
        #expect(AD.estimate(points: points, assets: assets, total: 575).automated == 0)
    }
}
