// Demo mode is compiled only with the DEMO condition (Debug builds and Scripts/make-demo-app.sh), never into a release.
#if DEMO
import Foundation

/// Made-up repositories for demo mode and website screenshots: generic names, no real users, projects or brands.
/// Everything is deterministic, so the app's demo store and the widget render tell the same story, and download
/// counts only ever grow with time.
nonisolated enum DemoCatalogue {
    struct Asset: Sendable {
        let name: String
        /// Share of the release's downloads.
        let share: Double
        let size: Int
    }

    struct Release: Sendable {
        let tag: String
        /// Days before now that it was published.
        let daysAgo: Int
        /// Launch downloads (spread over the first few days) and daily downloads while it's the newest release.
        let launch: Double
        let daily: Double
        var prerelease = false
        let assets: [Asset]
    }

    struct Repo: Sendable {
        let owner: String
        let name: String
        let description: String
        let createdDaysAgo: Int
        let stars: Int
        let forks: Int
        let watchers: Int
        let openIssues: Int
        let license: String
        let releases: [Release]
        var fullName: String { "\(owner)/\(name)" }
    }

    static let organisation = "example-org"

    static let repos: [Repo] = [
        Repo(owner: "example-org", name: "media-player", description: "A small, fast media player for the Mac.",
             createdDaysAgo: 330, stars: 1_240, forks: 86, watchers: 31, openIssues: 14, license: "MIT",
             releases: [("v1.0.0", 300, 420, 6), ("v1.1.0", 255, 360, 6), ("v1.2.0", 210, 520, 7), ("v1.3.0", 170, 470, 8),
                        ("v1.4.0", 130, 720, 9), ("v1.4.1", 118, 260, 9), ("v1.5.0", 88, 930, 11), ("v1.6.0", 60, 820, 12),
                        ("v1.6.1", 47, 310, 12), ("v1.7.0", 30, 1_150, 14), ("v1.8.0", 12, 1_320, 16), ("v1.8.1", 4, 520, 18)]
                .map { tag, days, launch, daily in
                    let v = tag.dropFirst()
                    return Release(tag: tag, daysAgo: days, launch: launch, daily: daily, assets: [
                        Asset(name: "MediaPlayer-\(v).dmg", share: 0.56, size: 48_200_000),
                        Asset(name: "MediaPlayer-\(v).zip", share: 0.44, size: 46_900_000),
                    ])
                }),
        Repo(owner: "example-org", name: "menu-tool", description: "Handy shortcuts that live in the menu bar.",
             createdDaysAgo: 240, stars: 312, forks: 19, watchers: 9, openIssues: 5, license: "Apache-2.0",
             releases: [("v0.9.0", 200, 90, 1), ("v1.0.0", 160, 260, 2), ("v1.1.0", 110, 190, 2),
                        ("v1.2.0", 70, 230, 3), ("v1.2.1", 40, 120, 3), ("v1.3.0", 9, 310, 4)]
                .map { tag, days, launch, daily in
                    let v = tag.dropFirst()
                    return Release(tag: tag, daysAgo: days, launch: launch, daily: daily, assets: [
                        Asset(name: "MenuTool-\(v).dmg", share: 0.6, size: 8_400_000),
                        Asset(name: "MenuTool-\(v).zip", share: 0.4, size: 8_100_000),
                    ])
                }),
        Repo(owner: "sample-user", name: "cli-kit", description: "Building blocks for friendly command-line tools.",
             createdDaysAgo: 310, stars: 684, forks: 41, watchers: 17, openIssues: 9, license: "MIT",
             releases: [("v0.4.0", 280, 110, 2), ("v0.5.0", 230, 140, 2), ("v0.6.0", 190, 160, 3), ("v0.7.0", 150, 180, 3),
                        ("v0.8.0", 120, 200, 4), ("v0.9.0", 90, 230, 4), ("v1.0.0", 55, 640, 6), ("v1.0.1", 41, 210, 6),
                        ("v1.1.0", 20, 380, 7), ("v1.2.0-beta.1", 6, 90, 2)]
                .map { tag, days, launch, daily in
                    let v = tag.dropFirst()
                    return Release(tag: tag, daysAgo: days, launch: launch, daily: daily, prerelease: tag.contains("beta"), assets: [
                        Asset(name: "cli-kit-\(v)-darwin-arm64.tar.gz", share: 0.34, size: 5_600_000),
                        Asset(name: "cli-kit-\(v)-darwin-x86_64.tar.gz", share: 0.14, size: 5_900_000),
                        Asset(name: "cli-kit-\(v)-linux-x86_64.tar.gz", share: 0.31, size: 5_800_000),
                        Asset(name: "cli-kit-\(v)-windows-x86_64.zip", share: 0.21, size: 6_200_000),
                        Asset(name: "checksums.txt", share: 0.08, size: 420),
                    ])
                }),
        // Many small releases, so the Downloads per Release chart has more than fit and scrolls.
        Repo(owner: "example-org", name: "photo-tidy", description: "Sorts and renames photo folders by date.",
             createdDaysAgo: 420, stars: 96, forks: 7, watchers: 4, openIssues: 3, license: "MIT",
             releases: (0..<32).map { i in
                 let minor = 30 + i / 8, patch = i % 8 + 1
                 return (String(format: "v0.%d.%02d", minor, patch), 400 - i * 12 - (i % 3), 40.0 + Double((i * 37) % 60), 1.0)
             }
                .map { tag, days, launch, daily in
                    let v = tag.dropFirst()
                    return Release(tag: tag, daysAgo: days, launch: launch, daily: daily, assets: [
                        Asset(name: "PhotoTidy-\(v).dmg", share: 0.45, size: 12_300_000),
                        Asset(name: "PhotoTidy-\(v).zip", share: 0.55, size: 11_900_000),
                    ])
                }),
    ]

    // MARK: Downloads over time

    /// A stable pseudo-random number in 0..<1 for `seed`.
    static func noise(_ seed: Int) -> Double {
        var x = UInt64(bitPattern: Int64(seed)) &* 0x9E37_79B9_7F4A_7C15
        x ^= x >> 30; x = x &* 0xBF58_476D_1CE4_E5B9
        x ^= x >> 27; x = x &* 0x94D0_49BB_1331_11EB
        x ^= x >> 31
        return Double(x % 10_000) / 10_000
    }

    /// Downloads on each day since the release was published, day 0 first.
    static func dailyDownloads(_ repo: Repo, _ index: Int) -> [Double] {
        let release = repo.releases[index]
        let next = repo.releases.dropFirst(index + 1).first { !$0.prerelease }?.daysAgo
        let seed = repo.name.unicodeScalars.reduce(0) { $0 &* 31 &+ Int($1.value) } &+ index &* 7_919
        return (0...release.daysAgo).map { age in
            let launch = release.launch * (exp(-Double(age) / 3) - exp(-Double(age + 1) / 3))
            let isNewest = next.map { release.daysAgo - age > $0 } ?? true
            let tail = release.daily * (isNewest ? 1 : 0.06)
            let weekday = (release.daysAgo - age) % 7
            let weekend = weekday == 1 || weekday == 2 ? 0.75 : 1
            return (launch + tail * weekend) * (0.7 + 0.6 * noise(seed &+ age))
        }
    }

    /// A release's downloads (all counted assets together) `daysAgo` days before `now`, interpolated within the day.
    static func downloads(_ repo: Repo, _ index: Int, daysAgo: Double) -> Double {
        let release = repo.releases[index]
        let age = Double(release.daysAgo) - daysAgo
        guard age > 0 else { return 0 }
        let days = dailyDownloads(repo, index)
        let whole = min(Int(age), days.count)
        var total = days.prefix(whole).reduce(0, +)
        if whole < days.count { total += days[whole] * (age - Double(whole)) }
        return total
    }

    /// Each asset's download count `daysAgo` days before now, in release then asset order.
    static func assetCounts(_ repo: Repo, daysAgo: Double) -> [[Int]] {
        repo.releases.indices.map { i in
            let total = downloads(repo, i, daysAgo: daysAgo)
            return repo.releases[i].assets.map { Int((total * $0.share).rounded(.down)) }
        }
    }

    /// Stars `daysAgo` days before now: slow growth with a bump after each release.
    static func stars(_ repo: Repo, daysAgo: Double) -> Int {
        let life = Double(repo.createdDaysAgo)
        let age = max(0, life - daysAgo)
        var weight = age / life
        for r in repo.releases {
            let since = Double(r.daysAgo) - daysAgo
            if since > 0 { weight += 0.03 * min(1, since / 4) }
        }
        let maxWeight = 1 + 0.03 * Double(repo.releases.count)
        return Int((Double(repo.stars) * weight / maxWeight).rounded())
    }

    // MARK: Widget

    /// The widget's view of `repo`: releases now, and readings every hour over the widget's history window.
    static func widgetSummary(for repo: Repo, now: Date) -> WidgetSummary {
        let counts = assetCounts(repo, daysAgo: 0)
        let releases = repo.releases.enumerated().map { i, r in
            WidgetSummary.Release(tagName: r.tag, draft: false, prerelease: r.prerelease,
                                  publishedAt: now.addingTimeInterval(-Double(r.daysAgo) * 86_400),
                                  assets: zip(r.assets, counts[i]).map { .init(name: $0.name, downloadCount: $1) })
        }
        let hours = Int(WidgetSummary.historyDays * 24) - 1
        let samples = stride(from: hours, through: 0, by: -1).map { h -> WidgetSummary.Sample in
            let total = assetCounts(repo, daysAgo: Double(h) / 24).enumerated().reduce(0) { sum, item in
                sum + zip(repo.releases[item.offset].assets, item.element)
                    .reduce(0) { $0 + (AssetClassifier.kind(of: $1.0.name) == .download ? $1.1 : 0) }
            }
            return WidgetSummary.Sample(date: now.addingTimeInterval(-Double(h) * 3_600), total: total)
        }
        return WidgetSummary.summarise(fullName: repo.fullName, releases: releases, samples: samples, now: now)
    }
}
#endif
