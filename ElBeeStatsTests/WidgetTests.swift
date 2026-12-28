import AppKit
import Foundation
import SwiftData
import SwiftUI
import Testing
@testable import ElBee_Stats

@Suite("Desktop widget")
@MainActor
struct WidgetTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    func hoursAgo(_ h: Double) -> Date { now.addingTimeInterval(-h * 3_600) }

    func release(_ tag: String, daysAgo: Double, prerelease: Bool = false, _ assets: [(String, Int)]) -> WidgetSummary.Release {
        let json = """
        {"tag_name":"\(tag)","draft":false,"prerelease":\(prerelease),"published_at":"\(ISO8601DateFormatter().string(from: now.addingTimeInterval(-daysAgo * 86_400)))",
         "assets":[\(assets.map { #"{"name":"\#($0.0)","download_count":\#($0.1)}"# }.joined(separator: ","))]}
        """
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        return try! decoder.decode(WidgetSummary.Release.self, from: Data(json.utf8))
    }

    @Test func readsRepositoryNames() {
        #expect(WidgetSummary.repository(from: "ElBeeHQ/ElBeeStats") == "ElBeeHQ/ElBeeStats")
        #expect(WidgetSummary.repository(from: " https://github.com/ElBeeHQ/ElBeeStats/releases ") == "ElBeeHQ/ElBeeStats")
        #expect(WidgetSummary.repository(from: "github.com/a/b.git") == "a/b")
        #expect(WidgetSummary.repository(from: "ElBeeHQ") == nil)
        #expect(WidgetSummary.repository(from: "a b/c") == nil)
    }

    @Test func countsDownloadsNotFeeds() {
        let releases = [
            release("v1.0", daysAgo: 30, [("App-1.0.dmg", 100), ("appcast.xml", 9_000)]),
            release("v1.1", daysAgo: 3, [("App-1.1.dmg", 40), ("App-1.1.zip", 60), ("App-1.1.dmg.sha256", 5)]),
            release("v1.2-beta", daysAgo: 1, prerelease: true, [("App-1.2b.dmg", 7)]),
        ]
        let s = WidgetSummary.summarise(fullName: "o/App", releases: releases, samples: [], now: now)
        #expect(s.total == 207)
        #expect(s.latestTag == "v1.1")
        #expect(s.latestDownloads == 100)
        #expect(s.lastDay == nil)
        #expect(s.daily.isEmpty)
    }

    @Test func recentDownloadsComeFromItsOwnHistory() {
        var samples: [WidgetSummary.Sample] = []
        for (h, total) in [(26.0, 1_000), (20.0, 1_030), (2.0, 1_090)] {
            samples = WidgetSummary.record(total, at: hoursAgo(h), into: samples)
        }
        samples = WidgetSummary.record(1_100, at: now, into: samples)
        let r = [release("v1", daysAgo: 5, [("a.dmg", 1_100)])]
        let s = WidgetSummary.summarise(fullName: "o/a", releases: r, samples: samples, now: now)
        #expect(s.lastDay == 100)  // against the reading 26 hours ago, the last one before 24 hours
        #expect(s.lastWeek == nil) // history doesn't reach back 7 days yet
        #expect(s.daily == [100])
        #expect(s.trackingSince == hoursAgo(26))
    }

    @Test func historyIsTrimmed() {
        var samples = [WidgetSummary.Sample(date: now.addingTimeInterval(-10 * 86_400), total: 1)]
        samples = WidgetSummary.record(5, at: hoursAgo(1), into: samples)
        samples = WidgetSummary.record(6, at: now.addingTimeInterval(-60), into: samples)
        samples = WidgetSummary.record(7, at: now, into: samples) // within 10 minutes: replaces the last
        #expect(samples.map(\.total) == [5, 7])
    }

    @Test(arguments: [false, true])
    func render(dark: Bool) throws {
        func tile(_ layout: WidgetSummaryView.Layout, _ summary: WidgetSummary?, _ message: String? = nil) -> some View {
            WidgetSummaryView(summary: summary, message: message, layout: layout)
                .padding(16)
                .frame(width: layout == .small ? 170 : 364, height: 170)
                .background(Color(nsColor: .windowBackgroundColor), in: .rect(cornerRadius: 22))
        }
        let fresh = WidgetSummary(fullName: "ElBeeHQ/ElBeePlayer", total: 3_212, latestTag: "v2.4.1", latestDownloads: 411,
                                  lastDay: nil, lastWeek: nil, daily: [], trackingSince: now, updatedAt: now)
        let content = VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 16) { tile(.small, .sample); tile(.medium, .sample) }
            HStack(spacing: 16) { tile(.small, nil); tile(.medium, fresh) }
        }
        .padding(20)
        .tint(.accentColor)
        .background(Color(nsColor: .underPageBackgroundColor))
        .environment(\.colorScheme, dark ? .dark : .light)
        try BrandPreviewTests.record(content, dark: dark, name: "widget")
    }
}

/// Website images of the desktop widget and the menu bar panel with made-up data (DemoCatalogue), as renders.
/// Runs only when asked for:
/// `TEST_RUNNER_ELBEE_WIDGET_SHOTS=light|dark xcodebuild test -only-testing:ElBeeStatsTests/WidgetShots`.
@Suite("Widget website shots", .enabled(if: ProcessInfo.processInfo.environment["ELBEE_WIDGET_SHOTS"] != nil))
@MainActor
struct WidgetShots {
    @Test func render() async throws {
        let dark = ProcessInfo.processInfo.environment["ELBEE_WIDGET_SHOTS"] == "dark"
        // Made-up data (DemoCatalogue), the same as the app's demo mode; nothing is fetched.
        let summary = DemoCatalogue.widgetSummary(for: DemoCatalogue.repos[0], now: .now)
        for (layout, width, name) in [(WidgetSummaryView.Layout.small, 170.0, "widget-small"), (.medium, 364.0, "widget-medium")] {
            let tile = WidgetSummaryView(summary: summary, message: nil, layout: layout)
                .padding(16)
                .frame(width: width, height: 170)
                .background(Color(nsColor: .windowBackgroundColor), in: .rect(cornerRadius: 22, style: .continuous))
                .shadow(color: .black.opacity(dark ? 0.5 : 0.18), radius: 14, y: 6)
                .padding(32)
                .tint(Color("AccentColor"))
                .environment(\.colorScheme, dark ? .dark : .light)
            let renderer = ImageRenderer(content: tile)
            renderer.scale = 2
            renderer.isOpaque = false
            let rep = NSBitmapImageRep(data: try #require(renderer.nsImage?.tiffRepresentation))
            Attachment.record(try #require(rep?.representation(using: .png, properties: [:])), named: "\(name).png")
        }
    }

    /// The menu bar panel: the same `MenuBarView` the MenuBarExtra shows, over the demo store.
    @Test func menuBar() throws {
        let dark = ProcessInfo.processInfo.environment["ELBEE_WIDGET_SHOTS"] == "dark"
        let schema = Schema([TrackedAccount.self, TrackedRepository.self, ReleaseRecord.self, AssetRecord.self, Snapshot.self, ChartNote.self, LinkedSource.self])
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        let model = AppModel(context: container.mainContext)
        model.seedDemoStore(now: .now)
        model.rateLimit.limit = 5_000
        model.rateLimit.remaining = 4_862
        model.rateLimit.isAuthenticated = true
        let panel = MenuBarView()
            .background(Color(nsColor: .windowBackgroundColor), in: .rect(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.separator))
            .padding(32)
            .tint(Color("AccentColor"))
            .environment(model)
            .modelContainer(container)
        // An off-screen hosting view rather than ImageRenderer, which can't draw the AppKit-backed buttons.
        let host = NSHostingView(rootView: panel)
        host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: true)
        window.contentView = host
        window.appearance = host.appearance
        host.layoutSubtreeIfNeeded()
        let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        Attachment.record(try #require(rep.representation(using: .png, properties: [:])), named: "menubar.png")
    }
}
