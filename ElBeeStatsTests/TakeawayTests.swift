import Foundation
import Testing
@testable import ElBee_Stats

@Suite("Period comparison")
struct PeriodComparisonTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    func ago(_ days: Double) -> Date { now.addingTimeInterval(-days * 86_400) }

    /// One point a day, oldest first, rising by `perDay(daysAgo)`.
    func daily(_ days: Int, perDay: (Int) -> Int) -> [PeriodComparison.Point] {
        var total = 0
        return stride(from: days, through: 0, by: -1).map { d in
            defer { total += perDay(d) }
            return .init(date: ago(Double(d)), total: total)
        }
    }

    @Test func comparesEqualPeriods() {
        // 10 a day until 30 days ago, 20 a day since.
        let c = PeriodComparison.make(points: daily(90) { $0 > 30 ? 10 : 20 }, range: .month, now: now)
        #expect(c.current == 600)
        #expect(c.previous == 300)
        #expect(c.missing == nil && !c.isPartial)
    }

    @Test func saysWhenAComparisonBecomesPossible() {
        let c = PeriodComparison.make(points: daily(40) { _ in 5 }, range: .month, now: now)
        #expect(c.current == 150)
        #expect(c.previous == nil)
        #expect(c.missing == .tooRecent(comparableFrom: ago(-20)))
        #expect(!c.isPartial)

        let short = PeriodComparison.make(points: daily(4) { _ in 5 }, range: .week, now: now)
        #expect(short.isPartial && short.current == 20 && short.since == ago(4))
        #expect(short.missing == .tooRecent(comparableFrom: ago(-10)))
    }

    @Test func aGapInHistoryIsNeverCompared() {
        // Nothing saved between 50 and 25 days ago, so "30 days ago" is really 50.
        let points = daily(90) { _ in 10 }.filter { !(ago(49.5)...ago(25.5)).contains($0.date) }
        let c = PeriodComparison.make(points: points, range: .month, now: now)
        #expect(c.previous == nil && c.missing == .gap && c.startsEarly)
        // It covers 50 days, so it isn't called 30.
        #expect(Takeaway.downloads(c).headline == "500 downloads since \(Takeaway.day(ago(50))).")
        // A last refresh long ago leaves the current period short.
        let stopped = PeriodComparison.make(points: daily(90) { _ in 10 }.filter { $0.date < ago(10) }, range: .month, now: now)
        #expect(stopped.missing == .gap)
    }

    @Test func wholeHistoryAndTooLittle() {
        let all = PeriodComparison.make(points: daily(12) { _ in 3 }, range: .all, now: now)
        #expect(all.current == 36 && all.missing == .wholeHistory && all.since == ago(12))
        #expect(PeriodComparison.make(points: [], range: .week, now: now).current == nil)
        #expect(PeriodComparison.make(points: [.init(date: now, total: 9)], range: .week, now: now).current == nil)
    }
}

@Suite("Takeaways")
struct TakeawayTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func compared(_ current: Int?, _ previous: Int?, missing: PeriodComparison.Missing? = nil, partial: Bool = false,
                          days: Int? = 30) -> PeriodComparison {
        PeriodComparison(days: days, current: current, previous: previous, missing: missing, isPartial: partial,
                         since: current == nil ? nil : now.addingTimeInterval(-30 * 86_400))
    }

    @Test(arguments: [
        (900, 200, "were about 5 times as many as in the 30 days before", Takeaway.Tone.up),
        (500, 200, "more than doubled", .up),
        (400, 200, "about doubled", .up),
        (2_486, 1_286, "nearly doubled", .up),
        (250, 200, "went up 25%", .up),
        (210, 200, "stayed about the same", .level),
        (190, 200, "stayed about the same", .level),
        (150, 200, "went down 25%", .down),
        (100, 200, "about halved", .down),
        (40, 200, "fell by more than half", .down),
    ])
    func risesAndFalls(current: Int, previous: Int, words: String, tone: Takeaway.Tone) throws {
        let t = Takeaway.downloads(compared(current, previous))
        // The percent sign's place depends on the language, so compare it as this Mac writes it.
        let expected = words.replacingOccurrences(of: "25%", with: Takeaway.percent(0.25))
        #expect(t.headline.contains(expected), "\(t.headline)")
        #expect(t.tone == tone)
        // A change always comes with both numbers.
        let detail = try #require(t.detail)
        #expect(detail.contains(current.formatted()) && detail.contains(previous.formatted()))
    }

    @Test func noChangeAndNone() {
        #expect(Takeaway.downloads(compared(0, 0)).headline == "No downloads in the last 30 days, and none in the 30 days before.")
        #expect(Takeaway.downloads(compared(0, 1)).detail == "There was 1 in the 30 days before.")
        #expect(Takeaway.downloads(compared(5, 0)).headline == "5 downloads in the last 30 days, after none in the 30 days before.")
    }

    @Test func smallNumbersGetNoPercentages() {
        #expect(Takeaway.downloads(compared(6, 2)).headline == "6 downloads in the last 30 days, 4 more than in the 30 days before.")
        #expect(Takeaway.downloads(compared(1, 3)).headline == "1 download in the last 30 days, 2 fewer than in the 30 days before.")
        #expect(Takeaway.downloads(compared(3, 3)).headline == "3 downloads in the last 30 days, the same as in the 30 days before.")
    }

    @Test func tooLittleDataSaysSoAndWhen() throws {
        #expect(Takeaway.downloads(compared(nil, nil)).tone == .unknown)
        let date = now.addingTimeInterval(9 * 86_400)
        let partial = Takeaway.downloads(compared(12, nil, missing: .tooRecent(comparableFrom: date), partial: true))
        #expect(partial.headline.hasPrefix("12 new downloads since "))
        #expect(try #require(partial.detail).contains(Takeaway.day(date)))
        let gap = Takeaway.downloads(compared(12, nil, missing: .gap))
        #expect(try #require(gap.detail).contains("nothing fair to compare with"))
    }

    @Test func aDeletedReleaseIsExplained() {
        let t = Takeaway.downloads(compared(-40, 10))
        #expect(t.headline == "The total went down by 40 downloads.")
        #expect(t.tone == .down)
    }

    @Test func aBusyDayComesAfterAReleaseNotBecauseOfIt() throws {
        let busiest = Takeaway.BusiestDay(date: now, downloads: 90, release: "v1.8.0", isReleaseDay: false)
        let detail = try #require(Takeaway.downloads(compared(300, 200), busiest: busiest).detail)
        #expect(detail.hasSuffix("The busiest day was \(Takeaway.day(now)), just after v1.8.0 came out."))
        #expect(!detail.contains("because"))
    }

    @Test func versions() {
        func t(_ newest: Int, _ total: Int, age: Double = 40) -> Takeaway {
            .versions(newestTag: "v2", newest: newest, total: total, period: "in the last 7 days", ageDays: age)
        }
        let shares: [(Double, String)] = [(0.01, "Almost none of the"), (0.02, "1 in 50"), (0.143, "1 in 7"), (0.25, "1 in 4"), (0.3, "3 in 10"),
                                          (0.5, "About half of the"), (0.9, "9 in 10"), (0.97, "Nearly all")]
        for (share, words) in shares { #expect(Takeaway.fraction(share) == words) }
        #expect(t(442, 728).headline == "6 in 10 downloads in the last 7 days were the newest version, v2.")
        #expect(t(364, 728).headline == "About half of the downloads in the last 7 days were the newest version, v2.")
        #expect(t(720, 728).headline.hasPrefix("Nearly all downloads"))
        #expect(t(1, 728).headline.hasPrefix("Almost none of the downloads"))
        #expect(t(3, 12).headline == "3 of the 12 downloads in the last 7 days were the newest version, v2.")
        #expect(t(9, 9).headline == "Everyone who downloaded in the last 7 days got the newest version, v2.")
        #expect(t(1, 728, age: 1.2).detail == "v2 came out only yesterday.")
        #expect(t(0, 0).tone == .unknown)
    }

    @Test func rhythmAndLaunches() {
        let r = Takeaway.rhythm(releaseCount: 12, typicalGapDays: 30.2, daysSinceLast: 4.3, last90Days: 5)
        #expect(r.spoken == "A new release usually comes out about every 30 days. The last one was 4 days ago. 5 releases in the last 90 days.")
        #expect(Takeaway.rhythm(releaseCount: 3, typicalGapDays: 20, daysSinceLast: 200, last90Days: 0).detail
                == "The last one was 200 days ago, longer than usual. None in the last 90 days.")
        #expect(Takeaway.rhythm(releaseCount: 1, typicalGapDays: nil, daysSinceLast: 0.2, last90Days: 1).headline == "One release so far, published today.")
        #expect(Takeaway.rhythm(releaseCount: 0, typicalGapDays: nil, daysSinceLast: nil, last90Days: 0).tone == .unknown)

        let launch = Takeaway.launch(newest: "v2", downloads: 520, previous: "v1", previousDownloads: 410, days: 4.4)
        #expect(launch.spoken == "v2 started faster than v1. 520 downloads in its first 4 days. v1 had 410 by then.")
        #expect(Takeaway.launch(newest: "v2", downloads: 400, previous: "v1", previousDownloads: 410, days: 4).tone == .level)
    }

    @Test func forecasts() {
        let soon = now.addingTimeInterval(60 * 86_400)
        let t = Takeaway.forecast(perDay: 37.4, next30Days: 1_122, milestone: 25_000, milestoneDate: soon, basis: "going by the last 7 days", now: now)
        #expect(t.headline == "At this pace, it will pass \(25_000.formatted()) downloads around \(Takeaway.day(soon)).")
        #expect(t.detail?.contains("about 37 a day") == true)
        // Years away is a guess too far.
        let far = Takeaway.forecast(perDay: 2, next30Days: 60, milestone: 25_000, milestoneDate: now.addingTimeInterval(4_000 * 86_400), basis: "", now: now)
        #expect(far.headline == "At this pace, expect about 60 downloads in the next 30 days.")
        #expect(Takeaway.forecast(perDay: 0, next30Days: 0, milestone: 10, milestoneDate: nil, basis: "", now: now).tone == .unknown)
    }

    @Test func platforms() {
        #expect(Takeaway.platforms([("macOS", 78), ("Linux", 22)], unknown: "Other").headline == "Most downloads are for macOS: \(Takeaway.percent(0.78)).")
        #expect(Takeaway.platforms([("Other", 60), ("Linux", 40)], unknown: "Other").headline == "Linux is the most downloaded, with \(Takeaway.percent(0.4)).")
        #expect(Takeaway.platforms([("macOS", 5)], unknown: "Other").headline == "Every download is for macOS.")
        #expect(Takeaway.platforms([("Other", 5)], unknown: "Other").tone == .unknown)
        #expect(Takeaway.platforms([], unknown: "Other").tone == .unknown)
    }

    @Test func audience() {
        let period = "in the last 30 days"
        #expect(Takeaway.audience(.stars, total: 1_240, change: 23, period: period).headline == "23 more people starred this in the last 30 days.")
        #expect(Takeaway.audience(.stars, total: 2, change: 1, period: period).headline == "1 more person starred this in the last 30 days.")
        #expect(Takeaway.audience(.stars, total: 9, change: -2, period: period).tone == .down)
        #expect(Takeaway.audience(.stars, total: 9, change: 0, period: period).headline == "No new stars in the last 30 days.")
        // More open issues isn't good or bad news by itself.
        #expect(Takeaway.audience(.openIssues, total: 9, change: 4, period: period).tone == .level)
        #expect(Takeaway.audience(.forks, total: 1, change: nil, period: period).headline == "1 fork now.")
    }

    @Test func accountsAndTraffic() {
        #expect(Takeaway.topRepository([("a", 80), ("b", 20)], period: "this week").headline == "a brought in most of the downloads this week.")
        #expect(Takeaway.topRepository([("a", 40), ("b", 35), ("c", 25)], period: "this week").headline == "a had the most downloads this week.")
        #expect(Takeaway.topRepository([], period: "this week").headline == "No repository had new downloads this week.")
        #expect(Takeaway.views(1_024, people: 412).headline == "412 people looked at this page in the last 14 days.")
        #expect(Takeaway.clones(1, sources: 1).headline == "The code was copied once in the last 14 days.")
    }
}

@Suite("Colours that carry a meaning")
struct TokenTests {
    @Test func readableOnEveryBackground() {
        for (name, pair) in [("rise", StatusColor.rise), ("warning", StatusColor.warning), ("failure", StatusColor.failure)] {
            for background in StatusColor.lightBackgrounds {
                let ratio = StatusColor.contrast(pair.light, background)
                #expect(ratio >= 4.5, "\(name) in Light Mode is \(ratio):1")
            }
            for background in StatusColor.darkBackgrounds {
                let ratio = StatusColor.contrast(pair.dark, background)
                #expect(ratio >= 4.5, "\(name) in Dark Mode is \(ratio):1")
            }
        }
        #expect(abs(StatusColor.contrast(0xFFFFFF, 0x000000) - 21) < 0.01)
    }
}
