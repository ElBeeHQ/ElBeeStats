import SwiftUI

struct RepositoryDetailView: View {
    @Environment(AppModel.self) private var model
    let repository: TrackedRepository

    var body: some View {
        @Bindable var model = model
        let metrics = RepositoryMetrics(repository: repository)
        let refreshing = model.isRefreshing(repository)

        Group {
            if repository.lastRefreshedAt == nil && repository.releases.isEmpty {
                if refreshing {
                    ProgressView("Fetching releases for \(repository.fullName)…")
                } else {
                    ContentUnavailableView {
                        Label("Not Yet Refreshed", systemImage: "arrow.clockwise.circle")
                    } description: {
                        Text(repository.lastError ?? "Refresh to download release statistics.")
                    } actions: {
                        Button("Refresh") { Task { await model.userRefresh(repository) } }
                    }
                }
            } else {
                switch model.detailTab {
                case .overview: OverviewView(repository: repository, metrics: metrics)
                case .assets: AssetsExplorerView(repository: repository, metrics: metrics)
                }
            }
        }
        .navigationTitle(repository.name)
        .navigationSubtitle(repository.owner)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("View", selection: $model.detailTab) {
                    ForEach(DetailTab.allCases) { tab in
                        Label(tab.rawValue, systemImage: tab.systemImage).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .labelStyle(.titleOnly)
                .help("Switch between Overview (⌘1) and Assets (⌘2)")
            }
            ToolbarItemGroup(placement: .primaryAction) {
                RateLimitIndicator()

                Button {
                    Task { await model.userRefresh(repository) }
                } label: {
                    if refreshing {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                }
                .disabled(refreshing)
                .help("Refresh from GitHub and record a snapshot (⌘R)")

                Menu {
                    ForEach(ExportFormat.allCases) { format in
                        Button("Export as \(format.rawValue)…") { export(format) }
                    }
                } label: {
                    Label("Export", systemImage: "square.and.arrow.up")
                }
                .help("Export the full dataset as CSV or JSON")
                .disabled(repository.releases.isEmpty)

                Menu {
                    Button("Share Summary Image…") { run { try ShareService.share(for: repository) } }
                    Button("Copy Summary Image") { run { try ShareService.copyImage(for: repository) } }
                    Button("Save Summary Image…") { run { try ShareService.saveImage(for: repository) } }
                    Divider()
                    Section("README Badge (Markdown)") {
                        ForEach(ReadmeBadge.allCases) { badge in
                            Button("Copy \(badge.title) Badge") {
                                ShareService.copyText(badge.markdown(owner: repository.owner, repo: repository.name))
                            }
                        }
                    }
                    Section("README Badge (HTML)") {
                        ForEach(ReadmeBadge.allCases) { badge in
                            Button("Copy \(badge.title) Badge") {
                                ShareService.copyText(badge.html(owner: repository.owner, repo: repository.name))
                            }
                        }
                    }
                } label: {
                    Label("Share", systemImage: "photo.on.rectangle.angled")
                }
                .help("Share a summary image, or copy a download-count badge for your README (badges come from shields.io and count every file)")
                .disabled(repository.releases.isEmpty)
            }
        }
    }

    private func run(_ action: () throws -> Void) {
        do { try action() } catch { model.alertMessage = error.localizedDescription }
    }

    private func export(_ format: ExportFormat) {
        do { try ExportService.export(repository, as: format) } catch { model.alertMessage = error.localizedDescription }
    }
}

struct RateLimitIndicator: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let rl = model.rateLimit
        HStack(spacing: 5) {
            Image(systemName: symbol(rl.fraction))
                .foregroundStyle(color(rl.fraction))
            if let remaining = rl.remaining, let limit = rl.limit {
                Text("\(remaining.formatted()) / \(limit.formatted())")
                    .monospacedDigit()
            } else {
                Text("API —")
            }
        }
        .font(.callout)
        .padding(.horizontal, 6)
        .help(tooltip(rl))
    }

    private func symbol(_ f: Double) -> String {
        f > 0.66 ? "gauge.with.dots.needle.67percent" : f > 0.33 ? "gauge.with.dots.needle.33percent" : "gauge.with.dots.needle.0percent"
    }

    private func color(_ f: Double) -> Color { f > 0.33 ? .green : f > 0.1 ? .orange : .red }

    private func tooltip(_ rl: RateLimitStatus) -> String {
        var parts = [rl.isAuthenticated ? "GitHub API quota (authenticated)" : "GitHub API quota (unauthenticated — add a token in Settings for 5,000 req/hr)"]
        if let used = rl.used { parts.append("Used: \(used.formatted())") }
        if let reset = rl.reset { parts.append("Resets \(reset.formatted(date: .omitted, time: .shortened)) (\(reset.formatted(.relative(presentation: .named))))") }
        return parts.joined(separator: "\n")
    }
}
