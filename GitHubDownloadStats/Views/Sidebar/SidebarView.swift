import SwiftData
import SwiftUI

/// How repositories are ordered in the sidebar, within each section.
nonisolated enum SidebarSort: String, CaseIterable, Identifiable, Sendable {
    case downloads, stars, released, name, added
    var id: String { rawValue }

    var title: String {
        switch self {
        case .downloads: "Most Downloaded"
        case .stars: "Most Stars"
        case .released: "Newest Release"
        case .name: "Name"
        case .added: "Recently Added"
        }
    }

    /// What ordering needs to know about a repository.
    struct Key: Equatable, Sendable {
        let name: String
        let downloads: Int
        let stars: Int
        let released: Date?
        let added: Date
    }

    /// Whether `a` goes before `b`. Ties go by name, so the order never jumps about.
    func isBefore(_ a: Key, _ b: Key) -> Bool {
        func byName() -> Bool { a.name.localizedStandardCompare(b.name) == .orderedAscending }
        switch self {
        case .downloads: return a.downloads != b.downloads ? a.downloads > b.downloads : byName()
        case .stars: return a.stars != b.stars ? a.stars > b.stars : byName()
        case .released:
            let (x, y) = (a.released ?? .distantPast, b.released ?? .distantPast)
            return x != y ? x > y : byName()
        case .name: return byName()
        case .added: return a.added != b.added ? a.added > b.added : byName()
        }
    }

    /// Whether a repository matches what was typed: every word somewhere in its name, owner or description.
    static func matches(_ filter: String, fullName: String, description: String?) -> Bool {
        let text = "\(fullName) \(description ?? "")"
        return filter.split(separator: " ").allSatisfy { text.localizedStandardContains($0) }
    }
}

struct SidebarView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @Environment(\.undoManager) private var undoManager
    let repositories: [TrackedRepository]
    @Query(sort: \TrackedAccount.addedAt) private var accounts: [TrackedAccount]
    @AppStorage(SettingsKeys.sidebarSort) private var sort = SidebarSort.downloads
    @State private var filter = ""
    @FocusState private var isFilterFocused: Bool
    @State private var pendingRemoval: TrackedRepository?
    @State private var pendingAccountRemoval: TrackedAccount?

    private var isFiltering: Bool { !filter.trimmingCharacters(in: .whitespaces).isEmpty }

    /// `repositories` that match the filter, in the chosen order.
    private func arranged(_ repositories: [TrackedRepository]) -> [TrackedRepository] {
        repositories
            .filter { !isFiltering || SidebarSort.matches(filter, fullName: $0.fullName, description: $0.repoDescription) }
            .map { repo in (repo, SidebarSort.Key(name: repo.name, downloads: repo.totalDownloads, stars: repo.stargazersCount,
                                                  released: sort == .released ? repo.releases.filter { !$0.draft }.map(\.sortDate).max() : nil,
                                                  added: repo.addedAt)) }
            .sorted { sort.isBefore($0.1, $1.1) }
            .map(\.0)
    }

    var body: some View {
        @Bindable var model = model
        let standalone = arranged(repositories.filter { $0.account == nil })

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
                    Label("Nothing Here Yet", systemImage: "tray")
                } description: {
                    Text("Repositories you add appear here.")
                }
            } else if isFiltering && !repositories.contains(where: { SidebarSort.matches(filter, fullName: $0.fullName, description: $0.repoDescription) }) {
                ContentUnavailableView.search(text: filter)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if !repositories.isEmpty { filterBar }
        }
        .safeAreaInset(edge: .bottom) {
            if let until = model.quotaPausedUntil, until > .now {
                Label("Paused, because GitHub’s hourly limit is nearly used up. Carries on \(until.formatted(.relative(presentation: .named))).",
                      systemImage: "hourglass")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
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
                .help("Add a repository, or follow a person or organisation (⌘N)")
            }
        }
        .onChange(of: model.isFilteringSidebar) { _, wanted in
            guard wanted else { return }
            isFilterFocused = true
            model.isFilteringSidebar = false
        }
        .confirmationDialog("Remove \(pendingRemoval?.fullName ?? "repository")?",
                            isPresented: Binding(get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } }),
                            titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                if let repo = pendingRemoval { model.remove(repo, undoManager: undoManager) }
                pendingRemoval = nil
            }
        } message: {
            if let login = pendingRemoval?.account?.login {
                Text("Its saved history goes too. You can undo this until you quit ElBee Stats. It won’t come back by itself when @\(login) is checked for new repositories.")
            } else {
                Text("Its saved history goes too. You can undo this until you quit ElBee Stats.")
            }
        }
        .confirmationDialog("Stop following @\(pendingAccountRemoval?.login ?? "")?",
                            isPresented: Binding(get: { pendingAccountRemoval != nil }, set: { if !$0 { pendingAccountRemoval = nil } }),
                            titleVisibility: .visible) {
            Button("Keep Its Repositories") {
                if let account = pendingAccountRemoval { model.removeAccount(account, keepRepositories: true, undoManager: undoManager) }
                pendingAccountRemoval = nil
            }
            Button("Remove Its Repositories Too", role: .destructive) {
                if let account = pendingAccountRemoval { model.removeAccount(account, keepRepositories: false, undoManager: undoManager) }
                pendingAccountRemoval = nil
            }
        } message: {
            Text("New repositories will no longer be added. Removing its repositories removes their saved history as well. You can undo either until you quit ElBee Stats.")
        }
    }

    // MARK: Filter and order

    private var filterBar: some View {
        HStack(spacing: Space.xs) {
            HStack(spacing: Space.xs) {
                Image(systemName: "line.3.horizontal.decrease").foregroundStyle(.secondary)
                TextField("Filter", text: $filter)
                    .textFieldStyle(.plain)
                    .focused($isFilterFocused)
                    .onExitCommand { filter = ""; isFilterFocused = false }
                    .accessibilityLabel("Filter repositories")
                if !filter.isEmpty {
                    Button { filter = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear the filter")
                }
            }
            .padding(.horizontal, 7).padding(.vertical, 5)
            .background(.quinary, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            Menu {
                Picker("Order", selection: $sort) { ForEach(SidebarSort.allCases) { Text($0.title).tag($0) } }
                    .pickerStyle(.inline)
            } label: {
                Image(systemName: "arrow.up.arrow.down")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Order: \(sort.title)")
            .accessibilityLabel("Order, \(sort.title)")
        }
        .padding(.horizontal, 10).padding(.bottom, 6)
    }

    // MARK: Account section

    @ViewBuilder
    private func accountSection(_ account: TrackedAccount) -> some View {
        let all = arranged(account.repositories)
        let visible = all.filter(account.isVisible)
        let hiddenCount = all.count - visible.count

        if !isFiltering || !all.isEmpty {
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
                        .font(.callout).foregroundStyle(.secondary)
                }
                if hiddenCount > 0 {
                    Button { show(all.filter { !account.isVisible($0) }, in: account) } label: {
                        Text("Show \(hiddenCount.formatted()) Hidden").font(.callout).foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Hidden: \(account.hiddenKinds). Choose what to show in this account’s … menu.")
                }
            } header: {
                AccountHeader(account: account, repoCount: all.count, isSyncing: model.isSyncing(account)) { accountMenu(account) }
                    .contextMenu { accountMenu(account) }
            }
        }
    }

    /// Turns on only what's hiding `repos`: showing forks or archived repositories also adds new ones later.
    private func show(_ repos: [TrackedRepository], in account: TrackedAccount) {
        if repos.contains(where: \.isFork) { account.includeForks = true }
        if repos.contains(where: \.isArchived) { account.includeArchived = true }
        if !repos.allSatisfy(account.isVisible) { account.showReposWithoutReleases = true }
    }

    @ViewBuilder
    private func accountMenu(_ account: TrackedAccount) -> some View {
        Button { Task { await model.syncAccount(account, markNew: true) } } label: {
            Label("Check for New Repositories", systemImage: "arrow.triangle.2.circlepath")
        }
        .disabled(model.isSyncing(account))
        Divider()
        Section("Show") {
            Toggle("Repositories Without Releases", isOn: Binding(get: { account.showReposWithoutReleases },
                                                                  set: { account.showReposWithoutReleases = $0 }))
            Toggle("Forks", isOn: Binding(get: { account.includeForks }, set: { value in
                account.includeForks = value
                if value { Task { await model.syncAccount(account, markNew: false) } }
            }))
            Toggle("Archived Repositories", isOn: Binding(get: { account.includeArchived }, set: { value in
                account.includeArchived = value
                if value { Task { await model.syncAccount(account, markNew: false) } }
            }))
        }
        if !account.excludedRepoNames.isEmpty {
            Button(account.excludedRepoNames.count == 1 ? "Add Back 1 Removed Repository" : "Add Back \(account.excludedRepoNames.count.formatted()) Removed Repositories") {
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
        Button { model.showLinkSourceSheet(for: repo) } label: { Label("Add Homebrew Installs…", systemImage: "link") }
        Divider()
        Button(role: .destructive) { pendingRemoval = repo } label: { Label("Remove…", systemImage: "trash") }
    }
}

struct AccountHeader<Actions: View>: View {
    let account: TrackedAccount
    let repoCount: Int
    let isSyncing: Bool
    @ViewBuilder let actions: Actions

    var body: some View {
        HStack(spacing: 6) {
            AvatarView(urlString: account.avatarURL, size: 16)
            Text("@\(account.login)")
            if account.lastSyncError != nil {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.statusWarning)
                    .accessibilityLabel("The last check failed")
            }
            Spacer()
            if isSyncing {
                ProgressView().controlSize(.mini)
            } else {
                Text(repoCount.formatted()).monospacedDigit()
            }
            Menu { actions } label: { Image(systemName: "ellipsis.circle") }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Options for @\(account.login)")
                .accessibilityLabel("Options for \(account.login)")
        }
        .help(helpText)
    }

    private var helpText: String {
        var lines = [account.displayName ?? account.login,
                     account.isOrganization ? "Organisation" : "Person"]
        if let error = account.lastSyncError {
            lines.append("Last check failed: \(error)")
        } else if let synced = account.lastSyncedAt {
            lines.append("Checked for new repositories \(synced.formatted(.relative(presentation: .named)))")
        }
        return lines.joined(separator: "\n")
    }
}

private extension TrackedAccount {
    /// What this account's filters leave out, in words.
    var hiddenKinds: String {
        [showReposWithoutReleases ? nil : "no releases", includeForks ? nil : "forks", includeArchived ? nil : "archived"]
            .compactMap { $0 }.formatted(.list(type: .and))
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
                            .foregroundStyle(isOnAccent ? AnyShapeStyle(Color.brandOnAccent) : AnyShapeStyle(Color.statusWarning))
                    } else if repository.lastRefreshedAt == nil {
                        Text("Waiting to refresh")
                    } else if let date = repository.lastRefreshedAt {
                        // Under an account, its name is just above.
                        if repository.account == nil {
                            Text("\(repository.owner) · \(date, format: .relative(presentation: .named))")
                        } else {
                            Text("Updated \(date, format: .relative(presentation: .named))")
                        }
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
        var lines = ["\(repository.totalDownloads.formatted()) downloads in all"]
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
