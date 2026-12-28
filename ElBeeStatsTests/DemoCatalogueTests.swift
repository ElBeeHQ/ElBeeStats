import Foundation
import Testing
@testable import ElBee_Stats

struct DemoCatalogueTests {
    @Test func namesAreGeneric() {
        for repo in DemoCatalogue.repos {
            #expect(["example-org", "sample-user"].contains(repo.owner))
            #expect(!repo.fullName.lowercased().contains("elbee"))
        }
    }

    @Test func downloadsOnlyGrow() {
        for repo in DemoCatalogue.repos {
            var previous: [[Int]]?
            for days in stride(from: 60.0, through: 0, by: -0.25) {
                let counts = DemoCatalogue.assetCounts(repo, daysAgo: days)
                if let previous {
                    for (a, b) in zip(previous.joined(), counts.joined()) { #expect(b >= a) }
                }
                previous = counts
            }
            let total = DemoCatalogue.assetCounts(repo, daysAgo: 0).joined().reduce(0, +)
            #expect(total > 1_000)
            #expect(DemoCatalogue.stars(repo, daysAgo: 0) == repo.stars)
            #expect(DemoCatalogue.stars(repo, daysAgo: Double(repo.createdDaysAgo)) == 0)
        }
    }

    @Test func widgetHasAWeekOfHistory() {
        let summary = DemoCatalogue.widgetSummary(for: DemoCatalogue.repos[0], now: .now)
        #expect(summary.fullName == "example-org/media-player")
        #expect(summary.daily.count == 7)
        #expect((summary.lastDay ?? 0) > 0)
        #expect((summary.lastWeek ?? 0) >= (summary.lastDay ?? 0))
        #expect(summary.latestTag == "v1.8.1")
    }
}

/// Demo mode must never run as the real app, whose preferences domain holds the person's settings.
struct DemoModeTests {
    typealias Mode = AppEnvironment.DemoMode

    @Test func onlyInADemoCopy() {
        #expect(Mode(flag: true, isRunningTests: false, bundleID: "io.github.elbeehq.ElBeeStats.demo") == .on)
        #expect(Mode(flag: true, isRunningTests: false, bundleID: "io.github.elbeehq.ElBeeStats") == .refused)
        #expect(Mode(flag: true, isRunningTests: false, bundleID: nil) == .refused)
    }

    @Test func offWithoutTheFlagOrInTests() {
        #expect(Mode(flag: false, isRunningTests: false, bundleID: "io.github.elbeehq.ElBeeStats") == .off)
        #expect(Mode(flag: false, isRunningTests: false, bundleID: "io.github.elbeehq.ElBeeStats.demo") == .off)
        #expect(Mode(flag: true, isRunningTests: true, bundleID: "io.github.elbeehq.ElBeeStats.demo") == .off)
    }

    @Test func theTestHostIsNotADemo() {
        #expect(!AppEnvironment.isDemo)
    }
}
