import SwiftUI
import UserNotifications

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettingsView()
                .tabItem { Label("General", systemImage: "gearshape") }
            BackgroundSettingsView()
                .tabItem { Label("Background", systemImage: "menubar.rectangle") }
            NotificationSettingsView()
                .tabItem { Label("Notifications", systemImage: "bell.badge") }
            GitHubSettingsView()
                .tabItem { Label("GitHub", systemImage: "key.horizontal") }
            HistorySettingsView()
                .tabItem { Label("History", systemImage: "clock.arrow.circlepath") }
        }
        .frame(width: 520)
    }
}

struct GeneralSettingsView: View {
    @Environment(AppUpdater.self) private var updater
    @AppStorage(SettingsKeys.autoRefreshMinutes) private var autoRefreshMinutes = SettingsKeys.defaultAutoRefreshMinutes
    @AppStorage(SettingsKeys.accountCheckMinutes) private var accountCheckMinutes = 360
    @AppStorage(SettingsKeys.countAuxiliaryAssets) private var countAuxiliaryAssets = false
    @AppStorage(SettingsKeys.estimateAutomatedDownloads) private var estimateAutomatedDownloads = false
    @Environment(AppModel.self) private var model

    private let accountOptions: [(String, Int)] = [
        ("Off", 0), ("Every hour", 60), ("Every 6 hours", 360), ("Every 12 hours", 720), ("Every 24 hours", 1440),
    ]

    private let options: [(String, Int)] = [
        ("Off", 0), ("Every 15 minutes", 15), ("Every 30 minutes", 30), ("Every hour", 60),
        ("Every 3 hours", 180), ("Every 6 hours", 360), ("Every 12 hours", 720), ("Every 24 hours", 1440),
    ]

    var body: some View {
        Form {
            Section {
                Picker("Auto-refresh", selection: $autoRefreshMinutes) {
                    ForEach(options, id: \.1) { Text($0.0).tag($0.1) }
                }
            } footer: {
                Text("All tracked repositories are refreshed on this schedule while ElBee Stats is running — including when only the menu bar icon is showing. Each refresh records a snapshot used for delta and history charts. Unauthenticated requests are limited to 60 per hour.")
                    .foregroundStyle(.secondary)
            }
            Section {
                Toggle("Count update & checksum files as downloads", isOn: $countAuxiliaryAssets)
                    .onChange(of: countAuxiliaryAssets) { model.recomputeCountedTotals() }
            } footer: {
                Text("Off by default. Files like update feeds (.json, .yml, .xml) and checksums (.sha256, .sig) are mostly fetched by auto-updaters and scripts, so counting them inflates totals. Update-feed downloads are shown separately as “Update Checks”. You can reclassify any file in the Assets inspector.")
                    .foregroundStyle(.secondary)
            }
            Section {
                Toggle("Estimate downloads by people", isOn: $estimateAutomatedDownloads)
            } footer: {
                Text("Off by default. Adds an “Estimated People” card beside Total Asset Downloads. It looks at the gaps between snapshots for downloads that look automated (bots, CI jobs or mirrors fetching files again): a burst far above the repository’s usual rate, one file of a new release spiking far above the others, or every file rising by the same amount at once. It’s an estimate, and it only covers the time ElBee Stats has been taking snapshots. The total itself never changes.")
                    .foregroundStyle(.secondary)
            }
            Section {
                Picker("Check followed accounts", selection: $accountCheckMinutes) {
                    ForEach(accountOptions, id: \.1) { Text($0.0).tag($0.1) }
                }
            } footer: {
                Text("Looks for repositories newly created by the users and organizations you follow, and starts tracking them. New ones get a “New” badge in the sidebar. Each check costs one request per 100 repositories.")
                    .foregroundStyle(.secondary)
            }
            Section {
                @Bindable var updater = updater
                LabeledContent("Version", value: updater.currentVersion)
                Toggle("Check for updates automatically", isOn: $updater.automaticallyChecks)
                    .disabled(!updater.isConfigured)
                HStack {
                    if let lastCheck = updater.lastCheck {
                        Text("Last checked \(lastCheck, format: .relative(presentation: .named))").foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Check for Updates Now…") { updater.checkForUpdates() }
                        .disabled(!updater.isConfigured || !updater.canCheckForUpdates)
                }
            } header: {
                Text("Updates")
            } footer: {
                Text(updater.isConfigured
                     ? "New versions come from ElBee Stats’ releases on GitHub. Each one is checked against ElBee Stats’ signing key before it’s installed, then the app restarts. Your repositories, history and settings are kept."
                     : "Updates aren’t set up in this build.")
                    .foregroundStyle(.secondary)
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
        .frame(height: 660)
    }
}

struct GitHubSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var tokenField = ""
    @State private var status: String?
    @State private var isVerifying = false
    @State private var errorText: String?

    var body: some View {
        Form {
            Section {
                LabeledContent("Status") {
                    if model.hasToken && model.rateLimit.tokenRejected {
                        Label("Token rejected by GitHub. Using public access", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    } else {
                        Label(model.hasToken ? "Token stored in Keychain" : "No token (public access only)",
                              systemImage: model.hasToken ? "lock.fill" : "lock.open")
                            .foregroundStyle(model.hasToken ? .green : .secondary)
                    }
                }
                SecureField("Personal Access Token", text: $tokenField, prompt: Text(model.hasToken ? "•••••••• (stored)" : "ghp_… or github_pat_…"))
                    .onSubmit(save)
                HStack {
                    Button("Save Token", action: save)
                        .disabled(tokenField.trimmingCharacters(in: .whitespaces).isEmpty || isVerifying)
                    Button("Remove Token", role: .destructive) {
                        do { try model.removeToken(); status = "Token removed."; errorText = nil } catch { errorText = error.localizedDescription }
                    }
                    .disabled(!model.hasToken)
                    Spacer()
                    if isVerifying { ProgressView().controlSize(.small) }
                    Button("Verify") { verify() }.disabled(isVerifying)
                }
                if let errorText {
                    Label(errorText, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).font(.callout)
                } else if let status {
                    Text(status).foregroundStyle(.secondary).font(.callout)
                }
            } header: {
                Text("Authentication")
            } footer: {
                Text("Optional. A token raises the rate limit from 60 to 5,000 requests/hour, enables private repositories, and unlocks clone & view traffic (requires push access — classic “repo” scope, or fine-grained “Administration: Read”). The token is stored only in your macOS Keychain.")
                    .foregroundStyle(.secondary)
            }

            Section("API Quota") {
                let rl = model.rateLimit
                LabeledContent("Remaining") {
                    if let r = rl.remaining, let l = rl.limit { Text("\(r.formatted()) of \(l.formatted())").monospacedDigit() } else { Text("—") }
                }
                if let reset = rl.reset {
                    LabeledContent("Resets", value: reset.formatted(date: .omitted, time: .shortened))
                }
                Gauge(value: rl.fraction) { EmptyView() }
                    .gaugeStyle(.accessoryLinearCapacity)
                    .tint(rl.fraction > 0.33 ? .green : .orange)
            }
        }
        .formStyle(.grouped)
        .frame(height: 400)
        .task { await model.updateRateLimit() }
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
                status = "Saved. Authenticated as \(login)."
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


struct BackgroundSettingsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(SettingsKeys.showMenuBarExtra) private var showMenuBarExtra = true
    @AppStorage(SettingsKeys.showInDock) private var showInDock = true
    @State private var launchAtLogin = LaunchAtLogin.isEnabled
    @State private var needsApproval = LaunchAtLogin.needsApproval
    @State private var loginError: String?
    @State private var snapshotCount = 0
    @State private var compactResult: String?

    var body: some View {
        Form {
            Section {
                Toggle("Show in menu bar", isOn: $showMenuBarExtra)
                    .onChange(of: showMenuBarExtra) { _, shown in
                        // Without the menu bar icon, the Dock icon is the only way back in.
                        if !shown { showInDock = true }
                        DockIcon.apply()
                    }
                Toggle("Show in Dock", isOn: $showInDock)
                    .disabled(!showMenuBarExtra)
                    .onChange(of: showInDock) { DockIcon.apply() }
                Toggle("Open at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in
                        do { try LaunchAtLogin.set(enabled); loginError = nil } catch { loginError = error.localizedDescription }
                        launchAtLogin = LaunchAtLogin.isEnabled || LaunchAtLogin.needsApproval
                        needsApproval = LaunchAtLogin.needsApproval
                    }
                if needsApproval {
                    HStack {
                        Label("Allow ElBee Stats in Login Items to finish turning this on.", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Spacer()
                        Button("Open Login Items") { LaunchAtLogin.openSystemSettings() }
                    }
                    .font(.callout)
                }
                if let loginError { Text(loginError).font(.callout).foregroundStyle(.red) }
            } footer: {
                Text("With the menu bar icon showing, closing the main window keeps ElBee Stats running so scheduled refreshes, account checks and notifications carry on. Quit from the menu bar icon to stop them. When it opens at login, it starts without its window.\n\nTurn off Show in Dock to keep ElBee Stats in the menu bar only: open its window, Settings and Quit from the menu bar icon. The Dock icon can only be hidden while the menu bar icon is showing.")
                    .foregroundStyle(.secondary)
            }

            Section {
                LabeledContent("Stored snapshots", value: snapshotCount.formatted())
                HStack {
                    Button("Clean Up Now") {
                        let removed = model.compactSnapshots()
                        snapshotCount = model.snapshotCount
                        compactResult = removed == 0 ? "Nothing to clean up." : "Removed \(removed.formatted()) redundant snapshots."
                    }
                    if let compactResult { Text(compactResult).font(.callout).foregroundStyle(.secondary) }
                }
            } header: {
                Text("History")
            } footer: {
                Text("Runs automatically every 6 hours. Keeps every snapshot from the last 7 days, one per hour up to 90 days, and one per day after that, so charts look the same while the database stays small.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(height: 440)
        .onAppear {
            snapshotCount = model.snapshotCount
            launchAtLogin = LaunchAtLogin.isEnabled || LaunchAtLogin.needsApproval
            needsApproval = LaunchAtLogin.needsApproval
        }
    }
}

struct NotificationSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var summaryNote: String?

    var body: some View {
        let status = model.notifications.authorizationStatus
        Form {
            Section {
                LabeledContent("Permission") {
                    switch status {
                    case .authorized, .provisional:
                        Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    case .denied:
                        Label("Turned off in System Settings", systemImage: "bell.slash.fill").foregroundStyle(.orange)
                    default:
                        Label("Not requested yet", systemImage: "questionmark.circle").foregroundStyle(.secondary)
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
            }

            Section {
                ForEach(NotificationService.Kind.allCases) { kind in
                    KindToggle(kind: kind)
                }
            } header: {
                Text("Notify me about")
            } footer: {
                Text("Checked after each refresh, so these depend on auto-refresh being on (General tab). Clicking a notification opens that repository.")
                    .foregroundStyle(.secondary)
            }

            Section {
                HStack {
                    Button("Show This Week’s Summary") {
                        if let summary = model.weeklySummary() {
                            model.notifications.post(.weeklySummary, title: summary.title, body: summary.body,
                                                     identifier: "weekly.preview.\(Date.now.timeIntervalSince1970)")
                            summaryNote = nil
                        } else {
                            summaryNote = "The summary needs a week of history: snapshots from at least 7 days ago."
                        }
                    }
                    .disabled(!NotificationService.isEnabled(.weeklySummary))
                    if let summaryNote { Text(summaryNote).font(.callout).foregroundStyle(.secondary) }
                }
            } footer: {
                Text("The weekly summary arrives on Monday from 9:00, or the first time ElBee Stats runs after that.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(height: 520)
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
