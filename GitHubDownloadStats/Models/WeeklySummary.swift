import Foundation

/// The Monday summary: downloads in the last 7 days against the 7 days before, across every tracked repository,
/// built from the snapshots each refresh records.
struct WeeklySummary: Equatable {
    struct RepositoryWeek: Equatable {
        let name: String
        let thisWeek: Int
        /// Nil when history doesn't reach back two weeks.
        let lastWeek: Int?
    }

    /// One repository's history: cumulative totals at each snapshot, oldest first.
    struct Input {
        let name: String
        let points: [(date: Date, total: Int)]
    }

    let thisWeek: Int
    /// Nil unless every counted repository has two weeks of history.
    let lastWeek: Int?
    /// Repositories with downloads this week, most first.
    let top: [RepositoryWeek]

    /// Nil when no repository has a week of history yet.
    init?(_ inputs: [Input], now: Date) {
        let weekAgo = now.addingTimeInterval(-7 * 86_400)
        let twoWeeksAgo = now.addingTimeInterval(-14 * 86_400)
        func value(_ points: [(date: Date, total: Int)], at date: Date) -> Int? {
            points.last { $0.date <= date }?.total
        }
        var weeks: [RepositoryWeek] = []
        for input in inputs {
            guard let latest = input.points.last?.total, let then = value(input.points, at: weekAgo) else { continue }
            let before = value(input.points, at: twoWeeksAgo).map { then - $0 }
            weeks.append(RepositoryWeek(name: input.name, thisWeek: max(latest - then, 0), lastWeek: before.map { max($0, 0) }))
        }
        guard !weeks.isEmpty else { return nil }
        thisWeek = weeks.reduce(0) { $0 + $1.thisWeek }
        lastWeek = weeks.allSatisfy { $0.lastWeek != nil } ? weeks.reduce(0) { $0 + ($1.lastWeek ?? 0) } : nil
        top = weeks.filter { $0.thisWeek > 0 }.sorted { $0.thisWeek > $1.thisWeek }
    }

    var title: String { "Your week: \(thisWeek.formatted()) download\(thisWeek == 1 ? "" : "s")" }

    var body: String {
        var parts: [String] = []
        if let lastWeek {
            if lastWeek == 0 {
                parts.append(thisWeek == 0 ? "None last week either." : "Up from none the week before.")
            } else {
                let change = Double(thisWeek - lastWeek) / Double(lastWeek)
                let percent = abs(change).formatted(.percent.precision(.fractionLength(0)))
                parts.append(change == 0 ? "The same as the week before."
                             : "\(change > 0 ? "Up" : "Down") \(percent) on the week before (\(lastWeek.formatted())).")
            }
        }
        if !top.isEmpty {
            parts.append("Top: " + top.prefix(3).map { "\($0.name) \($0.thisWeek.signedFormatted)" }.joined(separator: ", ") + ".")
        }
        return parts.joined(separator: " ")
    }

    /// When this week's summary is due: Monday at 9:00, local time.
    static func dueDate(forWeekContaining now: Date, calendar base: Calendar = .current) -> Date {
        var calendar = base
        calendar.firstWeekday = 2 // Monday
        let monday = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? now
        return calendar.date(byAdding: .hour, value: 9, to: monday) ?? monday
    }
}
