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
                    ProgressView("Getting \(repository.name) from GitHub…")
                } else {
                    ContentUnavailableView {
                        Label(repository.lastError == nil ? "Waiting for Its First Refresh" : "Couldn’t Get This Repository",
                              systemImage: repository.lastError == nil ? "clock" : "exclamationmark.triangle")
                    } description: {
                        Text(repository.lastError ?? "Refresh now to see its downloads, releases and stars.")
                    } actions: {
                        Button(repository.lastError == nil ? "Refresh Now" : "Try Again") { Task { await model.userRefresh(repository) } }
                    }
                }
            } else {
                switch model.detailTab {
                case .overview: OverviewView(repository: repository, metrics: metrics)
                case .downloads: DownloadsView(repository: repository, metrics: metrics)
                case .releases: ReleasesView(repository: repository, metrics: metrics)
                case .audience: AudienceView(repository: repository)
                }
            }
        }
        .navigationTitle(repository.name)
        .navigationSubtitle(repository.owner)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("View", selection: $model.detailTab) {
                    ForEach(DetailTab.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .help("Overview, Downloads, Releases or Audience (⌘1 to ⌘4)")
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
                .help("Get the latest figures from GitHub (⌘R)")

                shareMenu
            }
        }
    }

    /// Everything that takes figures out of the app: a picture, the data, or a badge for a README.
    private var shareMenu: some View {
        Menu {
            Section("Picture") {
                Button("Share Picture…") { run("share the picture") { try ShareService.share(for: repository) } }
                Button("Copy Picture") { run("copy the picture") { try ShareService.copyImage(for: repository) } }
                Button("Save Picture…") { run("save the picture") { try ShareService.saveImage(for: repository) } }
            }
            Section("Data") {
                Button("Export for a Spreadsheet (CSV)…") { run("export \(repository.name)") { try ExportService.export(repository, as: .csv) } }
                Button("Export for Developers (JSON)…") { run("export \(repository.name)") { try ExportService.export(repository, as: .json) } }
            }
            Section("Badge for a README") {
                ForEach(ReadmeBadge.allCases) { badge in
                    Menu("Copy \(badge.title) Badge") {
                        Button("As Markdown") { ShareService.copyText(badge.markdown(owner: repository.owner, repo: repository.name)) }
                        Button("As HTML") { ShareService.copyText(badge.html(owner: repository.owner, repo: repository.name)) }
                    }
                }
                Text("Badges come from shields.io and count every file")
            }
        } label: {
            Label("Share", systemImage: "square.and.arrow.up")
        }
        .help("Share a picture, export the data or copy a badge")
        .disabled(repository.releases.isEmpty)
    }

    private func run(_ what: String, _ action: () throws -> Void) {
        do { try action() } catch { model.alert = AppAlert(title: "Couldn’t \(what)", message: error.localizedDescription) }
    }
}

/// Appears only when GitHub's hourly limit is close to running out. The full figures are in Settings › GitHub.
struct RateLimitIndicator: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let limit = model.rateLimit
        if let text = limit.lowText() {
            Label(text, systemImage: "hourglass")
                .labelStyle(.titleAndIcon)
                .font(.callout)
                .foregroundStyle(Color.statusWarning)
                .padding(.horizontal, 6)
                .help(limit.isAuthenticated ? "GitHub allows a set number of requests an hour."
                      : "GitHub allows few requests an hour without a token. Add one in Settings › GitHub for many more.")
        }
    }
}
