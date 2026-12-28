import Foundation
import Testing
@testable import ElBee_Stats

/// The "since the last refresh" comparison: which repositories count, and what each one changed.
@Suite("Refresh change")
struct RefreshChangeTests {
    let earlier = Date(timeIntervalSince1970: 1_800_000_000)
    var later: Date { earlier.addingTimeInterval(3_600) }

    func figures(_ name: String, downloads: Int = 100, stars: Int = 10, forks: Int = 2, releases: Int = 3,
                 refreshedAt: Date?, newlyDiscovered: Bool = false) -> RefreshChange.RepoFigures {
        .init(name: name, downloads: downloads, stars: stars, forks: forks, releases: releases,
              refreshedAt: refreshedAt, isNewlyDiscovered: newlyDiscovered)
    }

    @Test func eachRepositoryHasItsOwnChange() throws {
        let before = ["a": figures("alpha", refreshedAt: earlier), "b": figures("beta", refreshedAt: earlier)]
        let after = [("a", figures("alpha", downloads: 160, stars: 12, releases: 4, refreshedAt: later)),
                     ("b", figures("beta", downloads: 105, forks: 1, refreshedAt: later))]
        let change = try #require(RefreshChange.compare(scope: "all repositories", before: before, after: after))
        #expect(change.downloads == 65)
        #expect(change.stars == 2)
        #expect(change.forks == -1)
        #expect(change.newReleases == 1)
        #expect(change.repositoriesCompared == 2)
        #expect(change.repositories.map(\.name) == ["alpha", "beta"])
        #expect(change.repositories[0].summary == "+60 downloads · +2 stars · 1 new release")
        #expect(change.repositories[1].summary == "+5 downloads · -1 fork")
    }

    @Test func repositoriesWithNoChangeAreLeftOutOfTheBreakdown() throws {
        let before = ["a": figures("alpha", refreshedAt: earlier), "b": figures("beta", refreshedAt: earlier)]
        let after = [("a", figures("alpha", refreshedAt: later)), ("b", figures("beta", downloads: 101, refreshedAt: later))]
        let change = try #require(RefreshChange.compare(scope: "all", before: before, after: after))
        #expect(change.repositories.map(\.name) == ["beta"])
        #expect(change.repositoriesCompared == 2)
    }

    @Test func breakdownIsSortedByDownloadsThenName() throws {
        let before = ["a": figures("alpha", refreshedAt: earlier), "b": figures("beta", refreshedAt: earlier),
                      "c": figures("gamma", refreshedAt: earlier)]
        let after = [("a", figures("alpha", downloads: 101, refreshedAt: later)),
                     ("b", figures("beta", downloads: 150, refreshedAt: later)),
                     ("c", figures("gamma", downloads: 100, stars: 11, refreshedAt: later))]
        let change = try #require(RefreshChange.compare(scope: "all", before: before, after: after))
        #expect(change.repositories.map(\.name) == ["beta", "alpha", "gamma"])
    }

    @Test func failedAndFirstEverRefreshesAreNotCompared() {
        // "a" failed (refresh time unchanged); "b" had never been refreshed before.
        let before = ["a": figures("alpha", refreshedAt: earlier), "b": figures("beta", downloads: 0, refreshedAt: nil)]
        let after = [("a", figures("alpha", downloads: 999, refreshedAt: earlier)),
                     ("b", figures("beta", downloads: 5_000, refreshedAt: later))]
        #expect(RefreshChange.compare(scope: "all", before: before, after: after) == nil)
    }

    @Test func newRepositoriesAreCountedNotAddedToDownloads() throws {
        let before = ["a": figures("alpha", refreshedAt: earlier)]
        let after = [("a", figures("alpha", refreshedAt: later)),
                     ("n", figures("new-one", downloads: 40_000, refreshedAt: later, newlyDiscovered: true))]
        let change = try #require(RefreshChange.compare(scope: "@octocat", before: before, after: after))
        #expect(change.newRepositories == 1)
        #expect(change.downloads == 0)
        #expect(change.summary == "1 new repository")
        #expect(change.repositories.isEmpty)
    }

    @Test func unchangedRefreshSaysSo() throws {
        let before = ["a": figures("alpha", refreshedAt: earlier)]
        let after = [("a", figures("alpha", refreshedAt: later))]
        let change = try #require(RefreshChange.compare(scope: "alpha", before: before, after: after))
        #expect(!change.hasChanges)
        #expect(change.summary == "No change since the last refresh")
    }

    @Test func rowsFindTheirOwnChangeByFullName() throws {
        // Two repositories called "kit" under different owners.
        var a = figures("kit", refreshedAt: earlier); a.fullName = "one/kit"
        var b = figures("kit", refreshedAt: earlier); b.fullName = "two/kit"
        var a2 = a; a2.downloads += 50; a2.refreshedAt = later
        var b2 = b; b2.downloads += 7; b2.refreshedAt = later
        let change = try #require(RefreshChange.compare(scope: "all", before: ["a": a, "b": b], after: [("a", a2), ("b", b2)]))
        #expect(change.change(for: "one/kit")?.downloads == 50)
        #expect(change.change(for: "TWO/kit")?.downloads == 7)
        #expect(change.change(for: "three/kit") == nil)
        #expect(change.newDownloads(in: ["one/kit", "two/kit", "three/kit"]) == 57)
        #expect(change.newDownloads(in: ["three/kit"]) == nil)
    }

    @Test func accountSumLeavesOutFallingCounts() throws {
        // A deleted file can make a count fall; the account's "+N" only adds rises.
        let before = ["a": figures("alpha", refreshedAt: earlier), "b": figures("beta", refreshedAt: earlier)]
        let after = [("a", figures("alpha", downloads: 130, refreshedAt: later)), ("b", figures("beta", downloads: 90, refreshedAt: later))]
        let change = try #require(RefreshChange.compare(scope: "@octocat", before: before, after: after))
        #expect(change.newDownloads(in: ["alpha", "beta"]) == 30)
    }

    @Test func summaryWrapsOnlyBetweenParts() throws {
        let before = ["a": figures("alpha", refreshedAt: earlier)]
        let after = [("a", figures("alpha", downloads: 160, releases: 4, refreshedAt: later))]
        let change = try #require(RefreshChange.compare(scope: "alpha", before: before, after: after))
        #expect(change.wrappingSummary == "+60\u{00A0}downloads · 1\u{00A0}new\u{00A0}release")
    }

    @Test func expiresAnHourAfterTheRefresh() throws {
        let change = try #require(RefreshChange.compare(scope: "alpha", finishedAt: later,
                                                        before: ["a": figures("alpha", refreshedAt: earlier)],
                                                        after: [("a", figures("alpha", refreshedAt: later))]))
        #expect(change.expiresAt == later.addingTimeInterval(3_600))
    }

    @Test func aLaterRefreshSupersedesTheChange() throws {
        let change = try #require(RefreshChange.compare(scope: "alpha", finishedAt: later,
                                                        before: ["a": figures("alpha", refreshedAt: earlier)],
                                                        after: [("a", figures("alpha", downloads: 150, refreshedAt: later))]))
        #expect(!change.isSuperseded(lastRefreshedAt: later))            // the refresh it describes
        #expect(!change.isSuperseded(lastRefreshedAt: nil))
        #expect(change.isSuperseded(lastRefreshedAt: later.addingTimeInterval(900)))   // a scheduled refresh since
    }
}
