import SwiftUI

/// What happened lately, on one page: the sentence, the chart behind it, a few figures, and what else stands out.
struct OverviewView: View {
    let repository: TrackedRepository
    let metrics: RepositoryMetrics
    @Environment(AppModel.self) private var model
    @AppStorage(SettingsKeys.statsRange) private var range = StatsRange.month

    var body: some View {
        let stats = RangeStats(repository: repository, range: range)

        PageScroll {
            RepositoryHeaderView(repository: repository)
            RangePicker()

            ChartCard(title: "Downloads", systemImage: "arrow.down.circle", takeaway: stats.takeaway,
                      table: stats.comparison.current == nil ? nil : { HistoryChart.table(repository, range: range) }, isLead: true) {
                if stats.comparison.current != nil {
                    HistoryChart(repository: repository, range: range, showsControls: false)
                }
            }

            FigureRow(figures: figures)
            standsOut(stats)
            if let release = metrics.latestRelease { newestRelease(release) }
        }
    }

    private var figures: [FigureRow.Figure] {
        let excluded = metrics.updateCheckTotal + metrics.checksumTotal
        var figures = [
            FigureRow.Figure(title: "All downloads", value: metrics.totalDownloads.formatted(),
                             note: !metrics.includeAuxiliary && excluded > 0 ? "Without \(excluded.formatted()) by software checking for updates"
                                : repository.releases.isEmpty ? "No releases yet" : "Since the first release"),
            FigureRow.Figure(title: "New since last refresh", value: metrics.deltaSincePrevious?.signedFormatted ?? "—",
                             note: metrics.previousRefresh.map { "Compared with \($0.formatted(.relative(presentation: .named)))" } ?? "Appears after the next refresh",
                             isRise: (metrics.deltaSincePrevious ?? 0) > 0),
        ]
        if let latest = metrics.latestRelease {
            figures.append(.init(title: "Newest release", value: latest.totalDownloads.formatted(), note: "Downloads of \(latest.tagName)"))
        }
        figures.append(.init(title: "Stars", value: repository.stargazersCount.formatted(), note: "People who bookmarked it on GitHub"))
        return figures
    }

    // MARK: What stands out

    private struct Finding: Identifiable {
        let takeaway: Takeaway
        let systemImage: String
        let tab: DetailTab
        var id: String { takeaway.headline }
    }

    private func findings(_ stats: RangeStats) -> [Finding] {
        var all: [Finding] = []
        func add(_ takeaway: Takeaway?, _ image: String, _ tab: DetailTab) {
            if let takeaway, takeaway.tone != .unknown { all.append(.init(takeaway: takeaway, systemImage: image, tab: tab)) }
        }
        add(CommunityCard.takeaway(.stars, repository: repository, range: range), "star", .audience)
        if stats.hasFiles {
            add(stats.versionsTakeaway, "tag", .releases)
            add(LaunchComparisonCard.takeaway(LaunchComparisonCard.curves(for: repository)), "flag", .releases)
            let trend = TrendSummary(repository: repository, metrics: metrics)
            if trend.daily.count >= 2 { add(TrendCard.takeaway(trend), "chart.line.uptrend.xyaxis", .downloads) }
        }
        return all
    }

    @ViewBuilder private func standsOut(_ stats: RangeStats) -> some View {
        let findings = findings(stats)
        if !findings.isEmpty {
            ChartCard(title: "What stands out", systemImage: "text.magnifyingglass") {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(findings) { finding in
                        Button { model.detailTab = finding.tab } label: {
                            HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                                Image(systemName: finding.systemImage).foregroundStyle(.secondary).frame(width: 20)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(finding.takeaway.headline).font(.body.weight(.medium))
                                    if let detail = finding.takeaway.detail { Text(detail).font(.callout).foregroundStyle(.secondary) }
                                }
                                .fixedSize(horizontal: false, vertical: true)
                                .multilineTextAlignment(.leading)
                                Spacer(minLength: Space.s)
                                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                            }
                            .padding(.vertical, Space.s)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityElement(children: .ignore)
                        .accessibilityAddTraits(.isButton)
                        .accessibilityLabel(finding.takeaway.spoken)
                        .accessibilityHint("Opens \(finding.tab.rawValue)")
                        .accessibilityAction { model.detailTab = finding.tab }
                    }
                }
            }
        }
    }

    private func newestRelease(_ release: ReleaseRecord) -> some View {
        let name = release.name.flatMap { $0.isEmpty || $0 == release.tagName ? nil : $0 }
        return ChartCard(title: "Newest release", systemImage: "shippingbox") {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text([release.tagName, name].compactMap { $0 }.joined(separator: ": ")).font(.body.weight(.medium))
                    Text("Came out \(release.sortDate.formatted(.relative(presentation: .named))), on \(release.sortDate.formatted(date: .long, time: .omitted))")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Read the Notes") { model.detailTab = .releases }
            }
        }
    }
}

// MARK: - Header

struct RepositoryHeaderView: View {
    let repository: TrackedRepository
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(alignment: .top, spacing: Space.m) {
                AvatarView(urlString: repository.ownerAvatarURL, size: 44)
                VStack(alignment: .leading, spacing: Space.xs) {
                    HStack(spacing: Space.s) {
                        Text(repository.fullName).font(.title2.bold()).textSelection(.enabled)
                        if repository.visibility == "private" { tag("Private") }
                        if repository.isArchived { tag("Archived") }
                        if repository.isFork { tag("Fork") }
                    }
                    if let description = repository.repoDescription, !description.isEmpty {
                        Text(description).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    if !facts.isEmpty { Text(facts).font(.callout).foregroundStyle(.secondary) }
                }
                Spacer()
                if let url = repository.htmlURL.flatMap(URL.init(string:)) {
                    Button { openURL(url) } label: { Label("Open on GitHub", systemImage: "safari") }
                }
            }
            RefreshProblem(repository: repository)
        }
    }

    private var facts: String {
        var parts: [String] = []
        if let refreshed = repository.lastRefreshedAt { parts.append("Updated \(refreshed.formatted(.relative(presentation: .named)))") }
        if let pushed = repository.pushedAt { parts.append("code last changed \(pushed.formatted(.relative(presentation: .named)))") }
        if let license = repository.licenseSPDX ?? repository.licenseName, license != "NOASSERTION" { parts.append("\(license) licence") }
        return parts.joined(separator: " · ")
    }

    private func tag(_ text: String) -> some View {
        Text(text)
            .font(.callout.weight(.medium))
            .padding(.horizontal, 7).padding(.vertical, 1)
            .overlay(Capsule().strokeBorder(.secondary.opacity(0.5)))
            .foregroundStyle(.secondary)
    }
}

/// Why the last refresh didn't work, on the page, with a way to try again. The figures below are the last good ones.
struct RefreshProblem: View {
    let repository: TrackedRepository
    @Environment(AppModel.self) private var model

    var body: some View {
        if let error = repository.lastError {
            HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.statusWarning)
                VStack(alignment: .leading, spacing: 2) {
                    Text("The last refresh didn’t work").font(.body.weight(.medium))
                    Text(error).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                    if repository.lastRefreshedAt != nil {
                        Text("You’re seeing the figures from before it.").font(.callout).foregroundStyle(.secondary)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button("Try Again") { Task { await model.userRefresh(repository) } }
                    .disabled(model.isRefreshing(repository))
            }
            .padding(Space.m)
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.statusWarning.opacity(0.5)))
        }
    }
}
