import SwiftData
import SwiftUI

/// Under the stars chart: gets the dates of the stars given before tracking began, from GitHub's own list. The chart
/// then starts at the very first star.
struct StarHistoryLoader: View {
    let repository: TrackedRepository
    @Environment(AppModel.self) private var model

    var body: some View {
        let pages = StarHistory.pagesToFetch(stars: repository.stargazersCount)
        let id = repository.persistentModelID
        let loading = model.loadingStarHistoryIDs.contains(id)
        let loaded = !repository.starHistory.isEmpty
        // GitHub only lists stargazer dates to signed-in requests.
        let canLoad = model.hasToken && !model.rateLimit.tokenRejected

        if repository.stargazersCount > 0 {
            VStack(alignment: .leading, spacing: Space.s) {
                if let error = model.starHistoryErrors[id] {
                    Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Color.statusWarning)
                }
                HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                    Text(text(pages: pages.count, loaded: loaded, canLoad: canLoad)).foregroundStyle(.secondary)
                    Spacer(minLength: Space.s)
                    if loading { ProgressView().controlSize(.small) }
                    if canLoad {
                        Button(loaded ? "Update" : "Load Earlier Stars") { Task { await model.loadStarHistory(for: repository) } }
                            .disabled(loading || pages.isEmpty)
                            .help("Asks GitHub \(Takeaway.count(pages.count, "time")) from your hourly limit")
                    } else if !loaded {
                        SettingsLink { Text("Add a Token…") }
                    }
                }
            }
            .font(.callout)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func text(pages: Int, loaded: Bool, canLoad: Bool) -> String {
        guard loaded else {
            return canLoad ? "GitHub knows when each star was given, so this chart can start from the very first one."
                : "GitHub knows when each star was given, but shares it only when you add a token."
        }
        var text = "Dates from before you added this repository come from GitHub"
        if let fetched = repository.starHistoryFetchedAt { text += ", updated \(fetched.formatted(.relative(presentation: .named)))" }
        text += "."
        guard repository.stargazersCount > StarHistory.samplePages * StarHistory.pageSize else { return text }
        text += " With this many stars, that part is drawn from \(pages) samples."
        if repository.stargazersCount > StarHistory.maxPages * StarHistory.pageSize { text += " GitHub lists only the first 40,000." }
        return text
    }
}
