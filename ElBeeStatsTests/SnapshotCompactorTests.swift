import Foundation
import Testing
@testable import ElBee_Stats

@Suite("Snapshot clean-up")
struct SnapshotCompactorTests {
    let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    /// A snapshot every 15 minutes for 200 days.
    var timestamps: [Date] {
        stride(from: 200.0 * 86_400, through: 0, by: -900).map { now.addingTimeInterval(-$0) }
    }

    private func age(_ d: Date) -> Double { now.timeIntervalSince(d) / 86_400 }

    @Test func keepsTieredResolution() {
        let ts = timestamps
        let removed = Set(SnapshotCompactor.indicesToRemove(ts, now: now, calendar: calendar))
        let kept = ts.indices.filter { !removed.contains($0) }.map { ts[$0] }

        #expect(kept.first == ts.first)
        #expect(kept.last == ts.last)
        // Everything from the last week is kept.
        #expect(kept.filter { age($0) <= 7 }.count == ts.filter { age($0) <= 7 }.count)
        // About one per hour between 7 and 90 days.
        let hourly = kept.filter { age($0) > 7 && age($0) <= 90 }.count
        #expect(abs(hourly - 83 * 24) <= 2)
        // About one per day beyond 90 days (plus the always-kept first snapshot).
        let daily = kept.filter { age($0) > 90 }.count
        #expect(abs(daily - 110) <= 2)
    }

    @Test func isIdempotent() {
        let ts = timestamps
        let removed = Set(SnapshotCompactor.indicesToRemove(ts, now: now, calendar: calendar))
        let kept = ts.indices.filter { !removed.contains($0) }.map { ts[$0] }
        #expect(SnapshotCompactor.indicesToRemove(kept, now: now, calendar: calendar).isEmpty)
    }

    @Test func leavesSmallHistoriesAlone() {
        let old = [now.addingTimeInterval(-400 * 86_400), now.addingTimeInterval(-399 * 86_400)]
        #expect(SnapshotCompactor.indicesToRemove(old, now: now, calendar: calendar).isEmpty)
        #expect(SnapshotCompactor.indicesToRemove([], now: now, calendar: calendar).isEmpty)
    }

    @Test func keepsLastSnapshotOfEachOldDay() {
        let day = calendar.startOfDay(for: now.addingTimeInterval(-120 * 86_400))
        let ts = [now.addingTimeInterval(-300 * 86_400)]
            + [1, 6, 18, 23].map { day.addingTimeInterval(Double($0) * 3600) }
            + [now]
        let removed = SnapshotCompactor.indicesToRemove(ts, now: now, calendar: calendar)
        #expect(removed == [1, 2, 3]) // the 23:00 snapshot (index 4) survives
    }
}
