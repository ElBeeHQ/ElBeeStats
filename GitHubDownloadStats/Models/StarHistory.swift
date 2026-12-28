import Foundation

/// Stars reached by a date.
nonisolated struct StarPoint: Codable, Equatable, Sendable, Identifiable {
    let date: Date
    let stars: Int
    var id: Date { date }
}

/// Rebuilds a repository's star history from GitHub's stargazer list, which is ordered oldest first and dated.
/// Small repositories are read in full; larger ones are sampled (the first star on evenly spaced pages), as GitHub
/// serves at most 400 pages and each page costs a request.
nonisolated enum StarHistory {
    static let pageSize = 100
    static let maxPages = 400
    /// Pages read for a large repository.
    static let samplePages = 24

    /// Which pages to read for a repository with `stars` stars: all of them, or an even sample including the
    /// first and last reachable page.
    static func pagesToFetch(stars: Int) -> [Int] {
        let total = min(Int((Double(stars) / Double(pageSize)).rounded(.up)), maxPages)
        guard total > 0 else { return [] }
        if total <= samplePages { return Array(1...total) }
        let step = Double(total - 1) / Double(samplePages - 1)
        return Array(Set((0..<samplePages).map { 1 + Int((Double($0) * step).rounded()) })).sorted()
    }

    /// Points from fetched pages: every star (one point per day) when `complete`, else one point per sampled page,
    /// the count reached at its first star. Ends with today's total, so the line reaches the current count.
    static func points(pages: [Int: [Date]], complete: Bool, currentStars: Int, now: Date) -> [StarPoint] {
        var points: [StarPoint] = []
        if complete {
            let dates = pages.keys.sorted().flatMap { pages[$0] ?? [] }
            var byDay: [Date: Int] = [:]
            for (index, date) in dates.enumerated() { byDay[Calendar.current.startOfDay(for: date)] = index + 1 }
            points = byDay.map { StarPoint(date: $0.key, stars: $0.value) }.sorted { $0.date < $1.date }
        } else {
            for page in pages.keys.sorted() {
                guard let first = pages[page]?.first else { continue }
                points.append(StarPoint(date: first, stars: (page - 1) * pageSize + 1))
            }
        }
        if let last = points.last, last.date < now {
            points.append(StarPoint(date: now, stars: max(currentStars, last.stars)))
        }
        return points
    }
}
