import SwiftData
import SwiftUI

@main
struct GitHubDownloadStatsApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    private let container: ModelContainer
    private let storeProblem: StoreProblem?
    @State private var model: AppModel
    @State private var updater = AppUpdater()
    @AppStorage(SettingsKeys.showMenuBarExtra) private var showMenuBarExtra = true

    init() {
        #if DEMO
        if AppEnvironment.demoMode == .refused {
            FileHandle.standardError.write(Data("Demo mode runs only in a demo copy with its own bundle identifier, so it can't touch your settings. Make one with Scripts/make-demo-app.sh.\n".utf8))
            exit(64)
        }
        #endif
        // Unit tests run inside the app: give them a throwaway store and leave real data alone.
        let configuration = StatsStore.configuration(inMemory: AppEnvironment.usesThrowawayState)
        var problem: StoreProblem?
        do {
            container = try StatsStore.open(configuration)
        } catch {
            // Never start an empty database over one that can't be read: say so, and leave the file alone.
            problem = StoreProblem(url: configuration.url, message: error.localizedDescription)
            do {
                container = try StatsStore.open(StatsStore.configuration(inMemory: true))
            } catch {
                fatalError("Could not create SwiftData container: \(error)")
            }
        }
        storeProblem = problem
        AppDelegate.hasStoreProblem = problem != nil
        let model = AppModel(context: container.mainContext)
        _model = State(initialValue: model)
        // Scheduled refreshes, account checks and clean-up run for the app's lifetime,
        // not just while the main window is open.
        #if DEMO
        if AppEnvironment.isDemo {
            Task { await model.loadDemoData() }
            return
        }
        #endif
        if !AppEnvironment.isRunningTests, problem == nil {
            let context = container.mainContext
            let hasData = ((try? context.fetchCount(FetchDescriptor<TrackedRepository>())) ?? 0) > 0
                || ((try? context.fetchCount(FetchDescriptor<TrackedAccount>())) ?? 0) > 0
            SettingsKeys.settleAutoRefreshDefault(isExistingInstall: hasData)
            // At launch, so it runs even when the app starts with only the menu bar showing.
            model.repairImportedTotals()
            model.startBackgroundWork()
        }
    }

    var body: some Scene {
        Window("ElBee Stats", id: "main") {
            if AppEnvironment.isRunningTests {
                Text("Running tests…").frame(width: 300, height: 120)
            } else if let storeProblem {
                StoreRecoveryView(problem: storeProblem)
            } else {
                ContentView()
                    .environment(model)
            }
        }
        .modelContainer(container)
        .defaultSize(width: 1280, height: 820)
        .commands { AppCommands(model: model, updater: updater) }

        Settings {
            if storeProblem == nil {
                SettingsView()
                    .environment(model)
                    .environment(updater)
                    .modelContainer(container)
            } else {
                Text("Settings are available once your saved data can be opened.").padding(Space.xl)
            }
        }

        MenuBarExtra(isInserted: AppEnvironment.isRunningTests || storeProblem != nil ? .constant(false) : AppEnvironment.isDemo ? .constant(true) : $showMenuBarExtra) {
            MenuBarView()
                .environment(model)
                .modelContainer(container)
        } label: {
            // The app icon's honeycomb cell and rising line as a template image, so it doesn't read as a download manager.
            MenuBarLabel(model: model)
        }
        .menuBarExtraStyle(.window)
    }
}

/// The menu bar icon. It's there from launch, so it also gives the model a way to open the main window
/// (from a notification, say) when the app starts at login without one.
private struct MenuBarLabel: View {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Image("MenuBarIcon")
            .accessibilityLabel("ElBee Stats")
            .onAppear { model.openMainWindow = { openWindow(id: "main") } }
    }
}

struct AppCommands: Commands {
    let model: AppModel
    let updater: AppUpdater

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("About ElBee Stats") {
                let dark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                NSApp.orderFrontStandardAboutPanel(options: [.credits: MadeByElBeeHQ.aboutCredits(dark: dark)])
                NSApp.activate()
            }
        }
        CommandGroup(after: .appInfo) {
            Button("Check for Updates…") { updater.checkForUpdates() }
                .disabled(!updater.isConfigured || !updater.canCheckForUpdates)
        }
        CommandGroup(replacing: .newItem) {
            Button("Add Repository or Account…") { model.isShowingAddSheet = true }
                .keyboardShortcut("n", modifiers: .command)
        }
        CommandGroup(after: .textEditing) {
            Button("Filter Sidebar") { model.isFilteringSidebar = true }
                .keyboardShortcut("f", modifiers: .command)
        }
        CommandMenu("Repository") {
            Button("Refresh") { Task { await model.userRefreshSelected() } }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(model.selectedRepositoryID == nil)
            Button("Refresh All") { Task { await model.userRefreshAll() } }
                .keyboardShortcut("r", modifiers: [.command, .shift])
            Button("Check Followed Accounts for New Repositories") { Task { await model.syncAllAccounts() } }
                .keyboardShortcut("k", modifiers: [.command, .shift])
            Divider()
            Picker("View", selection: Binding(get: { model.detailTab }, set: { model.detailTab = $0 })) {
                Text("Overview").tag(DetailTab.overview).keyboardShortcut("1", modifiers: .command)
                Text("Downloads").tag(DetailTab.downloads).keyboardShortcut("2", modifiers: .command)
                Text("Releases").tag(DetailTab.releases).keyboardShortcut("3", modifiers: .command)
                Text("Audience").tag(DetailTab.audience).keyboardShortcut("4", modifiers: .command)
            }
            .disabled(model.selectedRepository == nil)
            Divider()
            Button("Export as CSV…") { export(.csv) }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(model.selectedRepository == nil)
            Button("Export as JSON…") { export(.json) }
                .keyboardShortcut("j", modifiers: [.command, .shift])
                .disabled(model.selectedRepository == nil)
        }
    }

    private func export(_ format: ExportFormat) {
        guard let repo = model.selectedRepository else { return }
        do { try ExportService.export(repo, as: format) } catch { model.alert = AppAlert(title: "Couldn’t export \(repo.name)", message: error.localizedDescription) }
    }
}

/// Keeps the app alive in the menu bar after the main window closes, so scheduled work continues.
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// The recovery window is showing, so it mustn't hide at login or leave the app running without a window.
    static var hasStoreProblem = false

    /// Before launch finishes, so a hidden Dock icon doesn't appear first and then vanish.
    func applicationWillFinishLaunching(_ notification: Notification) {
        DockIcon.start()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if !Self.hasStoreProblem { LoginLaunch.hideMainWindowIfNeeded() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        Self.hasStoreProblem || !(UserDefaults.standard.object(forKey: SettingsKeys.showMenuBarExtra) as? Bool ?? true)
    }
}

nonisolated enum AppEnvironment {
    /// True when the app is hosting the unit-test bundle.
    static let isRunningTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    #if DEMO
    /// Demo mode (`ELBEE_STATS_DEMO=1`), for website screenshots: a throwaway in-memory store filled with made-up
    /// repositories, and no network, Keychain, updates, notifications, scheduled work or Dock change.
    /// It runs only in a demo copy with its own bundle identifier (`Scripts/make-demo-app.sh`), so preferences, window
    /// positions and saved state go to that copy's own domain and never reach the person's settings.
    static let demoMode = DemoMode(flag: ProcessInfo.processInfo.environment["ELBEE_STATS_DEMO"] == "1",
                                   isRunningTests: isRunningTests, bundleID: Bundle.main.bundleIdentifier)
    static let isDemo = demoMode == .on

    nonisolated enum DemoMode: Equatable {
        case off, on
        /// The flag is set on the real app: refuse rather than write to the person's preferences domain.
        case refused

        static let bundleSuffix = ".demo"

        init(flag: Bool, isRunningTests: Bool, bundleID: String?) {
            guard flag, !isRunningTests else { self = .off; return }
            self = bundleID?.hasSuffix(Self.bundleSuffix) == true ? .on : .refused
        }
    }
    #else
    /// Releases are built without the DEMO condition, so they contain no demo mode at all.
    static let isDemo = false
    #endif
    /// Tests and demo mode both use a throwaway store and stay away from the Keychain and the updater.
    static let usesThrowawayState = isRunningTests || isDemo
}
