import SwiftData
import Charts
import SwiftUI

/// Stars over the repository's whole life, rebuilt from GitHub's dated stargazer list on request.
struct StarHistoryCard: View {
    let repository: TrackedRepository
    @Environment(AppModel.self) private var model

    var body: some View {
        let points = repository.starHistory
        let pages = StarHistory.pagesToFetch(stars: repository.stargazersCount)
        let loading = model.loadingStarHistoryIDs.contains(repository.persistentModelID)
        // GitHub only lists stargazer dates to signed-in requests.
        let canLoad = model.hasToken && !model.rateLimit.tokenRejected

        ChartCard(title: "Star History", subtitle: "Since the first star, from GitHub’s stargazer dates", systemImage: "star.fill") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    if let fetched = repository.starHistoryFetchedAt {
                        Text("Updated \(fetched, format: .relative(presentation: .named))").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if loading { ProgressView().controlSize(.small) }
                    Button(points.isEmpty ? "Load Star History" : "Update") {
                        Task { await model.loadStarHistory(for: repository) }
                    }
                    .disabled(loading || pages.isEmpty || !canLoad)
                    .help(canLoad ? "Uses \(pages.count) GitHub API request\(pages.count == 1 ? "" : "s")." : "Needs a Personal Access Token (Settings › GitHub).")
                }

                if points.count >= 2 {
                    let notes = NoteMarkerContent.notes(for: repository, in: ReleaseMarker.range(of: points.map(\.date)))
                    Chart {
                        ForEach(points) { p in
                            AreaMark(x: .value("Date", p.date), y: .value("Stars", p.stars))
                                .foregroundStyle(.linearGradient(colors: [Color.brandAccent.opacity(0.25), Color.brandAccent.opacity(0.02)],
                                                                 startPoint: .top, endPoint: .bottom))
                                .interpolationMethod(.monotone)
                            LineMark(x: .value("Date", p.date), y: .value("Stars", p.stars))
                                .foregroundStyle(Color.brandAccentLine)
                                .lineStyle(StrokeStyle(lineWidth: 2))
                                .interpolationMethod(.monotone)
                        }
                        NoteMarkerContent(notes: notes)
                    }
                    .chartYAxis { AxisMarks { v in AxisGridLine(); AxisValueLabel { if let n = v.as(Int.self) { Text(n.compactFormatted) } } } }
                    .frame(height: 200)
                    if pages.count == StarHistory.samplePages, repository.stargazersCount > StarHistory.samplePages * StarHistory.pageSize {
                        Text("Estimated from \(pages.count) samples across \(repository.stargazersCount.formatted()) stars\(repository.stargazersCount > StarHistory.maxPages * StarHistory.pageSize ? ". GitHub lists only the first 40,000, so the latest part is a straight line to today’s total" : "").")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } else if repository.stargazersCount == 0 {
                    Text("No stars yet.").foregroundStyle(.secondary)
                } else if !canLoad {
                    Text("GitHub records when each star was given, but shares the dates only with a Personal Access Token. Add one in Settings to chart stars from the very first one.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else if !loading {
                    Text("GitHub records when each star was given, so the chart can start from the very first one, not just from when you began tracking. Loading uses \(pages.count) request\(pages.count == 1 ? "" : "s").")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}
