import SwiftData
import SwiftUI

struct SidebarView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    let repositories: [TrackedRepository]
    @Query(sort: \TrackedAccount.addedAt) private var accounts: [TrackedAccount]
    @State private var pendingRemoval: TrackedRepository?
    @State private var pendingAccountRemoval: TrackedAccount?

    var body: some View {
        @Bindable var model = model
        let standalone = repositories.filter { $0.account == nil }

        List(selection: $model.selectedRepositoryID) {
            if !standalone.isEmpty {
                Section("Repositories") {
                    ForEach(standalone) { repoRow($0) }
                }
            }
            ForEach(accounts) { account in
                accountSection(account)
            }
        }
        .listStyle(.sidebar)
        .overlay {
            if repositories.isEmpty && accounts.isEmpty {
                ContentUnavailableView {
                    Label("Nothing Tracked Yet", systemImage: "tray")
                } description: {
                    Text("Press ⌘N and enter a repository or a GitHub username.")
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let until = model.quotaPausedUntil, until > .now {
                Label("Paused to save API quota. Resumes \(until.formatted(.relative(presentation: .named))).",
                      systemImage: "hourglass")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.bar)
            }
        }
        .toolbar {
            ToolbarItem {
                Button { model.isShowingAddSheet = true } label: {
                    Label("Add", systemImage: "plus")
                }
                .help("Track a repository or follow a GitHub account (⌘N)")
            }
        }
        .confirmationDialog("Remove \(pendingRemoval?.fullName ?? "repository")?",
                            isPresented: Binding(get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } }),
                            titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                if let repo = pendingRemoval { model.remove(repo) }
                pendingRemoval = nil
            }
        } message: {
            if let login = pendingRemoval?.account?.login {
                Text("All locally recorded download history for this repository will be deleted. It won’t be re-added when @\(login) is checked for new repositories.")
            } else {
                Text("All locally recorded download history for this repository will be deleted.")
            }
        }
        .confirmationDialog("Stop following @\(pendingAccountRemoval?.login ?? "")?",
                            isPresented: Binding(get: { pendingAccountRemoval != nil }, set: { if !$0 { pendingAccountRemoval = nil } }),
                            titleVisibility: .visible) {
            Button("Stop Following, Keep Repositories") {
                if let account = pendingAccountRemoval { model.removeAccount(account, keepRepositories: true) }
                pendingAccountRemoval = nil
            }
            Button("Remove Account and Its Repositories", role: .destructive) {
                if let account = pendingAccountRemoval { model.removeAccount(account, keepRepositories: false) }
                pendingAccountRemoval = nil
            }
        } message: {
            Text("New repositories will no longer be added automatically. Removing its repositories also deletes their recorded download history.")
        }
    }

    // MARK: Account section

    @ViewBuilder
    private func accountSection(_ account: TrackedAccount) -> some View {
        let all = account.repositories.sorted {
            $0.totalDownloads != $1.totalDownloads ? $0.totalDownloads > $1.totalDownloads
                : $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
        let visible = all.filter(account.isVisible)
        let hiddenCount = all.count - visible.count

        Section {
            let accountNew = model.lastRefreshChange?.newDownloads(in: account.repositories)
            HStack {
                Label("All Repositories", systemImage: "square.grid.2x2")
                Spacer(minLength: 4)
                if let accountNew {
                    RefreshDeltaLabel(downloads: accountNew)
                        .accessibilityLabel("\(accountNew.formatted()) new downloads since the last refresh")
                }
            }
            .onAccentWhenSelected()
            .animation(.easeOut(duration: 0.6), value: accountNew)
                .tag(account.persistentModelID as PersistentIdentifier?)
                .help("Combined statistics for @\(account.login)" + (accountNew.map { "\n\($0.signedFormatted) downloads since the last refresh" } ?? ""))
                .contextMenu { accountMenu(account) }
            ForEach(visible) { repoRow($0) }
            if visible.isEmpty && model.isSyncing(account) {
                Label("Finding repositories…", systemImage: "magnifyingglass")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if hiddenCount > 0 {
                Button {
                    account.showReposWithoutReleases = true
                } label: {
                    Text("\(hiddenCount) hidden (no releases, forks, or archived)")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Click to show repositories without releases. Fork and archived filters are in this account’s context menu.")
            }
        } header: {
            AccountHeader(account: account, repoCount: all.count, isSyncing: model.isSyncing(account))
                .contextMenu { accountMenu(account) }
        }
    }

    @ViewBuilder
    private func accountMenu(_ account: TrackedAccount) -> some View {
        Button { Task { await model.syncAccount(account, markNew: true) } } label: {
            Label("Check for New Repositories", systemImage: "arrow.triangle.2.circlepath")
        }
        .disabled(model.isSyncing(account))
        Divider()
        Toggle("Include Forks", isOn: Binding(get: { account.includeForks }, set: { value in
            account.includeForks = value
            if value { Task { await model.syncAccount(account, markNew: false) } }
        }))
        Toggle("Include Archived Repositories", isOn: Binding(get: { account.includeArchived }, set: { value in
            account.includeArchived = value
            if value { Task { await model.syncAccount(account, markNew: false) } }
        }))
        Toggle("Show Repositories Without Releases", isOn: Binding(get: { account.showReposWithoutReleases },
                                                                   set: { account.showReposWithoutReleases = $0 }))
        if !account.excludedRepoNames.isEmpty {
            Button("Restore \(account.excludedRepoNames.count) Removed Repositories") {
                account.excludedRepoNames = []
                Task { await model.syncAccount(account, markNew: false) }
            }
        }
        Divider()
        if let url = (account.htmlURL ?? "https://github.com/\(account.login)").asURL {
            Button { openURL(url) } label: { Label("Open on GitHub", systemImage: "safari") }
        }
        Button(role: .destructive) { pendingAccountRemoval = account } label: {
            Label("Stop Following…", systemImage: "person.crop.circle.badge.minus")
        }
    }

    // MARK: Repository rows

    private func repoRow(_ repo: TrackedRepository) -> some View {
        RepositoryRow(repository: repo, isRefreshing: model.isRefreshing(repo), refreshChange: model.lastRefreshChange)
            .tag(repo.persistentModelID as PersistentIdentifier?)
            .contextMenu { contextMenu(for: repo) }
    }

    @ViewBuilder
    private func contextMenu(for repo: TrackedRepository) -> some View {
        Button { Task { await model.userRefresh(repo) } } label: { Label("Refresh", systemImage: "arrow.clockwise") }
            .disabled(model.isRefreshing(repo))
        if let url = repo.htmlURL.flatMap(URL.init(string:)) {
            Button { openURL(url) } label: { Label("Open on GitHub", systemImage: "safari") }
        }
        Button {
            Clipboard.copy(repo.fullName)
        } label: { Label("Copy Name", systemImage: "doc.on.doc") }
        Button { model.showLinkSourceSheet(for: repo) } label: { Label("Link Homebrew…", systemImage: "link") }
        Divider()
        Button(role: .destructive) { pendingRemoval = repo } label: { Label("Remove…", systemImage: "trash") }
    }
}

struct AccountHeader: View {
    let account: TrackedAccount
    let repoCount: Int
    let isSyncing: Bool

    var body: some View {
        HStack(spacing: 6) {
            AvatarView(urlString: account.avatarURL, size: 16)
            Text("@\(account.login)")
            if account.lastSyncError != nil {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
            Spacer()
            if isSyncing {
                ProgressView().controlSize(.mini)
            } else {
                Text(repoCount.formatted()).monospacedDigit()
            }
        }
        .help(helpText)
    }

    private var helpText: String {
        var lines = [account.displayName ?? account.login,
                     account.isOrganization ? "Organization" : "User"]
        if let error = account.lastSyncError {
            lines.append("Last check failed: \(error)")
        } else if let synced = account.lastSyncedAt {
            lines.append("Checked for new repositories \(synced.formatted(.relative(presentation: .named)))")
        }
        lines.append("Right-click for options.")
        return lines.joined(separator: "\n")
    }
}

struct RepositoryRow: View {
    let repository: TrackedRepository
    let isRefreshing: Bool
    /// The last refresh the person started; the row shows its own "+N" from it.
    var refreshChange: RefreshChange? = nil

    private var change: RefreshChange.RepoChange? { refreshChange?.change(for: repository) }
    private var newDownloads: Int? { change.flatMap { $0.downloads > 0 ? $0.downloads : nil } }
    @Environment(\.backgroundProminence) private var prominence
    /// Selected, on a light accent: everything in the row is dark ink (see `OnAccentWhenSelected`).
    private var isOnAccent: Bool { prominence == .increased && Color.accentWantsDarkText }

    var body: some View {
        HStack(spacing: 10) {
            AvatarView(urlString: repository.ownerAvatarURL, size: 28)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(repository.name)
                        .font(.headline)
                        .lineLimit(1)
                    if repository.isNewlyDiscovered { Badge(text: "New", color: isOnAccent ? .brandOnAccent : .brandAccentText) }
                    if repository.isFork { Image(systemName: "tuningfork").font(.caption2).foregroundStyle(.secondary).help("Fork") }
                    if repository.isArchived { Image(systemName: "archivebox").font(.caption2).foregroundStyle(.secondary).help("Archived") }
                }
                Group {
                    if isRefreshing {
                        Text("Refreshing…")
                    } else if repository.lastError != nil {
                        Label("Refresh failed", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(isOnAccent ? AnyShapeStyle(Color.brandOnAccent) : AnyShapeStyle(.orange))
                    } else if repository.lastRefreshedAt == nil {
                        Text("Waiting to refresh")
                    } else if let date = repository.lastRefreshedAt {
                        Text("\(repository.owner) · \(date, format: .relative(presentation: .named))")
                    }
                }
                .font(.caption)
                // Secondary ink on amber is about 3:1; 80% ink is about 6:1.
                .foregroundStyle(isOnAccent ? AnyShapeStyle(Color.brandOnAccent.opacity(0.8)) : AnyShapeStyle(.secondary))
                .lineLimit(1)
            }

            Spacer(minLength: 4)

            if isRefreshing {
                ProgressView().controlSize(.small)
            } else {
                VStack(alignment: .trailing, spacing: 1) {
                    Text(repository.totalDownloads.compactFormatted)
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(.quaternary, in: Capsule())
                    if let newDownloads { RefreshDeltaLabel(downloads: newDownloads) }
                }
                .help(countHelp)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(countAccessibilityLabel)
            }
        }
        .padding(.vertical, 3)
        .onAccentWhenSelected()
        .animation(.easeOut(duration: 0.6), value: newDownloads)
        .help(rowHelp)
    }

    private var countHelp: String {
        var lines = ["\(repository.totalDownloads.formatted()) total asset downloads"]
        if let change, let refreshChange { lines.append(change.helpText(finishedAt: refreshChange.finishedAt)) }
        return lines.joined(separator: "\n")
    }

    private var countAccessibilityLabel: String {
        let total = "\(repository.totalDownloads.formatted()) downloads"
        guard let newDownloads else { return total }
        return "\(total), \(newDownloads.formatted()) new since the last refresh"
    }

    private var rowHelp: String {
        var lines = [repository.lastError ?? repository.repoDescription ?? repository.fullName]
        if let change, let refreshChange { lines.append(change.helpText(finishedAt: refreshChange.finishedAt)) }
        return lines.joined(separator: "\n")
    }
}

struct AvatarView: View {
    let urlString: String?
    var size: CGFloat = 24

    var body: some View {
        AsyncImage(url: urlString.flatMap(URL.init(string:))) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
            } else {
                Image(systemName: "person.crop.circle.fill")
                    .resizable()
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
    }
}
