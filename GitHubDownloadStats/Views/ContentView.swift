import SwiftData
import SwiftUI

struct ContentView: View {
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
                ContentUnavailableView {
                    Label("No Repository Selected", systemImage: "shippingbox")
                } description: {
                    Text("Select a repository in the sidebar, or add one to start tracking release downloads.")
                } actions: {
                    Button("Add Repository…") { model.isShowingAddSheet = true }
                        .keyboardShortcut("n", modifiers: .command)
                }
                .toolbar {
                    ToolbarItem(placement: .primaryAction) { RateLimitIndicator() }
                }
            }
        }
        .overlay(alignment: .bottom) { RefreshChangeBanner() }
        .animation(.default, value: model.lastRefreshChange)
        .frame(minWidth: 960, minHeight: 600)
        .sheet(isPresented: $model.isShowingAddSheet) {
            AddRepositorySheet()
        }
        .sheet(isPresented: Binding(get: { model.linkSourceTargetID != nil }, set: { if !$0 { model.linkSourceTargetID = nil } })) {
            if let repo = model.linkSourceTarget { LinkSourceSheet(repository: repo) }
        }
        .alert("Something went wrong",
               isPresented: Binding(get: { model.alertMessage != nil }, set: { if !$0 { model.alertMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.alertMessage ?? "")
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

    /// Settles Auto-refresh the first time 1.4.1 or later runs. A new install gets `defaultAutoRefreshMinutes`.
    /// An install from before then that never chose had Off (the old default), so it keeps Off: that's what it
    /// has been showing. A choice already made is never changed.
    static func settleAutoRefreshDefault(_ defaults: UserDefaults = .standard, isExistingInstall: Bool) {
        guard defaults.object(forKey: autoRefreshMinutes) == nil else { return }
        defaults.set(isExistingInstall ? 0 : defaultAutoRefreshMinutes, forKey: autoRefreshMinutes)
    }
}
