import SwiftData
import SwiftUI

struct ContentView: View {
    @Environment(\.openSettings) private var openSettings
    @AppStorage(SettingsKeys.settingsPane) private var settingsPane = SettingsView.Pane.general
    @Environment(AppModel.self) private var model
    @Query(sort: \TrackedRepository.addedAt) private var repositories: [TrackedRepository]
    @Query(sort: \TrackedAccount.addedAt) private var accounts: [TrackedAccount]
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        @Bindable var model = model

        NavigationSplitView {
            SidebarView(repositories: repositories)
                .navigationSplitViewColumnWidth(min: 230, ideal: 270, max: 400)
        } detail: {
            if let repo = repositories.first(where: { $0.persistentModelID == model.selectedRepositoryID }) {
                RepositoryDetailView(repository: repo)
                    .id(repo.persistentModelID)
            } else if let account = accounts.first(where: { $0.persistentModelID == model.selectedRepositoryID }) {
                AccountDashboardView(account: account)
                    .id(account.persistentModelID)
            } else {
                nothingSelected
            }
        }
        .overlay(alignment: .bottom) {
            VStack(spacing: Space.s) {
                RemovalBanner()
                RefreshChangeBanner()
            }
        }
        .animation(.default, value: model.lastRefreshChange)
        .animation(.default, value: model.lastRemoval)
        .frame(minWidth: 960, minHeight: 600)
        .sheet(isPresented: $model.isShowingAddSheet) {
            AddRepositorySheet()
        }
        .sheet(isPresented: Binding(get: { model.linkSourceTargetID != nil }, set: { if !$0 { model.linkSourceTargetID = nil } })) {
            if let repo = model.linkSourceTarget { LinkSourceSheet(repository: repo) }
        }
        .alert(model.alert?.title ?? "",
               isPresented: Binding(get: { model.alert != nil }, set: { if !$0 { model.alert = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.alert?.message ?? "")
        }
        .task {
            model.mergeDuplicateAccounts()
            model.recomputeCountedTotals()
            if model.selectedRepositoryID == nil { model.selectedRepositoryID = repositories.first?.persistentModelID }
            await model.updateRateLimit()
        }
        .onAppear {
            model.openMainWindow = { openWindow(id: "main") }
        }
        .onChange(of: model.selectedRepositoryID) { _, _ in
            if let repo = model.selectedRepository, repo.isNewlyDiscovered { repo.isNewlyDiscovered = false }
        }
    }

    @ViewBuilder private var nothingSelected: some View {
        if repositories.isEmpty && accounts.isEmpty {
            ContentUnavailableView {
                Label("See how your GitHub projects are doing", systemImage: "chart.line.uptrend.xyaxis")
            } description: {
                Text("Add a repository, or follow a person or an organisation. It can be yours or anyone’s. ElBee Stats saves the figures from now on, because GitHub keeps no history of downloads.")
            } actions: {
                Button("Add…") { model.isShowingAddSheet = true }
                    .buttonStyle(.accentProminent)
                Button("Restore a Backup…") {
                    settingsPane = .data
                    openSettings()
                }
            }
        } else {
            ContentUnavailableView("Choose a Repository", systemImage: "sidebar.left",
                                   description: Text("Pick a repository or an account in the sidebar to see how it’s doing."))
        }
    }
}

/// After removing something: says what went, and offers it back for a while. ⌘Z does the same.
struct RemovalBanner: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    var body: some View {
        if let removal = model.lastRemoval {
            HStack(spacing: Space.m) {
                Text("Removed \(removal.title)").lineLimit(1)
                Button("Undo") { model.undo(removal) }
                    .help("Bring it back with all its history (⌘Z)")
                Button { model.lastRemoval = nil } label: { Image(systemName: "xmark") }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Dismiss")
            }
            .padding(.horizontal, Space.m).padding(.vertical, Space.s)
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(.separator))
            .padding(.bottom, Space.m)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .task(id: removal.id) {
                AccessibilityNotification.Announcement("Removed \(removal.title). You can undo this.").post()
                // Longer with VoiceOver, to reach the button. Undo in the Edit menu keeps working afterwards.
                try? await Task.sleep(for: .seconds(voiceOver ? 60 : 15))
                if !Task.isCancelled, model.lastRemoval == removal { model.lastRemoval = nil }
            }
        }
    }
}

nonisolated enum SettingsKeys {
    static let autoRefreshMinutes = "autoRefreshMinutes"
    /// Auto-refresh for a new install: every 6 hours, so history, deltas and notifications work from the start.
    static let defaultAutoRefreshMinutes = 360
    static let accountCheckMinutes = "accountCheckMinutes"
    static let countAuxiliaryAssets = "countAuxiliaryAssets"
    static let estimateAutomatedDownloads = "estimateAutomatedDownloads"
    static let historyRepository = "historyRepository"
    static let historyAutoImport = "historyAutoImport"
    static let lastHistoryImportAt = "lastHistoryImportAt"
    static let lastHistoryImportResult = "lastHistoryImportResult"
    static let historyImportedPaths = "historyImportedPaths"
    static let lastAutoRefreshAt = "lastAutoRefreshAt"
    static let lastCompactionAt = "lastCompactionAt"
    static let showMenuBarExtra = "showMenuBarExtra"
    static let showInDock = "showInDock"
    static let lastWeeklySummaryAt = "lastWeeklySummaryAt"
    static let importedTotalsRepaired = "importedTotalsRepaired"
    /// The days a repository's page looks back (`StatsRange`), and how its sidebar is ordered (`SidebarSort`).
    static let statsRange = "statsRange"
    static let sidebarSort = "sidebarSort"
    /// What a newly followed account shows.
    static let newAccountForks = "newAccountForks"
    static let newAccountArchived = "newAccountArchived"
    static let newAccountWithoutReleases = "newAccountWithoutReleases"
    static let lastBackupAt = "lastBackupAt"
    static let settingsPane = "settingsPane"

    /// Settles Auto-refresh the first time 1.4.1 or later runs. A new install gets `defaultAutoRefreshMinutes`.
    /// An install from before then that never chose had Off (the old default), so it keeps Off: that's what it
    /// has been showing. A choice already made is never changed.
    static func settleAutoRefreshDefault(_ defaults: UserDefaults = .standard, isExistingInstall: Bool) {
        guard defaults.object(forKey: autoRefreshMinutes) == nil else { return }
        defaults.set(isExistingInstall ? 0 : defaultAutoRefreshMinutes, forKey: autoRefreshMinutes)
    }
}
