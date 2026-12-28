import Foundation
import Testing
@testable import ElBee_Stats

@Suite("Weekly summary")
struct WeeklySummaryTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    func daysAgo(_ d: Double) -> Date { now.addingTimeInterval(-d * 86_400) }

    @Test func comparesWithTheWeekBefore() throws {
        let summary = try #require(WeeklySummary([
            .init(name: "ElBeePlayer", points: [(daysAgo(15), 1_000), (daysAgo(8), 1_100), (daysAgo(1), 1_250)]),
            .init(name: "ElBeeStats", points: [(daysAgo(14.5), 10), (daysAgo(7.5), 20), (now, 70)]),
        ], now: now))
        #expect(summary.thisWeek == 150 + 50)
        #expect(summary.lastWeek == 100 + 10)
        #expect(summary.top.map(\.name) == ["ElBeePlayer", "ElBeeStats"])
        #expect(summary.body.hasPrefix("Up 82% on the week before (110)."))
        #expect(summary.body.contains("Top: ElBeePlayer +150, ElBeeStats +50."))
    }

    @Test func leavesOutComparisonWithoutTwoWeeks() throws {
        let summary = try #require(WeeklySummary([
            .init(name: "A", points: [(daysAgo(8), 5), (now, 9)]),
        ], now: now))
        #expect(summary.thisWeek == 4)
        #expect(summary.lastWeek == nil)
        #expect(summary.body == "Top: A +4.")
    }

    @Test func needsAWeekOfHistory() {
        #expect(WeeklySummary([.init(name: "A", points: [(daysAgo(3), 5), (now, 9)])], now: now) == nil)
    }

    @Test func dueOnMondayAtNine() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        // Wednesday 19 November 2026, 14:00 London time.
        let wednesday = calendar.date(from: DateComponents(year: 2026, month: 11, day: 19, hour: 14))!
        let due = WeeklySummary.dueDate(forWeekContaining: wednesday, calendar: calendar)
        #expect(calendar.dateComponents([.year, .month, .day, .hour, .weekday], from: due)
                == DateComponents(year: 2026, month: 11, day: 16, hour: 9, weekday: 2))
    }
}
