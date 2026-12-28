import Foundation
import Testing
@testable import ElBee_Stats

/// The Downloads per Release chart: labels stay whole and level, and paging covers every release.
struct ReleaseWindowTests {
    let count = 32

    @Test func showsOnlyAsManyAsTheLabelsFit() {
        let label: CGFloat = 40
        for width in stride(from: 120.0, through: 2_000, by: 37) {
            let w = ReleaseWindow(count: count, plotWidth: width, labelWidth: label)
            #expect(w.visibleCount >= ReleaseWindow.minimumVisible)
            #expect(w.visibleCount <= count)
            if w.visibleCount > ReleaseWindow.minimumVisible {
                #expect(CGFloat(w.visibleCount) * (label + ReleaseWindow.labelGap) <= width)
            }
        }
    }

    @Test func scrollsOnlyWhenSomeAreHidden() {
        #expect(!ReleaseWindow(count: 1, plotWidth: 900, labelWidth: 30).scrolls)
        #expect(!ReleaseWindow(count: count, plotWidth: 0, labelWidth: 40).scrolls)
        #expect(ReleaseWindow(count: count, plotWidth: 600, labelWidth: 40).scrolls)
    }

    @Test func opensOnTheNewest() {
        let w = ReleaseWindow(count: count, plotWidth: 600, labelWidth: 40)
        #expect(w.visibleRange(start: w.newestStart).upperBound == count)
        #expect(w.visibleRange(start: 99).upperBound == count)
        #expect(w.visibleRange(start: -5).lowerBound == 0)
    }

    @Test func pagingReachesBothEndsAndStops() {
        let w = ReleaseWindow(count: count, plotWidth: 600, labelWidth: 40)
        var start = w.newestStart
        var seen = Set(w.visibleRange(start: start))
        for _ in 0..<count { start = w.paged(from: start, by: -1); seen.formUnion(w.visibleRange(start: start)) }
        #expect(start == 0)
        #expect(seen.count == count)
        #expect(w.paged(from: 0, by: -1) == 0)
        for _ in 0..<count { start = w.paged(from: start, by: 1) }
        #expect(start == w.newestStart)
    }

    @Test func pagesOverlapByOne() {
        let w = ReleaseWindow(count: count, plotWidth: 600, labelWidth: 40)
        let now = w.visibleRange(start: w.newestStart)
        let older = w.visibleRange(start: w.paged(from: w.newestStart, by: -1))
        #expect(older.upperBound - 1 == now.lowerBound)
    }

    @Test func widestLabelIsMeasured() {
        #expect(ReleaseDownloadsChart.widestLabel(["v1", "v0.40.14 (draft)"]) > ReleaseDownloadsChart.widestLabel(["v0.40.14"]))
        #expect(ReleaseDownloadsChart.widestLabel([]) == 0)
    }
}
