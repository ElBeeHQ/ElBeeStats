import Foundation

/// What the desktop widget shows for one repository. The widget reads GitHub itself (a widget can't read the app's
/// data without an App Group, which needs a signing team), and keeps its own small history to work out recent
/// downloads.
nonisolated struct WidgetSummary: Codable, Equatable, Sendable {
    let fullName: String
    /// Downloads of every published release, counting files people download (not update feeds or checksums).
    let total: Int
    let latestTag: String?
    let latestDownloads: Int
    /// Downloads in the last 24 hours and 7 days; nil until the widget's history reaches back that far.
    let lastDay: Int?
    let lastWeek: Int?
    /// Downloads on each of the last 7 days, oldest first, once there is history for them.
    let daily: [Int]
    /// When the widget's history begins.
    let trackingSince: Date
    let updatedAt: Date

    var name: String { fullName.split(separator: "/").last.map(String.init) ?? fullName }

    static let sample = WidgetSummary(fullName: "ElBeeHQ/ElBeeStats", total: 12_480, latestTag: "v1.3.0", latestDownloads: 1_920,
                                      lastDay: 164, lastWeek: 1_105, daily: [120, 141, 133, 190, 172, 185, 164],
                                      trackingSince: .distantPast, updatedAt: .now)

    struct Release: Decodable, Sendable {
        struct Asset: Decodable, Sendable {
            let name: String
            let downloadCount: Int
            enum CodingKeys: String, CodingKey { case name, downloadCount = "download_count" }
        }
        let tagName: String
        let draft: Bool
        let prerelease: Bool
        let publishedAt: Date?
        let assets: [Asset]
        enum CodingKeys: String, CodingKey { case tagName = "tag_name", draft, prerelease, publishedAt = "published_at", assets }

        var downloads: Int {
            assets.reduce(0) { $0 + (AssetClassifier.kind(of: $1.name) == .download ? $1.downloadCount : 0) }
        }
    }

    /// One reading of the total, kept by the widget between refreshes.
    struct Sample: Codable, Equatable, Sendable {
        let date: Date
        let total: Int
    }

    static let historyDays = 9.0

    /// Adds `total` to the history, keeping at most one reading per 10 minutes and dropping readings older than
    /// `historyDays`.
    static func record(_ total: Int, at now: Date, into samples: [Sample]) -> [Sample] {
        var kept = samples.filter { now.timeIntervalSince($0.date) <= historyDays * 86_400 && $0.date <= now }
        if let last = kept.last, now.timeIntervalSince(last.date) < 600 { kept.removeLast() }
        kept.append(Sample(date: now, total: total))
        return kept
    }

    /// The total at `date`: the last reading at or before it, or nil when the history starts later.
    static func total(at date: Date, in samples: [Sample]) -> Int? {
        samples.last { $0.date <= date }?.total
    }

    static func summarise(fullName: String, releases: [Release], samples: [Sample], now: Date) -> WidgetSummary {
        let published = releases.filter { !$0.draft }
        let total = published.reduce(0) { $0 + $1.downloads }
        let latest = published.filter { !$0.prerelease }.max { ($0.publishedAt ?? .distantPast) < ($1.publishedAt ?? .distantPast) }
        let day = 86_400.0
        func since(_ seconds: Double) -> Int? {
            Self.total(at: now.addingTimeInterval(-seconds), in: samples).map { max(0, total - $0) }
        }
        var daily: [Int] = []
        for d in stride(from: 7.0, to: 0, by: -1) {
            guard let start = Self.total(at: now.addingTimeInterval(-d * day), in: samples),
                  let end = Self.total(at: now.addingTimeInterval(-(d - 1) * day), in: samples) else { continue }
            daily.append(max(0, end - start))
        }
        return WidgetSummary(fullName: fullName, total: total, latestTag: latest?.tagName, latestDownloads: latest?.downloads ?? 0,
                             lastDay: since(day), lastWeek: since(7 * day), daily: daily,
                             trackingSince: samples.first?.date ?? now, updatedAt: now)
    }

    /// The line under figures that couldn't be updated: "Updated 14:05", or with the day when it isn't today.
    static func staleNote(updatedAt: Date, now: Date, calendar: Calendar = .current) -> String {
        let time = calendar.isDate(updatedAt, inSameDayAs: now)
            ? updatedAt.formatted(date: .omitted, time: .shortened)
            : updatedAt.formatted(.dateTime.day().month(.abbreviated).hour().minute())
        return "Updated \(time)"
    }

    /// `owner/repo` from what the person typed: `owner/repo`, or a GitHub link to the repository.
    static func repository(from input: String) -> String? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["https://", "http://", "www.", "github.com/"] where text.lowercased().hasPrefix(prefix) {
            text.removeFirst(prefix.count)
        }
        let parts = text.split(separator: "/").map(String.init)
        guard parts.count >= 2 else { return nil }
        let name = parts[1].hasSuffix(".git") ? String(parts[1].dropLast(4)) : parts[1]
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        guard !parts[0].isEmpty, !name.isEmpty,
              parts[0].unicodeScalars.allSatisfy(allowed.contains), name.unicodeScalars.allSatisfy(allowed.contains) else { return nil }
        return "\(parts[0])/\(name)"
    }
}
