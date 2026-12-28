import AppKit
import SwiftUI
import Testing
@testable import ElBee_Stats

/// Renders the main Overview cards in Light and Dark and attaches them to the test results,
/// so brand colours can be checked without opening the app.
@Suite("Brand previews")
@MainActor
struct BrandPreviewTests {
    @Test(arguments: [false, true])
    func overviewCards(dark: Bool) throws {
        let f = try Fixture()
        let metrics = RepositoryMetrics(repository: f.repo, now: f.now)
        let content = VStack(alignment: .leading, spacing: 16) {
            BrandLockup(size: 20)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 14)], spacing: 14) {
                KPICard(title: "Total Asset Downloads", value: metrics.totalDownloads.formatted(),
                        systemImage: "arrow.down.circle.fill", tint: .brandAccentText, footnote: "Real downloads")
                KPICard(title: "Latest Release Downloads", value: metrics.latestReleaseDownloads.formatted(),
                        systemImage: "tag.fill", tint: .brandAccentText, footnote: "v1.0")
                KPICard(title: "Update Checks", value: metrics.updateCheckTotal.formatted(),
                        systemImage: "arrow.triangle.2.circlepath.circle.fill", tint: .brandAccentText, footnote: "Feed files")
            }
            ChartCard(title: "Downloads per Release", subtitle: "Stacked by asset type", systemImage: "chart.bar.fill") {
                ReleaseDownloadsChart(repository: f.repo)
            }
            HStack(alignment: .top, spacing: 14) {
                PlatformBreakdownCard(repository: f.repo, metrics: metrics)
                AdoptionCard(metrics: metrics)
            }
            ChartCard(title: "Download History", subtitle: "Snapshots", systemImage: "chart.xyaxis.line") {
                HistoryChart(repository: f.repo)
            }
            HStack {
                Badge(text: "New", color: .brandAccentText)
                Badge(text: "Pre", color: .secondary)
                ProgressView(value: 0.6).frame(width: 160)
                Button("Default") {}.buttonStyle(.borderedProminent)
                Toggle("Toggle", isOn: .constant(true)).toggleStyle(.switch)
            }
        }
        .padding(20)
        .frame(width: 1000)
        .background(Color(nsColor: .textBackgroundColor))
        .environment(\.colorScheme, dark ? .dark : .light)

        // Draw in a real (off-screen) window so the app's accent colour and native controls render as in the app.
        let host = NSHostingView(rootView: content)
        host.frame.size = host.fittingSize
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        host.display()
        var png: Data?
        if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: rep)
            png = rep.representation(using: .png, properties: [:])
        }
        let data = try #require(png)
        Attachment.record(data, named: dark ? "overview-dark.png" : "overview-light.png")
    }

    /// The 1.2.0 cards: new installs vs updates, and a note on the download history.
    @Test(arguments: [false, true])
    func installsAndNotes(dark: Bool) throws {
        let f = try Fixture()
        let context = f.container.mainContext
        for (index, (tag, days, installs, updates)) in [("v1.1", 4.0, 120, 340), ("v1.2", 1.0, 80, 510)].enumerated() {
            let release = ReleaseRecord(releaseID: 2 + index, tagName: tag, targetCommitish: "main",
                                        createdAt: f.now.addingTimeInterval(-days * 86_400), prerelease: false, draft: false,
                                        htmlURL: "https://github.com/octocat/hello/releases/\(tag)")
            release.publishedAt = release.createdAt
            context.insert(release)
            release.repository = f.repo
            for (offset, name, count) in [(0, "Hello-\(tag).dmg", installs), (1, "Hello-\(tag).zip", updates)] {
                let asset = AssetRecord(assetID: 100 + index * 10 + offset, name: name, downloadCount: count, size: 1_000,
                                        contentType: "application/octet-stream", state: "uploaded",
                                        createdAt: release.createdAt, updatedAt: release.createdAt, browserDownloadURL: "https://x/\(name)")
                context.insert(asset)
                asset.release = release
            }
        }
        let note = ChartNote(date: f.now.addingTimeInterval(-6 * 86_400), text: "Posted on Reddit")
        context.insert(note)
        note.repository = f.repo
        try context.save()

        let split = InstallSplit(repository: f.repo, now: f.now)
        #expect(split.installs == 300 + 120 + 80)
        #expect(split.updates == 340 + 510)
        #expect(split.releases.map(\.tagName) == ["v1.1", "v1.2"])

        let content = VStack(alignment: .leading, spacing: 16) {
            InstallSplitCard(split: split)
            ChartCard(title: "Download History", subtitle: "Snapshots", systemImage: "chart.xyaxis.line") {
                HistoryChart(repository: f.repo)
            }
        }
        .padding(20)
        .frame(width: 900)
        .background(Color(nsColor: .textBackgroundColor))
        .environment(\.colorScheme, dark ? .dark : .light)
        .modelContainer(f.container)
        try Self.record(content, dark: dark, name: "installs-notes")
    }

    /// The 1.3.0 cards: star history and release launches laid over each other.
    @Test(arguments: [false, true])
    func starsAndLaunches(dark: Bool) throws {
        let f = try Fixture()
        let context = f.container.mainContext
        let day = 86_400.0
        // Three releases 12 days apart, each tracked from before it came out.
        let tags = [("v1.1", 26.0, 9.0), ("v1.2", 14.0, 14.0), ("v1.3", 2.0, 22.0)]
        for (index, (tag, ago, _)) in tags.enumerated() {
            let release = ReleaseRecord(releaseID: 10 + index, tagName: tag, targetCommitish: "main",
                                        createdAt: f.now.addingTimeInterval(-ago * day), prerelease: false, draft: false,
                                        htmlURL: "https://github.com/octocat/hello/releases/\(tag)")
            release.publishedAt = release.createdAt
            context.insert(release)
            release.repository = f.repo
            let asset = AssetRecord(assetID: 200 + index, name: "Hello-\(tag).dmg", downloadCount: 0, size: 1_000,
                                    contentType: "application/x-apple-diskimage", state: "uploaded",
                                    createdAt: release.createdAt, updatedAt: release.createdAt, browserDownloadURL: "https://x/\(tag)")
            context.insert(asset)
            asset.release = release
        }
        for step in stride(from: 30.0, through: 0, by: -0.5) {
            var counts: [Int: Int] = [:]
            for (index, (_, ago, rate)) in tags.enumerated() where step < ago {
                let age = ago - step
                counts[200 + index] = Int(rate * 10 * (1 - exp(-age / 3)) + rate * age)
            }
            let snap = Snapshot(timestamp: f.now.addingTimeInterval(-step * day), totalDownloads: counts.values.reduce(0, +), assetCounts: counts)
            context.insert(snap)
            snap.repository = f.repo
        }
        f.repo.stargazersCount = 1_240
        f.repo.starHistory = (0...40).map { i in
            StarPoint(date: f.now.addingTimeInterval(Double(i - 40) * 9 * day), stars: Int(1_240 * pow(Double(i) / 40, 1.6)))
        }
        f.repo.starHistoryFetchedAt = f.now
        try context.save()

        let curves = LaunchComparisonCard.curves(for: f.repo)
        #expect(curves.map(\.tagName) == ["v1.1", "v1.2", "v1.0", "v1.3"])

        let content = VStack(alignment: .leading, spacing: 16) {
            StarHistoryCard(repository: f.repo)
            LaunchComparisonCard(repository: f.repo)
        }
        .padding(20)
        .frame(width: 900)
        .background(Color(nsColor: .textBackgroundColor))
        .environment(\.colorScheme, dark ? .dark : .light)
        .environment(AppModel(context: context))
        .modelContainer(f.container)
        try Self.record(content, dark: dark, name: "stars-launches")
    }

    /// ElBeeHQ's company logo (E1): the hive at each size, the lockup and the "Made by" credit.
    @Test(arguments: [false, true])
    func companyLogo(dark: Bool) throws {
        let content = VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .bottom, spacing: 20) {
                ForEach([16.0, 32, 40, 64, 128], id: \.self) { size in ElBeeHQHive(size: size) }
            }
            ElBeeHQLockup(size: 22)
            MadeByElBeeHQ()
        }
        .padding(24)
        .background(Color(nsColor: .windowBackgroundColor))
        .environment(\.colorScheme, dark ? .dark : .light)
        try Self.record(content, dark: dark, name: "company-logo")
        #expect(ElBeeHQHive(size: 39).isSmall)
        #expect(!ElBeeHQHive(size: 40).isSmall)
        // The About window links to ElBeeHQ.com beneath the lockup, with a tooltip.
        let credits = MadeByElBeeHQ.aboutCredits(dark: dark)
        let linkRange = (credits.string as NSString).range(of: "ElBeeHQ.com")
        #expect(linkRange.location != NSNotFound)
        #expect(credits.attribute(.link, at: linkRange.location, effectiveRange: nil) as? URL == URL(string: "https://elbeehq.com"))
        #expect(credits.attribute(.toolTip, at: linkRange.location, effectiveRange: nil) as? String == "Open the ElBeeHQ website")
        #expect(credits.attribute(.attachment, at: 0, effectiveRange: nil) != nil)
        // The GPL's legal notices: the licence, no warranty, and a link to the source.
        #expect(credits.string.contains("GNU GPL v3") && credits.string.contains("no warranty"))
        let sourceRange = (credits.string as NSString).range(of: "Licence and source")
        #expect(sourceRange.location != NSNotFound)
        #expect(credits.attribute(.link, at: sourceRange.location, effectiveRange: nil) as? URL == URL(string: "https://github.com/ElBeeHQ/ElBeeStats"))
        // It all fits the credits area of the About window (284 pt wide with margins, about 139 pt tall).
        let height = credits.boundingRect(with: NSSize(width: 250, height: 1000), options: [.usesLineFragmentOrigin]).height
        #expect(height <= 130, "The About window would cut off the credits (\(height) pt)")
        // The app carries both licences.
        #expect(Bundle.main.url(forResource: "GPL-3.0", withExtension: "txt") != nil)
        #expect(Bundle.main.url(forResource: "Sparkle-LICENSE", withExtension: "txt") != nil)
        // The lockup must be at least 110 pt wide.
        let width = NSHostingView(rootView: ElBeeHQLockup(size: 22)).fittingSize.width
        #expect(width >= 110)
    }

    static func record(_ content: some View, dark: Bool, name: String) throws {
        let host = NSHostingView(rootView: content)
        host.frame.size = host.fittingSize
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        host.display()
        var png: Data?
        if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: rep)
            png = rep.representation(using: .png, properties: [:])
        }
        Attachment.record(try #require(png), named: "\(name)-\(dark ? "dark" : "light").png")
    }
}
