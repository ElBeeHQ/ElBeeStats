import Foundation

/// How far back a repository's charts and figures look. One choice for the whole page, kept between launches.
nonisolated enum StatsRange: Int, CaseIterable, Identifiable, Sendable {
    case week = 7, month = 30, quarter = 90, year = 365, all = 0

    var id: Int { rawValue }
    /// nil for the whole history.
    var days: Int? { self == .all ? nil : rawValue }

    var title: String {
        switch self {
        case .week: "7 days"
        case .month: "30 days"
        case .quarter: "90 days"
        case .year: "1 year"
        case .all: "All"
        }
    }

    /// "in the last 30 days", for the end of a sentence.
    var inThePeriod: String { days.map { "in the last \($0) days" } ?? "in all" }

    /// The first moment the range covers, or nil for everything.
    func start(now: Date) -> Date? { days.map { now.addingTimeInterval(-Double($0) * 86_400) } }
}

/// Downloads in a period against the same number of days before it, from saved history. Says when there's nothing
/// fair to compare with, instead of comparing periods of different lengths.
nonisolated struct PeriodComparison: Equatable, Sendable {
    /// The running total at a moment.
    struct Point: Equatable, Sendable {
        let date: Date
        let total: Int
    }

    /// Why there's no `previous` figure.
    enum Missing: Equatable, Sendable {
        /// History starts too recently; a comparison is possible from this date.
        case tooRecent(comparableFrom: Date)
        /// Nothing was saved around the start of one of the periods, so they'd differ in length.
        case gap
        /// The whole history is showing, so there's nothing before it.
        case wholeHistory
    }

    /// nil for the whole history.
    let days: Int?
    /// nil until there are two saved points.
    let current: Int?
    let previous: Int?
    let missing: Missing?
    /// History doesn't reach back the whole period, so `current` covers less.
    let isPartial: Bool
    /// When `current` starts counting.
    let since: Date?
    /// Nothing was saved near the start of the period, so `current` goes back further than it and is best described
    /// by its date.
    var startsEarly = false

    /// A saved point this far from where a period should start still makes a fair comparison.
    static func tolerance(days: Int) -> TimeInterval { max(1, Double(days) * 0.15) * 86_400 }

    /// `points` oldest first.
    static func make(points: [Point], range: StatsRange, now: Date) -> PeriodComparison {
        guard let first = points.first, let last = points.last, points.count >= 2 else {
            return PeriodComparison(days: range.days, current: nil, previous: nil, missing: nil, isPartial: false, since: nil)
        }
        guard let days = range.days else {
            return PeriodComparison(days: nil, current: last.total - first.total, previous: nil, missing: .wholeHistory,
                                    isPartial: false, since: first.date)
        }
        let window = Double(days) * 86_400
        let times = points.map(\.date)
        guard let base = SnapshotWindow.baselineIndex(times: times, window: window, now: now) else {
            return PeriodComparison(days: days, current: nil, previous: nil, missing: nil, isPartial: false, since: nil)
        }
        let start = points[base.index]
        let current = last.total - start.total
        let tolerance = tolerance(days: days)
        let startsEarly = now.addingTimeInterval(-window).timeIntervalSince(start.date) > tolerance

        func result(previous: Int?, missing: Missing?) -> PeriodComparison {
            PeriodComparison(days: days, current: current, previous: previous, missing: missing,
                             isPartial: base.isPartial, since: start.date, startsEarly: startsEarly)
        }
        let comparableFrom = first.date.addingTimeInterval(2 * window)
        guard comparableFrom <= now else { return result(previous: nil, missing: .tooRecent(comparableFrom: comparableFrom)) }

        guard let before = SnapshotWindow.baselineIndex(times: times, window: 2 * window, now: now), !before.isPartial,
              now.timeIntervalSince(last.date) <= tolerance,
              !startsEarly,
              now.addingTimeInterval(-2 * window).timeIntervalSince(points[before.index].date) <= tolerance else {
            return result(previous: nil, missing: .gap)
        }
        return result(previous: start.total - points[before.index].total, missing: nil)
    }
}
