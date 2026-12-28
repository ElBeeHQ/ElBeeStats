import SwiftUI
import UserNotifications

struct SettingsView: View {
    enum Pane: String { case general, gitHub, tracking, notifications, data }

    /// Remembered, and set by buttons elsewhere that open a particular pane.
    @AppStorage(SettingsKeys.settingsPane) private var pane = Pane.general

    var body: some View {
        TabView(selection: $pane) {
            GeneralSettingsView()
                .tabItem { Label("General", systemImage: "gearshape") }
                .tag(Pane.general)
            GitHubSettingsView()
                .tabItem { Label("GitHub", systemImage: "key.horizontal") }
                .tag(Pane.gitHub)
            TrackingSettingsView()
                .tabItem { Label("Tracking", systemImage: "arrow.clockwise") }
                .tag(Pane.tracking)
            NotificationSettingsView()
                .tabItem { Label("Notifications", systemImage: "bell.badge") }
                .tag(Pane.notifications)
            DataSettingsView()
                .tabItem { Label("Data", systemImage: "externaldrive") }
                .tag(Pane.data)
        }
        .frame(width: 560)
    }
}

/// One line saying what a setting does, with anything longer behind a "?".
struct SettingHelp: View {
    let text: String
    var more: String? = nil
    @State private var isShowingMore = false

    init(_ text: String, more: String? = nil) {
        self.text = text
        self.more = more
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let more {
                Spacer(minLength: 0)
                HelpLink { isShowingMore = true }
                    .controlSize(.small)
                    .popover(isPresented: $isShowingMore, arrowEdge: .trailing) {
                        Text(more).font(.body).foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(width: 320, alignment: .leading).padding(Space.l)
                    }
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - General

struct GeneralSettingsView: View {
    @Environment(AppUpdater.self) private var updater
    @AppStorage(SettingsKeys.showMenuBarExtra) private var showMenuBarExtra = true
    @AppStorage(SettingsKeys.showInDock) private var showInDock = true
    @State private var launchAtLogin = LaunchAtLogin.isEnabled
    @State private var needsApproval = LaunchAtLogin.needsApproval
    @State private var loginError: String?

    var body: some View {
        Form {
            Section {
                Toggle("Open at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in
                        do { try LaunchAtLogin.set(enabled); loginError = nil } catch { loginError = error.localizedDescription }
                        launchAtLogin = LaunchAtLogin.isEnabled || LaunchAtLogin.needsApproval
                        needsApproval = LaunchAtLogin.needsApproval
                    }
                if needsApproval {
                    HStack {
                        Label("Allow ElBee Stats in Login Items to finish turning this on.", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(Color.statusWarning)
                        Spacer()
                        Button("Open Login Items") { LaunchAtLogin.openSystemSettings() }
                    }
                }
                if let loginError { Text(loginError).foregroundStyle(Color.statusFailure) }
                Toggle("Show in menu bar", isOn: $showMenuBarExtra)
                    .onChange(of: showMenuBarExtra) { _, shown in
                        // Without the menu bar icon, the Dock icon is the only way back in.
                        if !shown { showInDock = true }
                        DockIcon.apply()
                    }
                Toggle("Show in Dock", isOn: $showInDock)
                    .disabled(!showMenuBarExtra)
                    .onChange(of: showInDock) { DockIcon.apply() }
            } footer: {
                SettingHelp("With the menu bar icon on, ElBee Stats keeps refreshing after you close its window.",
                            more: "When ElBee Stats opens at login, it starts in the menu bar without its window.\n\nTo stop it, choose Quit from the menu bar icon.\n\nThe Dock icon can be hidden only while the menu bar icon is showing, so there’s always a way to open the window. It comes back while a window is open, because macOS shows an app’s menus only when it’s in the Dock.")
            }
            Section {
                @Bindable var updater = updater
                LabeledContent("Version", value: updater.currentVersion)
                Toggle("Look for new versions automatically", isOn: $updater.automaticallyChecks)
                    .disabled(!updater.isConfigured)
                HStack {
                    if let lastCheck = updater.lastCheck {
                        Text("Last checked \(lastCheck, format: .relative(presentation: .named))").foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Check Now…") { updater.checkForUpdates() }
                        .disabled(!updater.isConfigured || !updater.canCheckForUpdates)
                }
            } header: {
                Text("App updates")
            } footer: {
                if updater.isConfigured {
                    SettingHelp("Updating keeps your repositories, history and settings.",
                                more: "New versions come from ElBee Stats’ releases on GitHub. Each one is checked against ElBee Stats’ signing key before it’s installed, then the app restarts.")
                } else {
                    SettingHelp("Updates aren’t set up in this build.")
                }
            }
            Section {
                HStack {
                    Spacer()
                    Link(destination: URL(string: "https://github.com/ElBeeHQ")!) { MadeByElBeeHQ() }
                        .buttonStyle(.plain)
                        .help("Open ElBeeHQ on GitHub")
                        .accessibilityLabel("Made by ElBeeHQ. Opens ElBeeHQ on GitHub.")
                    Spacer()
                }
            }
        }
        .formStyle(.grouped)
        .frame(height: 470)
        .onAppear {
            launchAtLogin = LaunchAtLogin.isEnabled || LaunchAtLogin.needsApproval
            needsApproval = LaunchAtLogin.needsApproval
        }
    }
}

// MARK: - GitHub

/// GitHub's page for making a token, filled in with the least ElBee Stats needs. The person still picks which
/// repositories it covers, and can change anything before making it.
nonisolated enum TokenLink {
    static var url: URL {
        var components = URLComponents(string: "https://github.com/settings/personal-access-tokens/new")!
        components.queryItems = [
            URLQueryItem(name: "name", value: "ElBee Stats"),
            URLQueryItem(name: "description", value: "Lets ElBee Stats on my Mac read releases, downloads and visitors. It can’t change anything."),
            URLQueryItem(name: "expires_in", value: "365"),
            // Private repositories' releases, and visitors. Reading basic details is always included.
            URLQueryItem(name: "contents", value: "read"),
            URLQueryItem(name: "administration", value: "read"),
        ]
        return components.url!
    }
}

struct GitHubSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var tokenField = ""
    @State private var status: String?
    @State private var isVerifying = false
    @State private var errorText: String?

    var body: some View {
        Form {
            Section {
                LabeledContent("Access") {
                    if model.hasToken && model.rateLimit.tokenRejected {
                        Label("GitHub rejected your token", systemImage: "exclamationmark.triangle.fill").foregroundStyle(Color.statusWarning)
                    } else {
                        Label(model.hasToken ? "Using your token" : "Public repositories only", systemImage: model.hasToken ? "checkmark.circle" : "globe")
                    }
                }
                SecureField("Token", text: $tokenField, prompt: Text(model.hasToken ? "Saved in your Keychain" : "Paste it here"))
                    .onSubmit(save)
                HStack {
                    Button("Save", action: save)
                        .disabled(tokenField.trimmingCharacters(in: .whitespaces).isEmpty || isVerifying)
                    if model.hasToken {
                        Button("Remove Token", role: .destructive) {
                            do { try model.removeToken(); status = "Token removed."; errorText = nil } catch { errorText = error.localizedDescription }
                        }
                    }
                    Spacer()
                    if isVerifying { ProgressView().controlSize(.small) }
                    if model.hasToken { Button("Test") { verify() }.disabled(isVerifying) }
                }
                if let errorText {
                    Label(errorText, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Color.statusFailure)
                } else if let status {
                    Text(status).foregroundStyle(.secondary)
                }
            } header: {
                Text("Your access to GitHub")
            } footer: {
                SettingHelp("Optional. ElBee Stats only reads. The token stays in this Mac’s Keychain and goes only to GitHub.")
            }

            Section("Get a token") {
                Text("1. Open GitHub’s form. The name and permissions are filled in for you.")
                Text("2. Under “Repository access”, choose All repositories, or pick the ones you want.")
                Text("3. Click Generate token, copy it and paste it above.")
                Button("Open GitHub’s Form…") { openURL(TokenLink.url) }
            }

            Section {
                unlocks("Far more requests an hour", "5,000 instead of 60, so large accounts refresh quickly", works: true)
                unlocks("When each star was given", "Any token", works: true)
                unlocks("Private repositories", "The permission called Contents, read-only", works: nil)
                unlocks("Visitors to your repositories", "The permission called Administration, read-only", works: nil)
            } header: {
                Text("What a token adds")
            }

            Section {
                let limit = model.rateLimit
                LabeledContent("Requests left this hour") {
                    if let r = limit.remaining, let l = limit.limit, limit.fraction() != nil {
                        Text("\(r.formatted()) of \(l.formatted())").monospacedDigit()
                    } else {
                        Text("Not known yet").foregroundStyle(.secondary)
                    }
                }
                if let reset = limit.reset, reset > .now {
                    LabeledContent("Full again at", value: reset.formatted(date: .omitted, time: .shortened))
                }
            } footer: {
                SettingHelp("GitHub limits how often apps can ask it for figures. Refreshing one repository takes 2 to 6 requests.")
            }
        }
        .formStyle(.grouped)
        .frame(height: 620)
        .task { await model.updateRateLimit() }
    }

    /// `works`: true when any token gives it; nil when it depends on the token's permissions.
    private func unlocks(_ what: String, _ needs: String, works: Bool?) -> some View {
        let on = works == true && model.hasToken && !model.rateLimit.tokenRejected
        return LabeledContent {
            if on { Label("On", systemImage: "checkmark").foregroundStyle(.secondary) }
        } label: {
            Text(what)
            Text(needs)
        }
    }

    private func save() {
        let candidate = tokenField
        guard !candidate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !isVerifying else { return }
        isVerifying = true
        errorText = nil
        status = nil
        Task {
            defer { isVerifying = false }
            do {
                let login = try await model.setToken(candidate)
                tokenField = ""
                status = "Saved. You’re connected as \(login)."
            } catch {
                errorText = error.localizedDescription
            }
        }
    }

    private func verify() {
        isVerifying = true
        errorText = nil
        Task {
            let result = await model.verifyToken()
            if result.isError { errorText = result.message; status = nil } else { status = result.message }
            isVerifying = false
        }
    }
}

// MARK: - Tracking

struct TrackingSettingsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(SettingsKeys.autoRefreshMinutes) private var autoRefreshMinutes = SettingsKeys.defaultAutoRefreshMinutes
    @AppStorage(SettingsKeys.accountCheckMinutes) private var accountCheckMinutes = 360
    @AppStorage(SettingsKeys.countAuxiliaryAssets) private var countAuxiliaryAssets = false
    @AppStorage(SettingsKeys.estimateAutomatedDownloads) private var estimateAutomatedDownloads = false
    @AppStorage(SettingsKeys.newAccountForks) private var newAccountForks = false
    @AppStorage(SettingsKeys.newAccountArchived) private var newAccountArchived = true
    @AppStorage(SettingsKeys.newAccountWithoutReleases) private var newAccountWithoutReleases = true

    private let accountOptions: [(String, Int)] = [
        ("Never", 0), ("Every hour", 60), ("Every 6 hours", 360), ("Every 12 hours", 720), ("Every day", 1440),
    ]

    private let options: [(String, Int)] = [
        ("Never", 0), ("Every 15 minutes", 15), ("Every 30 minutes", 30), ("Every hour", 60),
        ("Every 3 hours", 180), ("Every 6 hours", 360), ("Every 12 hours", 720), ("Every day", 1440),
    ]

    var body: some View {
        Form {
            Section {
                Picker("Refresh repositories", selection: $autoRefreshMinutes) {
                    ForEach(options, id: \.1) { Text($0.0).tag($0.1) }
                }
                if autoRefreshMinutes == 0 {
                    Label("With this off, history is saved only when you refresh yourself.", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(Color.statusWarning)
                }
                Picker("Look for an account’s new repositories", selection: $accountCheckMinutes) {
                    ForEach(accountOptions, id: \.1) { Text($0.0).tag($0.1) }
                }
            } footer: {
                SettingHelp("Every refresh saves that moment’s figures. GitHub keeps no history of downloads, so these are the only record.",
                            more: "Refreshing happens while ElBee Stats is open, including when only its menu bar icon is showing.\n\nWithout a token, GitHub allows 60 requests an hour. If that isn’t enough, ElBee Stats stops and carries on when the limit resets.\n\nNew repositories of the people and organisations you follow are added by themselves, with a “New” badge.")
            }
            Section("What counts as a download") {
                Toggle(isOn: $countAuxiliaryAssets) {
                    Text("Count files that software fetches")
                    Text("Update feeds and checksums. Leaving this off is closer to real people.")
                }
                .onChange(of: countAuxiliaryAssets) { model.recomputeCountedTotals() }
                Toggle(isOn: $estimateAutomatedDownloads) {
                    Text("Estimate downloads by people")
                    Text("Adds a figure without downloads that look like bots or scripts.")
                }
                SettingHelp("Neither changes what GitHub reports.",
                            more: "Update feeds (such as .json, .yml and .xml) and checksums (such as .sha256) are mostly fetched by apps looking for updates. ElBee Stats shows them separately. You can change how one file counts in Releases › All Files.\n\nThe estimate looks for bursts far above the usual rate, one file of a new release rising far above the others, and every file rising by the same amount at once. It covers only the time ElBee Stats has been saving history.")
            }
            Section {
                Toggle("Repositories without releases", isOn: $newAccountWithoutReleases)
                Toggle("Archived repositories", isOn: $newAccountArchived)
                Toggle("Forks", isOn: $newAccountForks)
            } header: {
                Text("When you follow a new account, show")
            } footer: {
                SettingHelp("For accounts you follow already, use the … menu beside the account’s name in the sidebar.")
            }
        }
        .formStyle(.grouped)
        .frame(height: 600)
    }
}

// MARK: - Notifications

struct NotificationSettingsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(SettingsKeys.autoRefreshMinutes) private var autoRefreshMinutes = SettingsKeys.defaultAutoRefreshMinutes
    @State private var summaryNote: String?

    var body: some View {
        let status = model.notifications.authorizationStatus
        Form {
            Section {
                LabeledContent("Permission") {
                    switch status {
                    case .authorized, .provisional:
                        Label("Allowed", systemImage: "checkmark.circle")
                    case .denied:
                        Label("Turned off in System Settings", systemImage: "bell.slash.fill").foregroundStyle(Color.statusWarning)
                    default:
                        Label("Not asked for yet", systemImage: "questionmark.circle").foregroundStyle(.secondary)
                    }
                }
                if status == .denied {
                    Button("Open Notification Settings") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                } else if status == .notDetermined {
                    Button("Allow Notifications") { Task { await model.notifications.requestAuthorizationIfNeeded() } }
                }
                if autoRefreshMinutes == 0 {
                    Label("Automatic refreshing is off, in Tracking. Most of these come only after a refresh.", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(Color.statusWarning)
                }
            }

            Section {
                ForEach(NotificationService.Kind.allCases) { kind in
                    KindToggle(kind: kind)
                }
            } header: {
                Text("Tell me about")
            } footer: {
                SettingHelp("Click a notification to open that repository.")
            }

            Section {
                HStack {
                    Button("Show This Week’s Summary") {
                        if let summary = model.weeklySummary() {
                            model.notifications.post(.weeklySummary, title: summary.title, body: summary.body,
                                                     identifier: "weekly.preview.\(Date.now.timeIntervalSince1970)")
                            summaryNote = nil
                        } else {
                            summaryNote = "The summary needs a week of history."
                        }
                    }
                    .disabled(!NotificationService.isEnabled(.weeklySummary))
                    if let summaryNote { Text(summaryNote).foregroundStyle(.secondary) }
                }
            } footer: {
                SettingHelp("It arrives on Monday from 9:00, or the first time ElBee Stats runs after that.")
            }
        }
        .formStyle(.grouped)
        .frame(height: 560)
        .task { await model.notifications.refreshStatus() }
    }

    private struct KindToggle: View {
        let kind: NotificationService.Kind
        @AppStorage private var isOn: Bool

        init(kind: NotificationService.Kind) {
            self.kind = kind
            _isOn = AppStorage(wrappedValue: true, kind.settingsKey)
        }

        var body: some View {
            Toggle(isOn: $isOn) {
                Text(kind.title)
                Text(kind.detail)
            }
        }
    }
}
