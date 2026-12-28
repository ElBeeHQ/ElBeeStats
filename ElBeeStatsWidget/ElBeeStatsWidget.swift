import AppIntents
import SwiftUI
import WidgetKit

@main
struct ElBeeStatsWidgets: WidgetBundle {
    var body: some Widget { DownloadsWidget() }
}

struct DownloadsWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "Downloads", intent: RepositoryIntent.self, provider: DownloadsProvider()) { entry in
            DownloadsWidgetView(entry: entry)
        }
        .configurationDisplayName("Downloads")
        .description("A repository's release downloads, with today's and the last 7 days'. Refreshes about every hour.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct RepositoryIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Repository"
    static let description = IntentDescription("Choose the GitHub repository to show.")

    @Parameter(title: "Repository", description: "owner/repo, or the repository's GitHub link")
    var repository: String?
}

struct DownloadsEntry: TimelineEntry {
    let date: Date
    let summary: WidgetSummary?
    /// Shown instead of figures when there are none, or under the last figures when they couldn't be updated.
    let message: String?
    /// The figures are the last ones read, because GitHub couldn't be reached this time.
    var isStale = false
    var repositoryURL: URL? { summary.flatMap { URL(string: "https://github.com/\($0.fullName)/releases") } }
}

struct DownloadsWidgetView: View {
    let entry: DownloadsEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        WidgetSummaryView(summary: entry.summary, message: entry.message, layout: family == .systemMedium ? .medium : .small)
            .widgetURL(entry.repositoryURL)
            .containerBackground(.background, for: .widget)
    }
}

struct DownloadsProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> DownloadsEntry {
        DownloadsEntry(date: .now, summary: .sample, message: nil)
    }

    func snapshot(for configuration: RepositoryIntent, in context: Context) async -> DownloadsEntry {
        if context.isPreview && configuration.repository == nil { return placeholder(in: context) }
        return await load(configuration)
    }

    func timeline(for configuration: RepositoryIntent, in context: Context) async -> Timeline<DownloadsEntry> {
        let entry = await load(configuration)
        return Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(entry.summary == nil || entry.isStale ? 30 * 60 : 60 * 60)))
    }

    private func load(_ configuration: RepositoryIntent) async -> DownloadsEntry {
        guard let input = configuration.repository, !input.isEmpty else {
            return DownloadsEntry(date: .now, summary: nil, message: nil)
        }
        guard let fullName = WidgetSummary.repository(from: input) else {
            return DownloadsEntry(date: .now, summary: nil, message: "“\(input)” isn't a repository. Enter owner/repo.")
        }
        let now = Date.now
        let defaults = UserDefaults.standard
        let historyKey = "history." + fullName.lowercased()
        let summaryKey = "summary." + fullName.lowercased()
        do {
            let releases = try await ReleaseFetcher.releases(of: fullName)
            let old = defaults.data(forKey: historyKey).flatMap { try? JSONDecoder().decode([WidgetSummary.Sample].self, from: $0) } ?? []
            let total = releases.filter { !$0.draft }.reduce(0) { $0 + $1.downloads }
            let samples = WidgetSummary.record(total, at: now, into: old)
            defaults.set(try? JSONEncoder().encode(samples), forKey: historyKey)
            let summary = WidgetSummary.summarise(fullName: fullName, releases: releases, samples: samples, now: now)
            defaults.set(try? JSONEncoder().encode(summary), forKey: summaryKey)
            return DownloadsEntry(date: now, summary: summary, message: nil)
        } catch {
            let failure = error as? ReleaseFetcher.Failure
            // Offline or over GitHub's limit: keep showing the last figures, and say when they're from.
            if failure?.keepsLastFigures ?? true,
               let last = defaults.data(forKey: summaryKey).flatMap({ try? JSONDecoder().decode(WidgetSummary.self, from: $0) }) {
                return DownloadsEntry(date: now, summary: last, message: WidgetSummary.staleNote(updatedAt: last.updatedAt, now: now), isStale: true)
            }
            return DownloadsEntry(date: now, summary: nil, message: failure?.message ?? "Couldn't reach GitHub. Trying again soon.")
        }
    }
}

/// Reads a public repository's releases from GitHub, without a token (the widget can't read the app's Keychain item).
enum ReleaseFetcher {
    struct Failure: Error {
        let message: String
        /// The problem is passing (offline, rate limit), so the widget keeps its last figures.
        var keepsLastFigures = true
    }

    /// Most pages read (100 releases each). Requests without a token are limited to 60 an hour.
    static let maxPages = 20

    static func releases(of fullName: String) async throws -> [WidgetSummary.Release] {
        guard var next = URL(string: "https://api.github.com/repos/\(fullName)/releases?per_page=100") else {
            throw Failure(message: "That repository name isn't valid.", keepsLastFigures: false)
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var all: [WidgetSummary.Release] = []
        for _ in 0..<maxPages {
            var request = URLRequest(url: next, timeoutInterval: 20)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
            request.setValue("ElBeeStats-Widget", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: request)
            let http = response as? HTTPURLResponse
            switch http?.statusCode ?? 0 {
            case 200: break
            case 404: throw Failure(message: "\(fullName) wasn't found. The widget can only show public repositories.", keepsLastFigures: false)
            case 403, 429: throw Failure(message: "GitHub's hourly request limit was reached. The widget will try again later.")
            default: throw Failure(message: "GitHub didn't answer. Trying again soon.")
            }
            all += try decoder.decode([WidgetSummary.Release].self, from: data)
            // A next page the widget won't follow (not on api.github.com) would leave a partial list and a lower
            // total, so keep the last figures instead.
            let link: URL?
            do { link = try GitHubPaging.nextPage(from: http?.value(forHTTPHeaderField: "Link")) } catch {
                throw Failure(message: "GitHub's answer couldn't be read. Trying again soon.")
            }
            guard let url = link else { return all }
            next = url
        }
        // A partial list would show too few downloads.
        throw Failure(message: "\(fullName) has more releases than the widget reads.", keepsLastFigures: false)
    }
}
