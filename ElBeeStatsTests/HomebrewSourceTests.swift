import Foundation
import Testing
@testable import ElBee_Stats

// MARK: - Fixtures (real shape, trimmed)

private let caskJSON = #"""
{"token":"media-player","full_token":"media-player","name":["Media Player"],"desc":"A small media player",
 "homepage":"https://example.org/media-player",
 "url":"https://github.com/Example-Org/Media-Player/releases/download/v1.8.0/MediaPlayer-1.8.0.dmg",
 "version":"1.8.0",
 "analytics":{"install":{"30d":{"media-player":410},"90d":{"media-player":1180},"365d":{"media-player":3960}}}}
"""#

private let formulaJSON = #"""
{"name":"cli-kit","full_name":"cli-kit","desc":"A command line toolkit","homepage":"https://example.net/cli-kit",
 "urls":{"stable":{"url":"https://example.net/downloads/cli-kit-2.0.tar.gz","tag":null,"revision":null}},
 "analytics":{"install":{"30d":{"cli-kit":95,"cli-kit --HEAD":4},"90d":{"cli-kit":260,"cli-kit --HEAD":9},"365d":{"cli-kit":870,"cli-kit --HEAD":30}},
              "install_on_request":{"30d":{"cli-kit":90},"90d":{"cli-kit":250},"365d":{"cli-kit":800}}}}
"""#

nonisolated private final class BrewMockProtocol: URLProtocol {
    nonisolated(unsafe) static var status = 200
    nonisolated(unsafe) static var body = ""
    nonisolated(unsafe) static var requestedURLs: [URL] = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.requestedURLs.append(request.url!)
        let response = HTTPURLResponse(url: request.url!, statusCode: Self.status, httpVersion: "HTTP/1.1", headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(Self.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@Suite(.serialized)
struct HomebrewSourceTests {
    private func source(_ kind: LinkedSourceKind, status: Int = 200, body: String = "") -> HomebrewSource {
        BrewMockProtocol.status = status
        BrewMockProtocol.body = body
        BrewMockProtocol.requestedURLs = []
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [BrewMockProtocol.self]
        return HomebrewSource(kind: kind, session: URLSession(configuration: config))
    }

    // MARK: Decoding

    @Test func decodesCask() async throws {
        let reading = try await source(.homebrewCask, body: caskJSON).fetch(name: "media-player")
        #expect(reading.counts == ["30d": 410, "90d": 1180, "365d": 3960])
        #expect(reading.downloadURL == "https://github.com/Example-Org/Media-Player/releases/download/v1.8.0/MediaPlayer-1.8.0.dmg")
        #expect(BrewMockProtocol.requestedURLs.first?.absoluteString == "https://formulae.brew.sh/api/cask/media-player.json")
    }

    @Test func decodesFormulaAndIgnoresHeadAndOnRequestKeys() async throws {
        let reading = try await source(.homebrewFormula, body: formulaJSON).fetch(name: "cli-kit")
        #expect(reading.counts == ["30d": 95, "90d": 260, "365d": 870])
        #expect(reading.downloadURL == "https://example.net/downloads/cli-kit-2.0.tar.gz")
        #expect(BrewMockProtocol.requestedURLs.first?.absoluteString == "https://formulae.brew.sh/api/formula/cli-kit.json")
    }

    @Test func nameIsTidied() async throws {
        _ = try await source(.homebrewCask, body: caskJSON).fetch(name: "  Media-Player ")
        #expect(BrewMockProtocol.requestedURLs.first?.lastPathComponent == "media-player.json")
    }

    // MARK: Errors

    @Test func unknownCaskSaysSoPlainly() async {
        let brew = source(.homebrewCask, status: 404, body: "Not Found")
        do {
            _ = try await brew.fetch(name: "nope")
            Issue.record("expected an error")
        } catch {
            #expect(error.localizedDescription == "No Homebrew cask called nope")
        }
    }

    @Test func unknownFormulaSaysSoPlainly() async {
        let brew = source(.homebrewFormula, status: 404)
        do {
            _ = try await brew.fetch(name: "nope")
            Issue.record("expected an error")
        } catch {
            #expect(error.localizedDescription == "No Homebrew formula called nope")
        }
    }

    @Test func serverErrorIsReported() async {
        let brew = source(.homebrewCask, status: 503)
        await #expect(throws: SourceError.self) { _ = try await brew.fetch(name: "media-player") }
    }

    @Test func oddNamesAreRejectedWithoutAsking() async {
        let brew = source(.homebrewCask, body: caskJSON)
        await #expect(throws: SourceError.self) { _ = try await brew.fetch(name: "a/../b") }
        #expect(BrewMockProtocol.requestedURLs.isEmpty)
    }

    // MARK: Is it already counted by GitHub?

    @Test func releaseDownloadOfTheSameRepositoryIsIncluded() {
        #expect(isIncludedInGitHub(downloadURL: "https://github.com/example-org/media-player/releases/download/v1/App.dmg",
                                   repositoryFullName: "example-org/media-player"))
    }

    @Test func caseDoesNotMatter() {
        #expect(isIncludedInGitHub(downloadURL: "https://GitHub.com/Example-Org/Media-Player/releases/download/v1/App.dmg",
                                   repositoryFullName: "example-org/media-player"))
    }

    @Test func otherRepositoryIsNotIncluded() {
        #expect(!isIncludedInGitHub(downloadURL: "https://github.com/example-org/other/releases/download/v1/App.dmg",
                                    repositoryFullName: "example-org/media-player"))
    }

    @Test func nonGitHubAndNonReleaseURLsAreNotIncluded() {
        #expect(!isIncludedInGitHub(downloadURL: "https://example.net/App.dmg", repositoryFullName: "example-org/media-player"))
        #expect(!isIncludedInGitHub(downloadURL: "https://github.com/example-org/media-player/archive/v1.tar.gz",
                                    repositoryFullName: "example-org/media-player"))
        #expect(!isIncludedInGitHub(downloadURL: nil, repositoryFullName: "example-org/media-player"))
        #expect(!isIncludedInGitHub(downloadURL: "https://evilgithub.com/example-org/media-player/releases/download/v1/a",
                                    repositoryFullName: "example-org/media-player"))
    }

    // MARK: Window comparison

    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func point(_ daysAgo: Double, _ total: Int) -> SourceComparison.Point {
        .init(date: now.addingTimeInterval(-daysAgo * 86_400), total: total)
    }
    private let cask = SourceComparison.Input(title: "Homebrew (media-player)", counts: ["30d": 410, "90d": 1180, "365d": 3960], includedInGitHub: true)
    private let formula = SourceComparison.Input(title: "Homebrew (cli-kit)", counts: ["30d": 95, "90d": 260, "365d": 870], includedInGitHub: false)

    @Test func fullWindowIsNotPartial() {
        let result = SourceComparison.make(window: .days30, points: [point(40, 1_000), point(10, 1_400), point(0, 1_500)],
                                           sources: [], now: now)
        #expect(result.githubDownloads == 500)
        #expect(result.githubIsPartial == false)
        #expect(result.everyWay == 500)
    }

    @Test func shortHistoryIsFlaggedPartial() {
        let result = SourceComparison.make(window: .days90, points: [point(40, 1_000), point(0, 1_500)], sources: [], now: now)
        #expect(result.githubDownloads == 500)
        #expect(result.githubIsPartial)
    }

    @Test func oneSnapshotGivesNoGitHubFigure() {
        let result = SourceComparison.make(window: .days30, points: [point(0, 1_500)], sources: [formula], now: now)
        #expect(result.githubDownloads == nil)
        #expect(result.everyWay == nil)
    }

    @Test func includedSourceIsShownButNotAdded() {
        let result = SourceComparison.make(window: .days30, points: [point(40, 1_000), point(0, 1_500)], sources: [cask], now: now)
        #expect(result.sources.map(\.installs) == [410])
        #expect(result.sources.first?.includedInGitHub == true)
        #expect(result.everyWay == 500)
    }

    @Test func otherSourceIsAdded() {
        let result = SourceComparison.make(window: .days365, points: [point(400, 100), point(0, 1_500)], sources: [cask, formula], now: now)
        #expect(result.githubDownloads == 1_400)
        #expect(result.githubIsPartial == false)
        #expect(result.everyWay == 1_400 + 870)
    }

    @Test func sourceMissingAWindowCountsAsNothingToAdd() {
        let nothing = SourceComparison.Input(title: "Homebrew (x)", counts: [:], includedInGitHub: false)
        let result = SourceComparison.make(window: .days30, points: [point(40, 0), point(0, 10)], sources: [nothing], now: now)
        #expect(result.sources.first?.installs == nil)
        #expect(result.everyWay == 10)
    }
}
