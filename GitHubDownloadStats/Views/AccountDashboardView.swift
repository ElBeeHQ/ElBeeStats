import Charts
import SwiftData
import SwiftUI

/// Combined statistics across every visible repository of a followed account.
struct AccountDashboardView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    let account: TrackedAccount

    var body: some View {
        let summary = AccountSummary(account: account)
        let syncing = model.isSyncing(account) || account.repositories.contains(where: model.isRefreshing)

        PageScroll {
            header

            ChartCard(title: "Downloads in the last 7 days", systemImage: "arrow.down.circle", takeaway: lead(summary),
                      table: summary.combinedHistory.count < 2 ? nil : { ChartTable(columns: ["Day", "All downloads"], rows: summary.combinedHistory.reversed().map {
                          [$0.date.formatted(date: .abbreviated, time: .omitted), $0.value.formatted()]
                      }) }, isLead: true) {
                if summary.combinedHistory.count >= 2 {
                    VStack(alignment: .leading, spacing: Space.s) {
                        Text("All downloads over time").font(.subheadline.weight(.medium))
                        Chart(summary.combinedHistory) { p in
                            AreaMark(x: .value("Day", p.date, unit: .day), y: .value("Downloads", p.value))
                                .foregroundStyle(.linearGradient(colors: [.accentColor.opacity(0.25), .accentColor.opacity(0.02)],
                                                                 startPoint: .top, endPoint: .bottom))
                            LineMark(x: .value("Day", p.date, unit: .day), y: .value("Downloads", p.value))
                                .foregroundStyle(Color.brandAccentLine)
                        }
                        .chartYScale(domain: .automatic(includesZero: false))
                        .frame(height: 200)
                    }
                } else {
                    EmptySection("The chart needs figures from two different days.")
                }
            }

            FigureRow(figures: [
                .init(title: "All downloads", value: summary.totalDownloads.formatted(),
                      note: "Across \(summary.repos.count.formatted()) \(summary.repos.count == 1 ? "repository" : "repositories")"),
                .init(title: "Last 7 days", value: summary.hasDeltaHistory ? summary.delta7d.signedFormatted : "—",
                      note: summary.hasDeltaHistory ? "All of them together" : "Appears after the next refresh", isRise: summary.delta7d > 0),
                .init(title: "Stars", value: summary.repos.reduce(0) { $0 + $1.repository.stargazersCount }.formatted(), note: "People who bookmarked them on GitHub"),
                .init(title: "With something to download", value: "\(summary.reposWithReleases.formatted()) of \(summary.repos.count.formatted())",
                      note: summary.reposWithReleases == summary.repos.count ? "All of them have releases" : "The rest have no releases"),
            ])

            topRepositories(summary)
            allRepositories(summary)
        }
        .navigationTitle("@\(account.login)")
        .navigationSubtitle(account.isOrganization ? "Organisation" : "Person")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                RateLimitIndicator()
                Button {
                    Task { await model.userRefreshAccount(account) }
                } label: {
                    if syncing { ProgressView().controlSize(.small) } else { Label("Refresh", systemImage: "arrow.clockwise") }
                }
                .disabled(syncing)
                .help("Check for new repositories and refresh all of them (⌘R)")
            }
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 14) {
            AvatarView(urlString: account.avatarURL, size: 52)
            VStack(alignment: .leading, spacing: 4) {
                Text(account.displayName ?? account.login).font(.title2.bold())
                Text("@\(account.login)").foregroundStyle(.secondary)
                if let synced = account.lastSyncedAt {
                    Text("Checked for new repositories \(synced, format: .relative(presentation: .named))")
                        .font(.callout).foregroundStyle(.secondary)
                }
                if let error = account.lastSyncError {
                    Label(error, systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(Color.statusWarning)
                }
            }
            Spacer()
            if let url = (account.htmlURL ?? "https://github.com/\(account.login)").asURL {
                Button { openURL(url) } label: { Label("Open on GitHub", systemImage: "safari") }
            }
        }
    }

    private func topRepositories(_ summary: AccountSummary) -> some View {
        let top = summary.repos.filter { $0.downloads > 0 }.prefix(10)
        return ChartCard(title: "Most downloaded", systemImage: "chart.bar",
                         table: top.isEmpty ? nil : { ChartTable(columns: ["Repository", "All downloads"], rows: top.map { [$0.repository.name, $0.downloads.formatted()] }) }) {
            if top.isEmpty {
                EmptySection("No downloads yet.")
            } else {
                Chart(Array(top)) { stat in
                    BarMark(x: .value("Downloads", stat.downloads), y: .value("Repository", stat.repository.name))
                        .foregroundStyle(Color.accentColor.gradient)
                        .annotation(position: .trailing) {
                            Text(stat.downloads.compactFormatted).font(.caption2).foregroundStyle(.secondary)
                        }
                }
                .chartYScale(domain: top.map(\.repository.name))
                .chartYAxis { AxisMarks(position: .leading) { _ in AxisValueLabel() } }
                .chartXAxis(.hidden)
                .frame(height: CGFloat(max(top.count, 2)) * 28)
            }
        }
    }

    private func lead(_ summary: AccountSummary) -> Takeaway {
        guard summary.hasDeltaHistory else {
            return Takeaway("The history of this account starts here.", "Changes appear after the next refresh.", tone: .unknown)
        }
        return .topRepository(summary.repos.map { ($0.repository.name, max($0.delta7d ?? 0, 0)) }.filter { $0.1 > 0 }.sorted { $0.1 > $1.1 },
                              period: "in the last 7 days")
    }

    private func allRepositories(_ summary: AccountSummary) -> some View {
        ChartCard(title: "Every repository", systemImage: "list.bullet") {
            VStack(spacing: 0) {
                HStack {
                    Text("Repository")
                    Spacer()
                    Text("Downloads").frame(width: 90, alignment: .trailing)
                    Text("Last 7 days").frame(width: 90, alignment: .trailing)
                    Text("A day").frame(width: 90, alignment: .trailing)
                }
                .font(.callout).foregroundStyle(.secondary).padding(.bottom, 6)
                ForEach(summary.repos) { stat in
                    Divider()
                    repoButton(stat) {
                        Text(stat.downloads.formatted()).frame(width: 90, alignment: .trailing)
                        Text(stat.delta7d.map(\.signedFormatted) ?? "—").frame(width: 90, alignment: .trailing)
                            .foregroundStyle((stat.delta7d ?? 0) > 0 ? Color.statusRise : .secondary)
                        Text(stat.perDay.perDayFormatted).frame(width: 90, alignment: .trailing).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 5)
                }
            }
            .monospacedDigit()
        }
    }

    private func repoButton<Trailing: View>(_ stat: AccountSummary.RepoStat, @ViewBuilder trailing: () -> Trailing) -> some View {
        Button {
            model.selectedRepositoryID = stat.repository.persistentModelID
            model.detailTab = .overview
        } label: {
            HStack {
                Text(stat.repository.name).lineLimit(1)
                if stat.repository.isNewlyDiscovered { Badge(text: "New", color: .brandAccentText) }
                if stat.repository.releases.isEmpty && stat.repository.lastRefreshedAt != nil {
                    Text("No releases").font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                trailing()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
