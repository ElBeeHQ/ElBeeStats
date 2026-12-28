// Demo mode is compiled only with the DEMO condition (Debug builds and Scripts/make-demo-app.sh), never into a release.
#if DEMO
import AppKit
import Foundation
import SwiftData

/// Demo mode (`ELBEE_STATS_DEMO=1`): fills the in-memory store with made-up repositories (`DemoCatalogue`) and their
/// history, for website screenshots. Nothing is fetched from GitHub, nothing is saved and no settings are written.
extension AppModel {
    func loadDemoData() async {
        guard AppEnvironment.isDemo else { return }
        // `ELBEE_STATS_DEMO_APPEARANCE=light|dark` picks the app's own appearance for screenshots, leaving the
        // system's alone.
        switch ProcessInfo.processInfo.environment["ELBEE_STATS_DEMO_APPEARANCE"] {
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        default: break
        }
        listenForDemoCommands()
        seedDemoStore(now: .now)
        // A healthy-looking quota for the toolbar; demo mode never asks GitHub for the real one.
        rateLimit.limit = 5_000
        rateLimit.remaining = 4_862
        rateLimit.used = 138
        rateLimit.reset = .now.addingTimeInterval(41 * 60)
        rateLimit.updatedAt = .now
        rateLimit.isAuthenticated = true
    }

    /// Inserts the made-up repositories into `context` (an in-memory store: demo mode or a test).
    func seedDemoStore(now: Date) {
        let day = 86_400.0
        func ago(_ days: Double) -> Date { now.addingTimeInterval(-days * day) }

        let org = TrackedAccount(login: DemoCatalogue.organisation, accountType: "Organization")
        org.displayName = "Example Org"
        org.htmlURL = "https://github.com/\(DemoCatalogue.organisation)"
        org.addedAt = ago(46)
        org.lastSyncedAt = ago(0.1)
        context.insert(org)

        for (r, demo) in DemoCatalogue.repos.enumerated() {
            let repo = TrackedRepository(owner: demo.owner, name: demo.name)
            context.insert(repo)
            if demo.owner == org.login { repo.account = org }
            repo.addedAt = ago(46)
            repo.lastRefreshedAt = ago(4.0 / 1_440)
            repo.githubID = 100_000 + r
            repo.repoDescription = demo.description
            repo.htmlURL = "https://github.com/\(demo.fullName)"
            repo.stargazersCount = demo.stars
            repo.forksCount = demo.forks
            repo.watchersCount = demo.stars
            repo.subscribersCount = demo.watchers
            repo.openIssuesCount = demo.openIssues
            repo.defaultBranch = "main"
            repo.pushedAt = ago(0.3 + Double(r))
            repo.licenseName = demo.license == "MIT" ? "MIT License" : "Apache License 2.0"
            repo.licenseSPDX = demo.license
            repo.visibility = "public"

            // Releases and assets as they stand now.
            let counts = DemoCatalogue.assetCounts(demo, daysAgo: 0)
            var assetIDs: [[Int]] = []
            for (i, rel) in demo.releases.enumerated() {
                let published = ago(Double(rel.daysAgo))
                let release = ReleaseRecord(releaseID: (r + 1) * 10_000 + i, tagName: rel.tag, targetCommitish: "main",
                                            createdAt: published, prerelease: rel.prerelease, draft: false,
                                            htmlURL: "https://github.com/\(demo.fullName)/releases/tag/\(rel.tag)")
                release.publishedAt = published
                release.name = rel.tag
                release.body = rel.prerelease ? "A preview of the next release. Please report anything odd."
                                              : "Fixes and small improvements. Thanks to everyone who reported issues."
                context.insert(release)
                release.repository = repo
                var ids: [Int] = []
                for (a, asset) in rel.assets.enumerated() {
                    let id = (r + 1) * 1_000_000 + i * 100 + a
                    let ext = asset.name.hasSuffix(".dmg") ? "application/x-apple-diskimage"
                        : asset.name.hasSuffix(".txt") ? "text/plain" : "application/octet-stream"
                    let record = AssetRecord(assetID: id, name: asset.name, downloadCount: counts[i][a], size: asset.size,
                                             contentType: ext, state: "uploaded", createdAt: published, updatedAt: published,
                                             browserDownloadURL: "https://github.com/\(demo.fullName)/releases/download/\(rel.tag)/\(asset.name)")
                    context.insert(record)
                    record.release = release
                    ids.append(id)
                }
                assetIDs.append(ids)
            }

            // A snapshot every six hours since tracking began, as if the app had been refreshing all along.
            for step in stride(from: 45 * 4, through: 0, by: -1) {
                let daysAgo = Double(step) / 4 + (step == 0 ? 4.0 / 1_440 : 0)
                let c = DemoCatalogue.assetCounts(demo, daysAgo: daysAgo)
                var map: [Int: Int] = [:]
                var counted = 0
                for (i, rel) in demo.releases.enumerated() where Double(rel.daysAgo) > daysAgo {
                    for (a, asset) in rel.assets.enumerated() {
                        map[assetIDs[i][a]] = c[i][a]
                        if AssetClassifier.kind(of: asset.name) == .download { counted += c[i][a] }
                    }
                }
                let snapshot = Snapshot(timestamp: ago(daysAgo), totalDownloads: counted, assetCounts: map)
                snapshot.stars = DemoCatalogue.stars(demo, daysAgo: daysAgo)
                snapshot.forks = demo.forks
                snapshot.watchers = demo.watchers
                snapshot.openIssues = demo.openIssues
                context.insert(snapshot)
                snapshot.repository = repo
            }

            // Star history from the first star, weekly.
            repo.starHistory = stride(from: demo.createdDaysAgo, through: 0, by: -7).map {
                StarPoint(date: ago(Double($0)), stars: DemoCatalogue.stars(demo, daysAgo: Double($0)))
            } + [StarPoint(date: now, stars: demo.stars)]
            repo.starHistoryFetchedAt = ago(0.2)

            // Traffic for the last 30 days.
            let seed = (r + 1) * 7_777
            let scale = Double(demo.stars) / 40
            func series(_ base: Double, _ salt: Int) -> TrafficSeries {
                let points = (0..<30).reversed().map { d -> TrafficPoint in
                    let count = Int(base * scale * (0.6 + 0.8 * DemoCatalogue.noise(seed + salt + d)))
                    return TrafficPoint(timestamp: Calendar.current.startOfDay(for: ago(Double(d))), count: count,
                                        uniques: max(1, count * 2 / 5))
                }
                let recent = points.suffix(14)
                return TrafficSeries(count: recent.reduce(0) { $0 + $1.count }, uniques: recent.reduce(0) { $0 + $1.uniques },
                                     points: points)
            }
            repo.views = series(1, 0)
            repo.clones = series(0.12, 500)
            repo.referrers = [GHReferrer(referrer: "github.com", count: Int(scale * 9), uniques: Int(scale * 4)),
                              GHReferrer(referrer: "example.com", count: Int(scale * 4), uniques: Int(scale * 2)),
                              GHReferrer(referrer: "blog.example.net", count: Int(scale * 2), uniques: Int(scale))]
            repo.popularPaths = [
                GHPopularPath(path: "/\(demo.fullName)", title: demo.fullName, count: Int(scale * 12), uniques: Int(scale * 5)),
                GHPopularPath(path: "/\(demo.fullName)/releases", title: "Releases · \(demo.fullName)",
                              count: Int(scale * 6), uniques: Int(scale * 3)),
            ]
            repo.trafficStatus = .available
            repo.trafficFetchedAt = ago(0.1)

            if r == 0 {
                let note = ChartNote(date: ago(18), text: "Featured in a newsletter")
                context.insert(note)
                note.repository = repo
            }
            repo.totalDownloads = repo.releases.reduce(0) { $0 + $1.totalDownloads }

            // Made-up Homebrew installs. The media-player cask downloads the GitHub release file, so GitHub already
            // counts its installs; the cli-kit formula downloads from elsewhere, so its installs add to the total.
            let linked: (kind: LinkedSourceKind, counts: [String: Int], url: String)? = switch demo.name {
            case "media-player":
                (.homebrewCask, ["30d": 410, "90d": 1_180, "365d": 3_960],
                 "https://github.com/\(demo.fullName)/releases/download/v1.8.1/MediaPlayer-1.8.1.dmg")
            case "cli-kit":
                (.homebrewFormula, ["30d": 95, "90d": 260, "365d": 870], "https://downloads.example.net/cli-kit/cli-kit-2.0.tar.gz")
            default: nil
            }
            if let linked {
                let source = LinkedSource(kind: linked.kind, name: demo.name)
                context.insert(source)
                source.repository = repo
                source.counts = linked.counts
                source.downloadURL = linked.url
                source.lastFetchedAt = ago(0.1)
            }
        }
        try? context.save()
        selectedRepositoryID = (try? context.fetch(FetchDescriptor<TrackedRepository>()))?
            .first { $0.name == DemoCatalogue.repos[0].name }?.persistentModelID
    }

    /// Demo mode only: lets a screenshot script choose what's on screen without clicking, via
    /// `io.github.elbeehq.ElBeeStats.demo` distributed notifications whose object is the command:
    /// `select:<repository name>`, `select:all`, `tab:<overview, downloads, releases or audience>`, `scroll:<points>`, `activate`, `settings`, `about`, `add-sheet` (the
    /// Add from GitHub sheet, to check its default button and checkbox) or
    /// `refresh-change` (the banner a manual Refresh All shows, from made-up figures) or `mirror-burst` (every file of
    /// the selected repository fetched 25 more times in a new snapshot, as a mirror would, for the automated estimate).
    private func listenForDemoCommands() {
        DistributedNotificationCenter.default().addObserver(forName: .init("io.github.elbeehq.ElBeeStats.demo"), object: nil, queue: .main) { note in
            let command = note.object as? String ?? ""
            MainActor.assumeIsolated { self.runDemoCommand(command) }
        }
    }

    private func runDemoCommand(_ command: String) {
        switch command {
        case "activate":
            NSApp.activate(ignoringOtherApps: true)
            NSApp.windows.first { $0.isVisible && $0.frame.width > 900 }?.makeKeyAndOrderFront(nil)
        case "settings":
            NSApp.activate()
            // SwiftUI ignores showSettingsWindow:, so use the app menu's Settings… item (⌘,).
            if let menu = NSApp.mainMenu?.items.first?.submenu,
               let index = menu.items.firstIndex(where: { $0.keyEquivalent == "," }) {
                menu.performActionForItem(at: index)
            }
        case "about":
            let dark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            NSApp.orderFrontStandardAboutPanel(options: [.credits: MadeByElBeeHQ.aboutCredits(dark: dark)])
            NSApp.activate()
        case "tab:overview": detailTab = .overview
        case "tab:downloads": detailTab = .downloads
        case "tab:releases": detailTab = .releases
        case "tab:audience": detailTab = .audience
        case "add-sheet":
            isShowingAddSheet = true
        case "mirror-burst":
            guard let repo = selectedRepository else { return }
            for asset in repo.allAssets { asset.downloadCount += 25 }
            let counts = repo.allAssets.reduce(into: [Int: Int]()) { $0[$1.assetID] = $1.downloadCount }
            let snapshot = Snapshot(timestamp: .now.addingTimeInterval(60), totalDownloads: counts.values.reduce(0, +), assetCounts: counts)
            context.insert(snapshot)
            snapshot.repository = repo
            recomputeCountedTotals()
        case "refresh-change":
            // A manual Refresh All with made-up arrivals: real downloads added to each repository's newest release
            // and a new snapshot, so the sidebar's "+N", the Overview's "Since last refresh" and the week agree.
            // Keyed by name, so every capture gives each repository the same change.
            let made: [String: (downloads: Int, stars: Int, forks: Int)] = [
                "media-player": (184, 3, 1), "photo-tidy": (37, 1, 0), "menu-tool": (12, 0, 0)]
            let repos = (try? context.fetch(FetchDescriptor<TrackedRepository>())) ?? []
            func figures(_ repo: TrackedRepository) -> RefreshChange.RepoFigures {
                RefreshChange.RepoFigures(name: repo.name, fullName: repo.fullName, downloads: repo.totalDownloads,
                                          stars: repo.stargazersCount, forks: repo.forksCount,
                                          releases: repo.releases.count, refreshedAt: repo.lastRefreshedAt)
            }
            let before = Dictionary(uniqueKeysWithValues: repos.map { ($0.fullName, figures($0)) })
            let now = Date.now
            for repo in repos {
                if let delta = made[repo.name],
                   let asset = repo.chronologicalReleases.last?.assets.filter({ $0.kind == .download })
                       .max(by: { $0.downloadCount < $1.downloadCount }) {
                    asset.downloadCount += delta.downloads
                    repo.stargazersCount += delta.stars
                    repo.forksCount += delta.forks
                }
                let counts = repo.allAssets.reduce(into: [Int: Int]()) { $0[$1.assetID] = $1.downloadCount }
                let snapshot = Snapshot(timestamp: now, totalDownloads: Snapshot.rawTotal(counts), assetCounts: counts)
                snapshot.stars = repo.stargazersCount
                snapshot.forks = repo.forksCount
                context.insert(snapshot)
                snapshot.repository = repo
                repo.lastRefreshedAt = now
            }
            recomputeCountedTotals()
            if var change = RefreshChange.compare(scope: "all repositories", finishedAt: now.addingTimeInterval(0.5),
                                                  before: before, after: repos.map { ($0.fullName, figures($0)) }) {
                change.coversSeveral = true
                publish(change)
            }
        case let c where c.hasPrefix("scroll:"):
            // Scrolls the main window's widest scroll view (the detail pane) to `y` points from the top.
            let y = Double(c.dropFirst("scroll:".count)) ?? 0
            guard let window = NSApp.windows.first(where: { $0.identifier?.rawValue.contains("main") == true && $0.isVisible })
                    ?? NSApp.windows.first(where: { $0.isVisible && $0.frame.width > 900 }),
                  let scroll = Self.scrollViews(in: window.contentView).max(by: { $0.frame.width < $1.frame.width }) else { return }
            scroll.contentView.scroll(to: NSPoint(x: 0, y: y - scroll.contentInsets.top))
            scroll.reflectScrolledClipView(scroll.contentView)
        case let c where c.hasPrefix("select:"):
            let name = String(c.dropFirst("select:".count))
            if name == "all" {
                selectedRepositoryID = (try? context.fetch(FetchDescriptor<TrackedAccount>()))?.first?.persistentModelID
            } else {
                selectedRepositoryID = (try? context.fetch(FetchDescriptor<TrackedRepository>()))?
                    .first { $0.name == name }?.persistentModelID
            }
        default:
            break
        }
    }

    private static func scrollViews(in view: NSView?) -> [NSScrollView] {
        guard let view else { return [] }
        return (view as? NSScrollView).map { [$0] } ?? view.subviews.flatMap { scrollViews(in: $0) }
    }
}
#endif
