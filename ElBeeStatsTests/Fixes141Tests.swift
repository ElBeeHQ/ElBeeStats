import AppKit
import Foundation
import SwiftUI
import Testing
@testable import ElBee_Stats

/// Answers like GitHub for a list that has an ETag: `304` with no body when `If-None-Match` matches, the list
/// otherwise. `pages` pages, each linking to the next.
nonisolated private final class ETagProtocol: URLProtocol {
    nonisolated(unsafe) static var requests: [URLRequest] = []
    nonisolated(unsafe) static var pages = 1
    nonisolated(unsafe) static var nextHost = "api.github.com"

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.requests.append(request)
        let url = request.url!
        let page = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "page" }?.value.flatMap(Int.init) ?? 1
        let etag = "\"page-\(page)\""
        var headers = ["X-RateLimit-Limit": "60", "X-RateLimit-Remaining": "50", "ETag": etag]
        if page < Self.pages {
            headers["Link"] = "<https://\(Self.nextHost)/repos/o/r/releases?per_page=100&page=\(page + 1)>; rel=\"next\""
        }
        let notModified = request.value(forHTTPHeaderField: "If-None-Match") == etag
        let response = HTTPURLResponse(url: url, statusCode: notModified ? 304 : 200, httpVersion: "HTTP/1.1", headerFields: headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if !notModified {
            let body = #"[{"id":\#(page),"tag_name":"v\#(page)","name":null,"target_commitish":"main","draft":false,"prerelease":false,"created_at":"2026-01-01T00:00:00Z","published_at":"2026-01-01T00:00:00Z","html_url":"https://github.com/o/r","assets":[]}]"#
            client?.urlProtocol(self, didLoad: Data(body.utf8))
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@Suite("1.4.1 fixes", .serialized)
struct Fixes141Tests {
    private func makeClient(pages: Int, nextHost: String = "api.github.com") -> GitHubAPIClient {
        ETagProtocol.requests = []
        ETagProtocol.pages = pages
        ETagProtocol.nextHost = nextHost
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ETagProtocol.self]
        return GitHubAPIClient(rateLimit: RateLimitStatus(), token: nil, session: URLSession(configuration: config))
    }

    // MARK: G1: conditional requests

    @Test func unchangedListIsReusedFromA304() async throws {
        let client = makeClient(pages: 2)
        let first = try await client.releases(owner: "o", name: "r")
        #expect(first.map(\.tagName) == ["v1", "v2"])
        #expect(ETagProtocol.requests.allSatisfy { $0.value(forHTTPHeaderField: "If-None-Match") == nil })

        // Second refresh: both pages answer 304; the kept answers are used, next-page link included.
        let second = try await client.releases(owner: "o", name: "r")
        #expect(second.map(\.tagName) == ["v1", "v2"])
        let conditional = ETagProtocol.requests.dropFirst(2)
        #expect(conditional.count == 2)
        #expect(conditional.map { $0.value(forHTTPHeaderField: "If-None-Match") } == ["\"page-1\"", "\"page-2\""])
    }

    @Test func rateLimitIsNeverAnsweredFromTheCache() async throws {
        let client = makeClient(pages: 1)
        _ = try? await client.fetchRateLimit()
        _ = try? await client.fetchRateLimit()
        #expect(ETagProtocol.requests.allSatisfy { $0.value(forHTTPHeaderField: "If-None-Match") == nil })
    }

    @Test func newTokenStartsAFreshCache() async throws {
        let client = makeClient(pages: 1)
        _ = try await client.releases(owner: "o", name: "r")
        client.token = "github_pat_other"
        client.token = nil
        _ = try await client.releases(owner: "o", name: "r")
        #expect(ETagProtocol.requests.last?.value(forHTTPHeaderField: "If-None-Match") == nil)
    }

    @Test func cacheDropsOldestPastItsLimit() throws {
        var cache = ConditionalCache(byteLimit: 10)
        func response(_ tag: String) -> HTTPURLResponse {
            HTTPURLResponse(url: URL(string: "https://api.github.com/x")!, statusCode: 200, httpVersion: nil, headerFields: ["ETag": tag])!
        }
        cache.store(Data(count: 6), response: response("a"), for: "a")
        cache.store(Data(count: 6), response: response("b"), for: "b")
        #expect(cache.entry(for: "a") == nil)
        #expect(cache.entry(for: "b")?.etag == "b")
        #expect(cache.byteCount == 6)
        // No ETag: nothing to send next time, so nothing kept.
        cache.store(Data(count: 1), response: HTTPURLResponse(url: URL(string: "https://api.github.com/y")!, statusCode: 200, httpVersion: nil, headerFields: [:])!, for: "c")
        #expect(cache.entry(for: "c") == nil)
    }

    // MARK: G3: next-page links

    @Test func nextPageLinksOnlyOnGitHubsAPI() throws {
        func next(_ url: String) throws -> URL? { try GitHubPaging.nextPage(from: "<\(url)>; rel=\"next\"") }
        #expect(try next("https://api.github.com/repositories/1/releases?page=2") != nil)
        #expect(try next("https://API.GitHub.com/repositories/1/releases?page=2") != nil)
        for rejected in ["https://example.com/collect?page=2", "http://api.github.com/repositories/1/releases?page=2",
                         "https://api.github.com.example.com/x", "https://api.github.com:8443/x"] {
            #expect(throws: GitHubPaging.RejectedLink(link: rejected)) { try next(rejected) }
        }
        #expect(try GitHubPaging.nextPage(from: #"<https://example.com/?page=1>; rel="prev""#) == nil)
    }

    @Test func linkToAnotherHostFailsTheList() async throws {
        // Stopping quietly would leave a partial list, and a refresh removes releases it doesn't see.
        let client = makeClient(pages: 3, nextHost: "example.com")
        await #expect {
            _ = try await client.releases(owner: "o", name: "r")
        } throws: { error in
            if case GitHubAPIError.unexpectedNextPage = error { return true }
            return false
        }
        #expect(ETagProtocol.requests.count == 1)
    }

    @Test func endlessListStopsAtThePageCap() async throws {
        let client = makeClient(pages: .max)
        await #expect(throws: GitHubAPIError.self) { _ = try await client.releases(owner: "o", name: "r") }
        #expect(ETagProtocol.requests.count == GitHubAPIClient.maxPages)
    }

    // MARK: P1: Auto-refresh default

    @Test func autoRefreshIsOnForNewInstallsOnly() throws {
        let suite = "ElBeeStatsTests.autoRefresh.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        SettingsKeys.settleAutoRefreshDefault(defaults, isExistingInstall: false)
        #expect(defaults.integer(forKey: SettingsKeys.autoRefreshMinutes) == 360)

        defaults.removeObject(forKey: SettingsKeys.autoRefreshMinutes)
        SettingsKeys.settleAutoRefreshDefault(defaults, isExistingInstall: true)
        #expect(defaults.object(forKey: SettingsKeys.autoRefreshMinutes) as? Int == 0)

        // A choice already made is kept, whatever the install.
        defaults.set(15, forKey: SettingsKeys.autoRefreshMinutes)
        SettingsKeys.settleAutoRefreshDefault(defaults, isExistingInstall: false)
        #expect(defaults.integer(forKey: SettingsKeys.autoRefreshMinutes) == 15)
    }

    // MARK: G4: the alert explains

    @Test func explainedErrorForFineGrainedToken() {
        let explained = GitHubAPIError.explaining(GitHubAPIError.notFound("/repos/o/r", sentToken: true), repository: "o/r", isPublic: true)
        #expect(explained.localizedDescription.contains("can’t reach o/r"))
    }

    // MARK: G6: decoded once

    @Test func assetCountsDecodeOnce() throws {
        let cache = AssetCountsCache()
        let data = try JSONEncoder().encode([1: 10, 2: 20])
        #expect(cache.counts(for: data) == [1: 10, 2: 20])
        _ = cache.counts(for: data)
        _ = cache.counts(for: data)
        #expect(cache.decodeCount == 1)
        #expect(cache.counts(for: try JSONEncoder().encode([3: 30])) == [3: 30])
        #expect(cache.decodeCount == 2)

        let snapshot = Snapshot(timestamp: .now, totalDownloads: 30, assetCounts: [1: 10, 2: 20])
        #expect(snapshot.assetCounts == [1: 10, 2: 20])
        #expect(Snapshot.rawTotal(snapshot.assetCounts) == 30)
    }

    // MARK: G8: CSV formulas

    @Test(arguments: [
        ("=HYPERLINK(\"x\")", "\"'=HYPERLINK(\"\"x\"\")\""),
        ("+1 build", "'+1 build"),
        ("-beta", "'-beta"),
        ("@sum", "'@sum"),
        ("\tTab", "'\tTab"),
        ("-5", "-5"),
        ("+3.5", "+3.5"),
        ("v1.0", "v1.0"),
        ("a,b", "\"a,b\""),
    ])
    func csvFieldsCantRunFormulas(input: String, expected: String) {
        #expect(ExportService.escape(input) == expected)
    }

    // MARK: G2: the widget's last figures

    @Test func staleNoteSaysWhen() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let earlier = now.addingTimeInterval(-3_600)
        let note = WidgetSummary.staleNote(updatedAt: earlier, now: now, calendar: calendar)
        #expect(note.hasPrefix("Updated "))
        #expect(note.contains(earlier.formatted(date: .omitted, time: .shortened)) == calendar.isDate(earlier, inSameDayAs: now))
    }

    @Test func summaryRoundTripsForTheWidgetsStore() throws {
        let data = try JSONEncoder().encode(WidgetSummary.sample)
        #expect(try JSONDecoder().decode(WidgetSummary.self, from: data) == WidgetSummary.sample)
    }
}

/// D1/D2: a selected sidebar row on the amber accent, and the wordmark on light glass, rendered for a look.
@Suite("Amber contrast previews")
@MainActor
struct AmberContrastPreviewTests {
    @Test(arguments: [false, true])
    func selectedRowAndWordmark(dark: Bool) throws {
        let fixture = try Fixture()
        fixture.repo.lastRefreshedAt = fixture.now
        fixture.repo.isNewlyDiscovered = true
        let change = RefreshChange(scope: "all", repositories: [.init(name: "hello", fullName: fixture.repo.fullName, downloads: 184)])
        let content = VStack(alignment: .leading, spacing: 12) {
            RepositoryRow(repository: fixture.repo, isRefreshing: false, refreshChange: change)
                .environment(\.backgroundProminence, .increased)
                .padding(.horizontal, 10)
                .background(Color.accentColor, in: .rect(cornerRadius: 8))
            RepositoryRow(repository: fixture.repo, isRefreshing: false, refreshChange: change)
                .padding(.horizontal, 10)
            BrandLockup(size: 15).padding(8).background(.regularMaterial, in: .rect(cornerRadius: 8))
        }
        .padding(16)
        .frame(width: 300)
        .background(Color(nsColor: .windowBackgroundColor))
        .environment(\.colorScheme, dark ? .dark : .light)
        try BrandPreviewTests.record(content, dark: dark, name: "amber-selected-row")
    }

    /// A tint made from the accent can't be used as the tint itself: `.tint(x)` makes the accent resolve to `x`,
    /// so an `x` that resolves the accent loops until the stack runs out (1.4.1 crashed in Dark Mode drawing a
    /// progress bar). Drawn offscreen in both appearances; the test host crashes if it comes back.
    @Test(arguments: [false, true])
    func accentLineIsSafeAsATint(dark: Bool) throws {
        let content = VStack(spacing: 8) {
            ProgressView(value: 0.4).tint(Color.brandAccentLine)
            ProgressView(value: 0.7).progressViewStyle(.linear).tint(Color.brandAccentLine).controlSize(.mini)
            Text("Line").foregroundStyle(Color.brandAccentLine)
            Text("Text").foregroundStyle(Color.brandAccentText)
        }
        .padding(16)
        .frame(width: 220)
        try BrandPreviewTests.record(content, dark: dark, name: "accent-line-tint")
    }

    /// Independent of the Mac's own accent: ElBee's amber wants dark text, dark accents keep white.
    @Test func darkTextOnlyOnLightAccents() {
        #expect(Color.wantsDarkText(on: NSColor(srgbRed: 1, green: 0xB0 / 255, blue: 0x20 / 255, alpha: 1)))   // amber
        #expect(!Color.wantsDarkText(on: NSColor(srgbRed: 0, green: 0x7A / 255, blue: 1, alpha: 1)))           // blue
        #expect(!Color.wantsDarkText(on: NSColor(srgbRed: 0xA8 / 255, green: 0x64 / 255, blue: 0, alpha: 1))) // high-contrast amber
    }
}
