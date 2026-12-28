import AppKit
import Foundation
import SwiftData
import SwiftUI
import Testing
@testable import ElBee_Stats

/// The pages as redesigned in 2.0: what they work out, and pictures of each in Light and Dark.
@Suite("2.0 pages")
@MainActor
struct ClearPagesTests {
    @Test func rangeStatsFollowSavedHistory() throws {
        let f = try Fixture()
        let stats = RangeStats(repository: f.repo, range: .week, now: f.now)
        guard !CountingPolicy.includeAuxiliary else { return }
        // Same figure as the 7-day change elsewhere, but its start is 10 days back, so it says when.
        #expect(stats.comparison.current == 200)
        #expect(stats.period == "since \(Takeaway.day(f.now.addingTimeInterval(-10 * 86_400)))")
        #expect(stats.newestReleaseDownloads == 200)
        #expect(stats.updateChecks == 4_000)
        #expect(stats.versionsTakeaway?.headline.contains("Everyone who downloaded") == true)
        #expect(RangeStats(repository: f.repo, range: .all, now: f.now).comparison.missing == .wholeHistory)
    }

    @Test func nothingToDownload() throws {
        let f = try Fixture()
        f.repo.releases.forEach(f.container.mainContext.delete)
        try f.container.mainContext.save()
        #expect(RangeStats(repository: f.repo, range: .month, now: f.now).takeaway.headline == "There’s nothing to download here yet.")
    }

    @Test func aFigureForSeveralDaysIsNeverABusyDay() {
        let day = 86_400.0, start = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_800_000_000))
        var days = (0..<8).map { RepositoryMetrics.HistoryPoint(date: start.addingTimeInterval(Double($0) * day), value: 10) }
        days[2] = .init(date: days[2].date, value: 500, since: days[1].date)
        #expect(RangeStats.busiest(days, releases: []) == nil)
        days[5] = .init(date: days[5].date, value: 90)
        let busiest = RangeStats.busiest(days, releases: [("v2", days[4].date.addingTimeInterval(3_600)), ("v1", days[0].date)])
        #expect(busiest == .init(date: days[5].date, downloads: 90, release: "v2", isReleaseDay: false))
    }

    @Test func clippedLinesStartAtTheRange() {
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        let series = [0.0, 10, 20].map { RepositoryMetrics.HistoryPoint(date: base.addingTimeInterval($0), value: Int($0)) }
        #expect(RepositoryMetrics.clip(series, from: base.addingTimeInterval(5)).map(\.value) == [0, 10, 20])
        #expect(RepositoryMetrics.clip(series, from: base.addingTimeInterval(10)).map(\.value) == [10, 20])
        #expect(RepositoryMetrics.clip(series, from: base.addingTimeInterval(99)).map(\.value) == [20])
        #expect(RepositoryMetrics.clip(series, from: nil).count == 3)
        #expect(RepositoryMetrics.clip([], from: base).isEmpty)
    }

    @Test func aDateAtTheVeryEdgeHasNoLabel() {
        let day = 86_400.0, first = Date(timeIntervalSince1970: 1_800_000_000)
        func cut(_ dayNumber: Double, of days: Double) -> Bool {
            DateAxis.isCutShort(first.addingTimeInterval(dayNumber * day), first: first, end: first.addingTimeInterval(days * day))
        }
        #expect(cut(30, of: 31) && !cut(23, of: 31))
        // With only seven days there's room for the last one.
        #expect(!cut(6, of: 7))
        #expect(!DateAxis.isCutShort(first, first: first, end: first) && !DateAxis.isCutShort(nil, first: nil, end: nil))
    }

    @Test func sidebarOrderAndFilter() {
        let now = Date.now
        let a = SidebarSort.Key(name: "alpha", downloads: 5, stars: 9, released: nil, added: now)
        let b = SidebarSort.Key(name: "beta", downloads: 9, stars: 5, released: now, added: now.addingTimeInterval(-9))
        let expected: [SidebarSort: [String]] = [.downloads: ["beta", "alpha"], .stars: ["alpha", "beta"], .released: ["beta", "alpha"],
                                                 .name: ["alpha", "beta"], .added: ["alpha", "beta"]]
        for (sort, names) in expected { #expect([b, a].sorted(by: sort.isBefore).map(\.name) == names, "\(sort.title)") }
        #expect(SidebarSort.matches("OCTO tool", fullName: "octo-org/cli", description: "A useful tool"))
        #expect(!SidebarSort.matches("octo player", fullName: "octo-org/cli", description: nil))
    }

    @Test func quotaShowsOnlyWhenLow() {
        let limit = RateLimitStatus(), now = Date.now
        #expect(limit.lowText(now: now) == nil && limit.fraction(now: now) == nil)
        limit.limit = 60; limit.remaining = 30; limit.reset = now.addingTimeInterval(600)
        #expect(limit.lowText(now: now) == nil)
        limit.remaining = 1
        #expect(limit.lowText(now: now)?.hasPrefix("1 GitHub request left until ") == true)
        limit.remaining = 0
        #expect(limit.lowText(now: now)?.hasPrefix("No GitHub requests left until ") == true)
        // That hour is over, so the figure no longer means anything.
        limit.reset = now.addingTimeInterval(-1)
        #expect(limit.lowText(now: now) == nil)
    }

    @Test func tokenFormIsFilledIn() throws {
        let items = try #require(URLComponents(url: TokenLink.url, resolvingAgainstBaseURL: false)?.queryItems)
        let values = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
        #expect(TokenLink.url.host() == "github.com" && TokenLink.url.path() == "/settings/personal-access-tokens/new")
        #expect(values["contents"] == "read" && values["administration"] == "read")
        #expect(!values.values.contains("write"))
        // GitHub's limits: 40 characters for the name, 1 to 366 days.
        #expect((values["name"] ?? "").count <= 40)
        #expect((1...366).contains(Int(values["expires_in"] ?? "") ?? 0))
    }

    #if DEMO
    /// Every page, from the made-up demo repositories.
    @Test(arguments: [false, true])
    func pages(dark: Bool) throws {
        let container = try StatsStore.open(StatsStore.configuration(inMemory: true))
        let model = AppModel(context: container.mainContext)
        model.seedDemoStore(now: .now)
        let repo = try #require(try container.mainContext.fetch(FetchDescriptor<TrackedRepository>()).first { $0.name == "media-player" })
        let account = try #require(try container.mainContext.fetch(FetchDescriptor<TrackedAccount>()).first)
        let metrics = RepositoryMetrics(repository: repo)

        func record(_ view: some View, _ name: String, width: CGFloat = 1_000, height: CGFloat) throws {
            try BrandPreviewTests.record(view.frame(width: width, height: height).background(Color(nsColor: .windowBackgroundColor))
                .environment(\.colorScheme, dark ? .dark : .light).environment(model).environment(AppUpdater()).modelContainer(container), dark: dark, name: "page-\(name)")
        }
        try record(OverviewView(repository: repo, metrics: metrics), "overview", height: 1_150)
        try record(DownloadsView(repository: repo, metrics: metrics), "downloads", height: 1_900)
        try record(ReleasesView(repository: repo, metrics: metrics), "releases", height: 2_300)
        try record(AudienceView(repository: repo), "audience", height: 1_150)
        try record(AccountDashboardView(account: account), "account", height: 1_250)
        try record(SidebarView(repositories: try container.mainContext.fetch(FetchDescriptor<TrackedRepository>())), "sidebar", width: 270, height: 600)
        try record(GeneralSettingsView(), "settings-general", width: 560, height: 470)
        try record(GitHubSettingsView(), "settings-github", width: 560, height: 620)
        try record(TrackingSettingsView(), "settings-tracking", width: 560, height: 600)
        try record(NotificationSettingsView(), "settings-notifications", width: 560, height: 560)
        try record(DataSettingsView(), "settings-data", width: 560, height: 640)
        try record(StoreRecoveryView(problem: StoreProblem(url: URL(filePath: "/tmp/x"), message: "The file couldn’t be opened.")), "recovery", width: 560, height: 520)
        try record(AddRepositorySheet(), "add", width: 480, height: 260)

        // The narrowest the page gets, beside a wide sidebar.
        try record(DownloadsView(repository: repo, metrics: metrics), "narrow", width: 640, height: 1_900)
        // Just added, with nothing to download.
        let new = TrackedRepository(owner: "someone", name: "new-thing")
        container.mainContext.insert(new)
        new.lastRefreshedAt = .now
        try record(OverviewView(repository: new, metrics: RepositoryMetrics(repository: new)), "empty", height: 700)

        // A repository that couldn't be refreshed says so on its page.
        repo.lastError = "GitHub couldn’t be reached. Check your internet connection."
        try record(OverviewView(repository: repo, metrics: metrics), "problem", height: 420)
    }
    #endif
}
