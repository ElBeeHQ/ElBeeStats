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

        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 14)], spacing: 14) {
                    KPICard(title: "Total Downloads", value: summary.totalDownloads.formatted(),
                            systemImage: "arrow.down.circle.fill", tint: .brandAccentText,
                            footnote: "Across \(summary.repos.count.formatted()) repositories")
                    KPICard(title: "Last 7 Days", value: summary.hasDeltaHistory ? summary.delta7d.signedFormatted : "—",
                            systemImage: "calendar.badge.clock", tint: .brandAccentText,
                            footnote: summary.hasDeltaHistory ? "Sum of each repository’s 7-day change" : "Needs two refreshes")
                    KPICard(title: "Repositories with Releases",
                            value: "\(summary.reposWithReleases.formatted()) of \(summary.repos.count.formatted())",
                            systemImage: "tag.fill", tint: .brandAccentText,
                            footnote: "Visible repositories only")
                    KPICard(title: "Bandwidth Served", value: summary.totalBandwidth.byteFormatted,
                            systemImage: "externaldrive.fill.badge.icloud", tint: .brandAccentText,
                            footnote: summary.updateChecks > 0 ? "\(summary.updateChecks.formatted()) update checks" : "All files")
                }

                ChartCard(title: "Combined Download History", subtitle: "All visible repositories, one point per day", systemImage: "chart.xyaxis.line") {
                    if summary.combinedHistory.count >= 2 {
                        Chart(summary.combinedHistory) { p in
                            AreaMark(x: .value("Day", p.date, unit: .day), y: .value("Downloads", p.value))
                                .foregroundStyle(.linearGradient(colors: [.accentColor.opacity(0.25), .accentColor.opacity(0.02)],
                                                                 startPoint: .top, endPoint: .bottom))
                            LineMark(x: .value("Day", p.date, unit: .day), y: .value("Downloads", p.value))
                                .foregroundStyle(Color.brandAccentLine)
                        }
                        .chartYScale(domain: .automatic(includesZero: false))
                        .frame(height: 200)
                    } else {
                        Text("Builds up as refreshes happen on different days.")
                            .foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 80, alignment: .leading)
                    }
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 420), spacing: 14, alignment: .top)], spacing: 14) {
                    topRepositories(summary)
                    fastestGrowing(summary)
                }

                allRepositories(summary)
            }
            .padding(20)
            .frame(maxWidth: 1400, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("@\(account.login)")
        .navigationSubtitle(account.isOrganization ? "Organization" : "User")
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
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let error = account.lastSyncError {
                    Label(error, systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange)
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
        return ChartCard(title: "Top Repositories", subtitle: "By total downloads", systemImage: "trophy") {
            if top.isEmpty {
                Text("No downloads yet.").foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 80, alignment: .leading)
            } else {
                Chart(Array(top)) { stat in
                    BarMark(x: .value("Downloads", stat.downloads), y: .value("Repository", stat.repository.name))
                        .foregroundStyle(Color.accentColor.gradient)
                        .annotation(position: .trailing) {
                            Text(stat.downloads.compactFormatted).font(.caption2).foregroundStyle(.secondary)
                        }
                }
                .chartYScale(domain: top.map(\.repository.name))
                .frame(height: CGFloat(max(top.count, 2)) * 28)
            }
        }
    }

    private func fastestGrowing(_ summary: AccountSummary) -> some View {
        let growing = summary.repos.filter { ($0.delta7d ?? 0) > 0 }.sorted { ($0.delta7d ?? 0) > ($1.delta7d ?? 0) }.prefix(6)
        return ChartCard(title: "Fastest Growing", subtitle: "Downloads gained in the last 7 days", systemImage: "flame") {
            if growing.isEmpty {
                Text(summary.hasDeltaHistory ? "No repository gained downloads in the last 7 days." : "Needs at least two refreshes.")
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 80, alignment: .leading)
            } else {
                VStack(spacing: 8) {
                    ForEach(Array(growing)) { stat in
                        repoButton(stat) {
                            Text((stat.delta7d ?? 0).signedFormatted).monospacedDigit().foregroundStyle(.green)
                        }
                    }
                }
            }
        }
    }

    private func allRepositories(_ summary: AccountSummary) -> some View {
        ChartCard(title: "All Repositories", subtitle: "Click one to open it", systemImage: "list.bullet") {
            VStack(spacing: 0) {
                HStack {
                    Text("Repository")
                    Spacer()
                    Text("Downloads").frame(width: 90, alignment: .trailing)
                    Text("7 days").frame(width: 70, alignment: .trailing)
                    Text("Per day").frame(width: 70, alignment: .trailing)
                }
                .font(.caption).foregroundStyle(.secondary).padding(.bottom, 6)
                ForEach(summary.repos) { stat in
                    Divider()
                    repoButton(stat) {
                        Text(stat.downloads.formatted()).frame(width: 90, alignment: .trailing)
                        Text(stat.delta7d.map(\.signedFormatted) ?? "—").frame(width: 70, alignment: .trailing)
                            .foregroundStyle((stat.delta7d ?? 0) > 0 ? .green : .secondary)
                        Text(stat.perDay.perDayFormatted).frame(width: 70, alignment: .trailing).foregroundStyle(.secondary)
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
                    Text("no releases").font(.caption).foregroundStyle(.tertiary)
                }
                Spacer()
                trailing()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
