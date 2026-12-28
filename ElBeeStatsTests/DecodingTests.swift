import Foundation
import Testing
@testable import ElBee_Stats

@Suite("API decoding and merging")
struct DecodingTests {
    @Test func reactionsDecodeSymbolKeys() throws {
        let json = #"{"url":"x","total_count":7,"+1":3,"-1":1,"laugh":0,"hooray":2,"confused":0,"heart":1,"rocket":0,"eyes":0}"#
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let reactions = try decoder.decode(GHReactions.self, from: Data(json.utf8))
        #expect(reactions.totalCount == 7)
        #expect(reactions.plusOne == 3)
        #expect(reactions.minusOne == 1)
        #expect(reactions.summary.map(\.emoji) == ["👍", "👎", "🎉", "❤️"])
    }

    @Test func trafficSeriesMergeKeepsHistoryAndPrefersNewer() {
        let d = { (day: Double) in Date(timeIntervalSince1970: day * 86_400) }
        let old = TrafficSeries(count: 10, uniques: 5, points: [
            TrafficPoint(timestamp: d(1), count: 4, uniques: 2),
            TrafficPoint(timestamp: d(2), count: 6, uniques: 3),
        ])
        let new = TrafficSeries(count: 12, uniques: 6, points: [
            TrafficPoint(timestamp: d(2), count: 7, uniques: 3),
            TrafficPoint(timestamp: d(3), count: 5, uniques: 3),
        ])
        let merged = old.merging(new)
        #expect(merged.count == 12)
        #expect(merged.points.map(\.timestamp) == [d(1), d(2), d(3)])
        #expect(merged.points.map(\.count) == [4, 7, 5])
    }

    @Test func popularPathShortening() {
        #expect(TrafficSourcesView.shortPath("/octocat/hello") == "Repository home")
        #expect(TrafficSourcesView.shortPath("/octocat/hello/releases/tag/v1") == "releases/tag/v1")
    }

    @Test func readmeBadges() {
        #expect(ReadmeBadge.total.imageURL(owner: "o", repo: "r") == "https://img.shields.io/github/downloads/o/r/total")
        #expect(ReadmeBadge.latest.imageURL(owner: "o", repo: "r") == "https://img.shields.io/github/downloads/o/r/latest/total")
        #expect(ReadmeBadge.total.markdown(owner: "o", repo: "r")
                == "[![Total downloads](https://img.shields.io/github/downloads/o/r/total)](https://github.com/o/r/releases)")
        #expect(ReadmeBadge.latest.html(owner: "o", repo: "r").contains(#"href="https://github.com/o/r/releases""#))
    }
}
