import SwiftUI

struct OverviewView: View {
    let repository: TrackedRepository
    let metrics: RepositoryMetrics
    @AppStorage(SettingsKeys.estimateAutomatedDownloads) private var estimateAutomatedDownloads = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                RepositoryHeaderView(repository: repository)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 14)], spacing: 14) {
                    KPICard(title: "Total Asset Downloads",
                            value: metrics.totalDownloads.formatted(),
                            systemImage: "arrow.down.circle.fill", tint: .brandAccentText,
                            footnote: totalFootnote)
                    if estimateAutomatedDownloads {
                        EstimatedPeopleCard(estimate: repository.automatedDownloadsEstimate())
                    }
                    KPICard(title: "Latest Release Downloads",
                            value: metrics.latestReleaseDownloads.formatted(),
                            systemImage: "tag.fill", tint: .brandAccentText,
                            footnote: metrics.latestRelease.map { "\($0.tagName) · \($0.sortDate.formatted(date: .abbreviated, time: .omitted))" } ?? "No published releases")
                    KPICard(title: "Average Downloads / Day",
                            value: metrics.averagePerDay.perDayFormatted,
                            systemImage: "speedometer", tint: .brandAccentText,
                            footnote: metrics.firstAssetDate.map { "Since \($0.formatted(date: .abbreviated, time: .omitted))" } ?? "—")
                    KPICard(title: "Total Bandwidth Served",
                            value: metrics.totalBandwidth.byteFormatted,
                            systemImage: "externaldrive.fill.badge.icloud", tint: .brandAccentText,
                            footnote: "Estimated as downloads × file size, all files")
                    if metrics.updateCheckTotal > 0 && !metrics.includeAuxiliary {
                        KPICard(title: "Update Checks",
                                value: metrics.updateCheckTotal.formatted(),
                                systemImage: "arrow.triangle.2.circlepath.circle.fill", tint: .brandAccentText,
                                footnote: metrics.updateCheckDelta7d.map { "\($0.value.signedFormatted) \($0.isPartial ? "since tracking began" : "in 7 days") · feed & metadata files" }
                                    ?? "Downloads of feed & metadata files")
                            .help("Downloads of update feeds and metadata files (.json, .yml, .xml…). These are usually fetched by installed copies checking for updates, so they hint at active installs. They aren’t counted in download totals.")
                    }
                }

                DeltaStrip(metrics: metrics, snapshotCount: repository.snapshots.count)

                SourcesSection(repository: repository)

                ChartCard(title: "Downloads per Release", subtitle: "Chronological, stacked by asset type", systemImage: "chart.bar.fill") {
                    ReleaseDownloadsChart(repository: repository)
                }

                let split = InstallSplit(repository: repository)
                if split.isAvailable {
                    InstallSplitCard(split: split)
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 420), spacing: 14, alignment: .top)], spacing: 14) {
                    PlatformBreakdownCard(repository: repository, metrics: metrics)
                    AdoptionCard(metrics: metrics)
                }

                TrendCard(repository: repository, metrics: metrics)

                ChartCard(title: "Download History", subtitle: "Built from local snapshots taken at every refresh", systemImage: "chart.xyaxis.line") {
                    HistoryChart(repository: repository)
                }

                LaunchComparisonCard(repository: repository)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 420), spacing: 14, alignment: .top)], spacing: 14) {
                    ReleaseRhythmCard(repository: repository)
                    WeekdayCard(repository: repository)
                }

                CommunityCard(repository: repository)

                StarHistoryCard(repository: repository)

                TrafficSection(repository: repository)
            }
            .padding(20)
            .frame(maxWidth: 1400, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }

    private var totalFootnote: String {
        let excluded = metrics.updateCheckTotal + metrics.checksumTotal
        if !metrics.includeAuxiliary && excluded > 0 {
            return "Excludes \(excluded.formatted()) update & checksum file downloads"
        }
        return "\(metrics.assetCount.formatted()) assets · \(repository.releases.count.formatted()) releases"
    }
}

// MARK: - Header

struct RepositoryHeaderView: View {
    let repository: TrackedRepository
    @Environment(\.openURL) private var openURL

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            AvatarView(urlString: repository.ownerAvatarURL, size: 52)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(repository.fullName).font(.title2.bold()).textSelection(.enabled)
                    if let visibility = repository.visibility {
                        Text(visibility.capitalized)
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .overlay(Capsule().strokeBorder(.secondary.opacity(0.5)))
                            .foregroundStyle(.secondary)
                    }
                }
                if let description = repository.repoDescription, !description.isEmpty {
                    Text(description).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) { stats }
                    VStack(alignment: .leading, spacing: 4) { stats }
                }
                .font(.callout)
                .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 6) {
                if let url = repository.htmlURL.flatMap(URL.init(string:)) {
                    Button { openURL(url) } label: { Label("Open on GitHub", systemImage: "safari") }
                }
                if let refreshed = repository.lastRefreshedAt {
                    Text("Refreshed \(refreshed, format: .relative(presentation: .named))")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let error = repository.lastError {
                    Label("Last refresh failed", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption).foregroundStyle(.orange).help(error)
                }
            }
        }
    }

    @ViewBuilder private var stats: some View {
        Label(repository.stargazersCount.formatted(), systemImage: "star").help("Stars")
        Label(repository.forksCount.formatted(), systemImage: "tuningfork").help("Forks")
        Label((repository.subscribersCount ?? repository.watchersCount).formatted(), systemImage: "eye")
            .help("Watchers (watchers_count: \(repository.watchersCount.formatted()))")
        Label(repository.openIssuesCount.formatted(), systemImage: "smallcircle.filled.circle").help("Open issues & PRs")
        if let branch = repository.defaultBranch {
            Label(branch, systemImage: "arrow.triangle.branch").help("Default branch")
        }
        if let license = repository.licenseSPDX ?? repository.licenseName {
            Label(license, systemImage: "checkmark.seal").help(repository.licenseName ?? license)
        }
        if let pushed = repository.pushedAt {
            Label("Pushed \(pushed.formatted(.relative(presentation: .named)))", systemImage: "clock.arrow.circlepath")
                .help(pushed.formatted(date: .complete, time: .shortened))
        }
    }
}

// MARK: - KPI cards

struct KPICard: View {
    let title: String
    let value: String
    let systemImage: String
    let tint: Color
    let footnote: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: systemImage).foregroundStyle(tint).font(.title3)
                Text(title).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                Spacer()
            }
            Text(value)
                .font(.system(size: 28, weight: .semibold, design: .rounded).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .contentTransition(.numericText())
            Text(footnote).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground()
        .accessibilityElement(children: .combine)
    }
}

struct DeltaStrip: View {
    let metrics: RepositoryMetrics
    let snapshotCount: Int

    var body: some View {
        HStack(spacing: 0) {
            item(title: "Since last refresh", value: metrics.deltaSincePrevious, partial: false,
                 help: metrics.previousRefresh.map { "Compared with \($0.formatted(date: .abbreviated, time: .shortened))" })
            Divider().frame(height: 34)
            item(title: "Last 24 hours", value: metrics.delta24h?.value, partial: metrics.delta24h?.isPartial ?? false,
                 help: metrics.delta24h.map { "Since \($0.since.formatted(date: .abbreviated, time: .shortened))" })
            Divider().frame(height: 34)
            item(title: "Last 7 days", value: metrics.delta7d?.value, partial: metrics.delta7d?.isPartial ?? false,
                 help: metrics.delta7d.map { "Since \($0.since.formatted(date: .abbreviated, time: .shortened))" })
            Divider().frame(height: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text("Snapshots").font(.caption).foregroundStyle(.secondary)
                Text(snapshotCount.formatted()).font(.title3.weight(.semibold).monospacedDigit())
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 10)
        .cardBackground()
    }

    private func item(title: String, value: Int?, partial: Bool, help: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                if partial {
                    Image(systemName: "clock.badge.questionmark").font(.caption2).foregroundStyle(.secondary)
                }
            }
            if let value {
                Text(value.signedFormatted)
                    .font(.title3.weight(.semibold).monospacedDigit())
                    .foregroundStyle(value > 0 ? Color.green : Color.primary)
            } else {
                Text("—").font(.title3.weight(.semibold)).foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .help(value == nil ? "Refresh at least twice to compute deltas."
                           : (help ?? "") + (partial ? "\nHistory doesn’t cover the full window yet." : ""))
    }
}

struct ChartCard<Content: View>: View {
    let title: String
    let subtitle: String
    let systemImage: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Label(title, systemImage: systemImage).font(.headline)
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground()
    }
}

extension View {
    func cardBackground() -> some View {
        background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
                .shadow(color: .black.opacity(0.06), radius: 2, y: 1)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 0.5)
        )
    }
}

/// Beside Total Asset Downloads when Settings › General › Estimate downloads by people is on: the counted total
/// less the downloads that look automated (`AutomatedDownloads`). Always labelled as an estimate.
struct EstimatedPeopleCard: View {
    let estimate: AutomatedDownloads.Estimate

    var body: some View {
        KPICard(title: "Estimated People",
                value: "≈ \(estimate.people.formatted())",
                systemImage: "person.2.fill", tint: .brandAccentText,
                footnote: footnote)
            .help(help)
    }

    private var footnote: String {
        guard let since = estimate.coveredSince else { return "Estimate · needs more snapshots" }
        let date = since.formatted(date: .abbreviated, time: .omitted)
        guard estimate.automated > 0 else { return "Estimate · nothing looked automated since \(date)" }
        return "Estimate · \(estimate.automated.formatted()) looked automated since \(date)"
    }

    private var help: String {
        var lines = ["An estimate, not a count: the total less downloads that look automated (bots, CI jobs or mirrors). Only the time covered by snapshots is checked."]
        for burst in estimate.bursts.sorted(by: { $0.automated > $1.automated }).prefix(5) {
            lines.append("\(burst.end.formatted(date: .abbreviated, time: .shortened)): \(burst.automated.formatted()) of \(burst.downloads.formatted()) · \(burst.reason.title)")
        }
        if estimate.bursts.count > 5 { lines.append("and \(estimate.bursts.count - 5) more") }
        return lines.joined(separator: "\n")
    }
}
