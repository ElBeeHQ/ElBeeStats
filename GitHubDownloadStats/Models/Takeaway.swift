import Foundation

/// What a chart or a set of figures shows, in one plain sentence, with the numbers behind it.
///
/// The rules every sentence follows:
/// - Say it first, then give the numbers, so a change is never a bare percentage.
/// - Say when something isn't known yet, and when it will be.
/// - Don't overclaim: small changes are "about the same", and a rise comes "just after" a release, never "because of" it.
///
/// Pure functions over plain values, so every wording is tested (`TakeawayTests`).
nonisolated struct Takeaway: Equatable, Sendable {
    enum Tone: Sendable { case up, down, level, unknown }

    let headline: String
    let detail: String?
    let tone: Tone

    init(_ headline: String, _ detail: String? = nil, tone: Tone = .level) {
        self.headline = headline
        self.detail = detail
        self.tone = tone
    }

    /// Both sentences, for VoiceOver.
    var spoken: String { [headline, detail].compactMap { $0 }.joined(separator: " ") }
}

// MARK: - Downloads

nonisolated extension Takeaway {
    /// The busiest day of a period, and a release that came out on it or up to two days before.
    struct BusiestDay: Equatable, Sendable {
        let date: Date
        let downloads: Int
        let release: String?
        let isReleaseDay: Bool
    }

    static func downloads(_ comparison: PeriodComparison, busiest: BusiestDay? = nil) -> Takeaway {
        guard let current = comparison.current, let since = comparison.since else {
            return Takeaway("Your history starts here.",
                            "GitHub gives only a running total. ElBee Stats saves it at every refresh, so changes appear after the next one.",
                            tone: .unknown)
        }
        if current < 0 {
            return Takeaway("The total went down by \(count(-current, "download")).",
                            "That usually means a release or a file was deleted on GitHub.", tone: .down)
        }
        guard let days = comparison.days else {
            return Takeaway("\(count(current, "download")) since \(day(since)).", join("That’s when ElBee Stats started saving history.", sentence(busiest)))
        }
        let period = "in the last \(days) days"
        let before = "in the \(days) days before"

        guard let previous = comparison.previous, previous >= 0 else {
            if comparison.isPartial {
                return Takeaway("\(count(current, "new download")) since \(day(since)).",
                                join("History starts then, so this covers less than \(days) days.", comparableFrom(comparison)), tone: .unknown)
            }
            return Takeaway("\(count(current, "download")) \(comparison.startsEarly ? "since \(day(since))" : period).", join(whyNoComparison(comparison), sentence(busiest)), tone: .unknown)
        }
        if current == 0 {
            return previous == 0 ? Takeaway("No downloads \(period), and none \(before).")
                : Takeaway("No downloads \(period).", "There \(previous == 1 ? "was" : "were") \(previous.formatted()) \(before).", tone: .down)
        }
        if previous == 0 {
            return Takeaway("\(count(current, "download")) \(period), after none \(before).", sentence(busiest), tone: .up)
        }
        let change = Change(now: current, before: previous)
        // Percentages of a handful of downloads mislead, so say the difference instead.
        if max(current, previous) < 20 {
            let difference = current - previous
            let comparisonText = difference == 0 ? "the same as \(before)" : "\(abs(difference)) \(difference > 0 ? "more" : "fewer") than \(before)"
            return Takeaway("\(count(current, "download")) \(period), \(comparisonText).", sentence(busiest),
                            tone: difference == 0 ? .level : difference > 0 ? .up : .down)
        }
        return Takeaway("Downloads \(change.words(comparedWith: "the \(days) days before")).",
                        join("\(current.formatted()) \(period), \(previous.formatted()) \(before).", sentence(busiest)), tone: change.tone)
    }

    /// Two amounts compared, in words.
    struct Change: Equatable, Sendable {
        let now: Int
        let before: Int

        /// Less than a tenth either way reads as the same.
        var tone: Tone { ratio > 1.1 ? .up : ratio < 0.9 ? .down : .level }
        private var ratio: Double { Double(now) / Double(max(before, 1)) }

        func words(comparedWith other: String) -> String {
            switch ratio {
            case 2.75...: "were about \(Int(ratio.rounded()).formatted()) times as many as in \(other)"
            case 2.2..<2.75: "more than doubled compared with \(other)"
            case 1.95..<2.2: "about doubled compared with \(other)"
            case 1.75..<1.95: "nearly doubled compared with \(other)"
            case let r where r > 1.1: "went up \(percent(r - 1)) compared with \(other)"
            case 0.9...1.1: "stayed about the same as in \(other)"
            case 0.55..<0.9: "went down \(percent(1 - ratio)) compared with \(other)"
            case 0.45..<0.55: "about halved compared with \(other)"
            default: "fell by more than half compared with \(other)"
            }
        }
    }

    /// Where downloads are heading: a round number they'll pass, or how many to expect.
    static func forecast(perDay: Double, next30Days: Int, milestone: Int?, milestoneDate: Date?, basis: String, now: Date) -> Takeaway {
        guard perDay > 0, next30Days > 0 else {
            return Takeaway("No recent downloads, so there’s no pace to go by.", tone: .unknown)
        }
        let pace = "That’s about \(perDay < 10 ? perDay.formatted(.number.precision(.fractionLength(0...1))) : Int(perDay.rounded()).formatted()) a day, \(basis). A busy or quiet week would change it."
        if let milestone, let milestoneDate, milestoneDate.timeIntervalSince(now) < 365 * 86_400 {
            return Takeaway("At this pace, it will pass \(milestone.formatted()) downloads around \(day(milestoneDate)).", pace)
        }
        return Takeaway("At this pace, expect about \(count(next30Days, "download")) in the next 30 days.", pace)
    }

    /// The best day of the week, only when it clearly stands out.
    static func busiestWeekday(name: String, average: Double, typical: Double) -> Takeaway {
        guard average >= 1, average >= typical * 1.15 else {
            return Takeaway("No day of the week stands out.", "Downloads are spread fairly evenly.")
        }
        return Takeaway("\(name) is usually the busiest day.",
                        "About \(Int(average.rounded()).formatted()) downloads, against \(Int(typical.rounded()).formatted()) on an average day.")
    }
}

// MARK: - Releases and versions

nonisolated extension Takeaway {
    /// Whether people are getting the newest version. `newest` of `total` downloads in a period were of it.
    static func versions(newestTag: String, newest: Int, total: Int, period: String, ageDays: Double?) -> Takeaway {
        guard total > 0 else { return Takeaway("No downloads \(period), so there’s nothing to compare yet.", tone: .unknown) }
        let recent = ageDays.flatMap { $0 < 7 ? "\(newestTag) came out only \(ago(days: $0))." : nil }
        if newest == total { return Takeaway("Everyone who downloaded \(period) got the newest version, \(newestTag).", tone: .up) }
        let rest = recent ?? "The rest were older versions. An old link somewhere may still point to them."
        let share = Double(newest) / Double(total)
        let headline: String
        if total < 20 {
            headline = "\(newest.formatted()) of the \(total.formatted()) downloads \(period) \(newest == 1 ? "was" : "were") the newest version, \(newestTag)."
        } else {
            headline = "\(fraction(share)) downloads \(period) were the newest version, \(newestTag)."
        }
        return Takeaway(headline, rest)
    }

    static func mostDownloadedRelease(top: String, downloads: Int, newest: String?, newestAgeDays: Double?) -> Takeaway {
        guard downloads > 0 else { return Takeaway("No release has been downloaded yet.", tone: .unknown) }
        let detail: String? = if let newest, newest != top, let newestAgeDays {
            "Older releases have had longer to collect downloads. The newest, \(newest), came out \(ago(days: newestAgeDays))."
        } else { nil }
        return Takeaway("\(top) is the most downloaded release so far, with \(downloads.formatted()).", detail)
    }

    static func rhythm(releaseCount: Int, typicalGapDays: Double?, daysSinceLast: Double?, last90Days: Int) -> Takeaway {
        guard releaseCount > 0, let daysSinceLast else { return Takeaway("No releases have been published yet.", tone: .unknown) }
        guard let gap = typicalGapDays else { return Takeaway("One release so far, published \(ago(days: daysSinceLast)).") }
        let often = gap < 1.5 ? "about every day" : "about every \(Int(gap.rounded()).formatted()) days"
        let late = daysSinceLast > max(gap * 2, 30)
        let recent = last90Days == 0 ? "None in the last 90 days." : "\(count(last90Days, "release")) in the last 90 days."
        return Takeaway("A new release usually comes out \(often).",
                        "The last one was \(ago(days: daysSinceLast))\(late ? ", longer than usual" : ""). \(recent)")
    }

    /// The newest release's start against the one before it, at the same age.
    static func launch(newest: String, downloads: Int, previous: String, previousDownloads: Int, days: Double) -> Takeaway {
        let age = days < 1.5 ? "day" : "\(Int(days.rounded(.down)).formatted()) days"
        let numbers = "\(downloads.formatted()) downloads in its first \(age). \(previous) had \(previousDownloads.formatted()) by then."
        switch Change(now: downloads, before: previousDownloads).tone {
        case .up: return Takeaway("\(newest) started faster than \(previous).", numbers, tone: .up)
        case .down: return Takeaway("\(newest) started more slowly than \(previous).", numbers, tone: .down)
        default: return Takeaway("\(newest) started about the same as \(previous).", numbers)
        }
    }

    static func installs(new: Int, updates: Int) -> Takeaway {
        guard new + updates > 0 else { return Takeaway("No downloads to split yet.", tone: .unknown) }
        let share = Double(new) / Double(new + updates)
        let detail = "\(new.formatted()) new installs, \(updates.formatted()) updates."
        if share > 0.45, share < 0.55 { return Takeaway("New installs and updates are about equal.", detail) }
        return share >= 0.55
            ? Takeaway("Most downloads are new installs.", detail)
            : Takeaway("Most downloads are existing copies updating themselves.", detail)
    }

    /// Which system most downloads are for. `slices` most first; `unknown` is the name for files that don't say.
    static func platforms(_ slices: [(name: String, downloads: Int)], unknown: String) -> Takeaway {
        let total = slices.reduce(0) { $0 + $1.downloads }
        guard total > 0 else { return Takeaway("No downloads to break down yet.", tone: .unknown) }
        let known = slices.filter { $0.name != unknown }
        guard let top = known.first else {
            return Takeaway("The file names don’t say which system they’re for.", tone: .unknown)
        }
        let share = Double(top.downloads) / Double(total)
        let second = known.dropFirst().first.map { "\($0.name) is next, with \(percent(Double($0.downloads) / Double(total)))." }
        if known.count == 1, share > 0.995 { return Takeaway("Every download is for \(top.name).") }
        return share > 0.5
            ? Takeaway("Most downloads are for \(top.name): \(percent(share)).", second)
            : Takeaway("\(top.name) is the most downloaded, with \(percent(share)).", second)
    }
}

// MARK: - Audience

nonisolated extension Takeaway {
    /// What a community figure counts, and what GitHub's word for it means.
    enum Audience: Sendable {
        case stars, forks, watchers, openIssues

        var meaning: String {
            switch self {
            case .stars: "A star is GitHub’s version of a bookmark."
            case .forks: "A fork is someone’s own copy of the code, often made to change it."
            case .watchers: "Watchers get a message from GitHub when something happens here."
            case .openIssues: "Problems, requests and pull requests (suggested changes) that are still open. GitHub counts them together."
            }
        }

        fileprivate var noun: String {
            switch self {
            case .stars: "star"
            case .forks: "fork"
            case .watchers: "watcher"
            case .openIssues: "open issue or pull request"
            }
        }
    }

    /// `change` over `period` ("in the last 30 days"); nil when history is too short.
    static func audience(_ kind: Audience, total: Int, change: Int?, period: String) -> Takeaway {
        guard let change else {
            return Takeaway("\(plural(total, kind)) now.", "\(kind.meaning) Changes appear once there’s more history.", tone: .unknown)
        }
        let detail = "That makes \(total.formatted()). \(kind.meaning)"
        if change == 0 {
            let none = switch kind {
            case .stars: "No new stars"
            case .forks: "No new forks"
            case .watchers: "No new watchers"
            case .openIssues: "No change in open issues and pull requests"
            }
            return Takeaway("\(none) \(period).", "The total is \(total.formatted()). \(kind.meaning)")
        }
        let n = abs(change), more = change > 0
        let headline = switch kind {
        case .stars: more ? "\(n.formatted()) more \(n == 1 ? "person" : "people") starred this \(period)." : "\(count(n, "star")) fewer \(period)."
        case .forks: more ? "\(count(n, "new fork")) \(period)." : "\(count(n, "fork")) fewer \(period)."
        case .watchers: more ? "\(n.formatted()) more \(n == 1 ? "person is" : "people are") watching this \(period)." : "\(count(n, "watcher")) fewer \(period)."
        case .openIssues: "\(n.formatted()) \(more ? "more" : "fewer") open issues and pull requests \(period)."
        }
        // More open issues is neither good nor bad news on its own.
        return Takeaway(headline, detail, tone: kind == .openIssues ? .level : more ? .up : .down)
    }

    static func views(_ views: Int, people: Int) -> Takeaway {
        guard views > 0 else { return Takeaway("No one looked at this page in the last 14 days.") }
        return Takeaway("\(people.formatted()) \(people == 1 ? "person" : "people") looked at this page in the last 14 days.",
                        "\(count(views, "view")) in all. GitHub keeps only 14 days, so ElBee Stats saves the older ones.")
    }

    static func clones(_ clones: Int, sources: Int) -> Takeaway {
        guard clones > 0 else { return Takeaway("No one copied the code in the last 14 days.") }
        return Takeaway("The code was copied \(clones == 1 ? "once" : "\(clones.formatted()) times") in the last 14 days.",
                        "By \(sources.formatted()) different \(sources == 1 ? "person or system" : "people or systems"). GitHub calls this cloning, and automatic builds do it too.")
    }

    private static func plural(_ n: Int, _ kind: Audience) -> String {
        switch kind {
        case .openIssues: "\(n.formatted()) open issues and pull requests"
        default: count(n, kind.noun)
        }
    }
}

// MARK: - Accounts

nonisolated extension Takeaway {
    /// Which repository brought in most of an account's new downloads. `repositories` most first.
    static func topRepository(_ repositories: [(name: String, downloads: Int)], period: String) -> Takeaway {
        let total = repositories.reduce(0) { $0 + $1.downloads }
        guard total > 0, let top = repositories.first else { return Takeaway("No repository had new downloads \(period).") }
        let share = Double(top.downloads) / Double(total)
        let numbers = "\(top.downloads.formatted()) of \(total.formatted())."
        if share == 1 { return Takeaway("All new downloads \(period) were of \(top.name).") }
        return share > 0.5
            ? Takeaway("\(top.name) brought in most of the downloads \(period).", numbers)
            : Takeaway("\(top.name) had the most downloads \(period).", numbers)
    }
}

// MARK: - Words

nonisolated extension Takeaway {
    /// "1 download", "2,486 downloads".
    static func count(_ n: Int, _ noun: String) -> String { "\(n.formatted()) \(noun)\(n == 1 ? "" : "s")" }

    static func percent(_ value: Double) -> String { value.formatted(.percent.precision(.fractionLength(0))) }

    /// "24 December", in the person's own order.
    static func day(_ date: Date) -> String { date.formatted(.dateTime.day().month(.wide)) }

    /// "today", "yesterday", "12 days ago".
    static func ago(days: Double) -> String {
        switch Int(days.rounded(.down)) {
        case ...0: "today"
        case 1: "yesterday"
        case let n: "\(n.formatted()) days ago"
        }
    }

    /// "1 in 7", "6 in 10", "About half of", "Nearly all": easier to picture than a percentage.
    static func fraction(_ share: Double) -> String {
        if share >= 0.02 && share < 0.275 { return "1 in \(Int((1 / share).rounded()))" }
        return switch Int((share * 10).rounded()) {
        case ...0: "Almost none of the"
        case 5: "About half of the"
        case 10...: "Nearly all"
        case let n: "\(n) in 10"
        }
    }

    private static func join(_ parts: String?...) -> String? {
        let text = parts.compactMap { $0 }.joined(separator: " ")
        return text.isEmpty ? nil : text
    }

    private static func sentence(_ busiest: BusiestDay?) -> String? {
        guard let busiest else { return nil }
        let release = busiest.release.map { busiest.isReleaseDay ? ", the day \($0) came out" : ", just after \($0) came out" } ?? ""
        return "The busiest day was \(day(busiest.date))\(release)."
    }

    private static func comparableFrom(_ comparison: PeriodComparison) -> String? {
        guard case .tooRecent(let date) = comparison.missing, let days = comparison.days else { return nil }
        return "A comparison with the \(days) days before appears on \(day(date))."
    }

    private static func whyNoComparison(_ comparison: PeriodComparison) -> String? {
        comparison.missing == .gap
            ? "There’s nothing fair to compare with, because ElBee Stats wasn’t refreshing for part of the time."
            : comparableFrom(comparison)
    }
}
