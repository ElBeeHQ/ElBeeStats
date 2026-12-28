import AppKit
import Foundation
import SwiftData

/// Background scheduling, snapshot clean-up and notification triggers.
/// Runs from app launch, so refreshes continue while the main window is closed
/// (the app stays alive in the menu bar).
extension AppModel {

    // MARK: Scheduler

    func startBackgroundWork() {
        guard schedulerTask == nil else { return }
        schedulerTask = Task { [weak self] in
            await self?.notifications.requestAuthorizationIfNeeded()
            try? await Task.sleep(for: .seconds(15)) // let launch settle
            while !Task.isCancelled {
                await self?.runScheduledWork()
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    /// Checks elapsed time against each schedule, so it copes with sleep/wake and App Nap.
    func runScheduledWork(now: Date = .now) async {
        let defaults = UserDefaults.standard

        let refreshMinutes = defaults.object(forKey: SettingsKeys.autoRefreshMinutes) as? Int ?? SettingsKeys.defaultAutoRefreshMinutes
        let lastRefresh = defaults.object(forKey: SettingsKeys.lastAutoRefreshAt) as? Date ?? .distantPast
        if refreshMinutes > 0, now.timeIntervalSince(lastRefresh) >= Double(refreshMinutes) * 60 {
            let activity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiatedAllowingIdleSystemSleep], reason: "Refreshing GitHub download statistics")
            await refreshAll()
            ProcessInfo.processInfo.endActivity(activity)
        }

        let accountMinutes = defaults.object(forKey: SettingsKeys.accountCheckMinutes) as? Int ?? 360
        if accountMinutes > 0 { await syncAccountsIfDue(intervalMinutes: accountMinutes) }

        let lastCompaction = defaults.object(forKey: SettingsKeys.lastCompactionAt) as? Date ?? .distantPast
        if now.timeIntervalSince(lastCompaction) >= 6 * 3600 { compactSnapshots(now: now) }

        postWeeklySummaryIfDue(now: now)
        await importHistoryIfDue(now: now)
    }

    // MARK: Weekly summary

    /// Once a week, from Monday 9:00 (or the first time the app runs after it).
    func postWeeklySummaryIfDue(now: Date = .now) {
        guard NotificationService.isEnabled(.weeklySummary) else { return }
        let due = WeeklySummary.dueDate(forWeekContaining: now)
        let last = UserDefaults.standard.object(forKey: SettingsKeys.lastWeeklySummaryAt) as? Date ?? .distantPast
        guard now >= due, last < due, let summary = weeklySummary(now: now) else { return }
        UserDefaults.standard.set(now, forKey: SettingsKeys.lastWeeklySummaryAt)
        notifications.post(.weeklySummary, title: summary.title, body: summary.body,
                           identifier: "weekly.\(due.formatted(.iso8601.year().month().day()))")
    }

    func weeklySummary(now: Date = .now) -> WeeklySummary? {
        let repos = (try? context.fetch(FetchDescriptor<TrackedRepository>())) ?? []
        let includeAux = CountingPolicy.includeAuxiliary
        let inputs = repos.map { repo in
            let adjuster = SnapshotAdjuster(excluded: Set(repo.allAssets.filter { !$0.isCounted(includeAuxiliary: includeAux) }.map(\.assetID)))
            return WeeklySummary.Input(name: repo.name, points: repo.sortedSnapshots.map { ($0.timestamp, adjuster.total($0)) })
        }
        return WeeklySummary(inputs, now: now)
    }

    // MARK: Snapshot clean-up

    var snapshotCount: Int { (try? context.fetchCount(FetchDescriptor<Snapshot>())) ?? 0 }

    /// Deletes redundant old snapshots (see `SnapshotCompactor`). Returns how many were removed.
    @discardableResult
    func compactSnapshots(now: Date = .now) -> Int {
        let repos = (try? context.fetch(FetchDescriptor<TrackedRepository>())) ?? []
        var removed = 0
        for repo in repos {
            let snaps = repo.sortedSnapshots
            let indices = SnapshotCompactor.indicesToRemove(snaps.map(\.timestamp), now: now)
            for i in indices { context.delete(snaps[i]) }
            removed += indices.count
        }
        if removed > 0 { try? context.save() }
        UserDefaults.standard.set(now, forKey: SettingsKeys.lastCompactionAt)
        return removed
    }

    // MARK: Opening the main window

    func openRepository(fullName: String) {
        let repos = (try? context.fetch(FetchDescriptor<TrackedRepository>())) ?? []
        if let repo = repos.first(where: { $0.fullName.caseInsensitiveCompare(fullName) == .orderedSame }) {
            selectedRepositoryID = repo.persistentModelID
            detailTab = .overview
        }
        showMainWindow()
    }

    func showMainWindow() {
        openMainWindow?()
        NSApp.activate()
    }

    // MARK: Notification triggers

    func notifyMilestone(_ repo: TrackedRepository, from old: Int, to new: Int) {
        guard let milestone = TrendSummary.milestones.last(where: { $0 >= 100 && $0 > old && $0 <= new }) else { return }
        notifications.post(.milestone,
                           title: "\(repo.name) passed \(milestone.formatted()) downloads",
                           body: "\(repo.fullName) now has \(new.formatted()) downloads.",
                           repositoryFullName: repo.fullName,
                           identifier: "milestone.\(repo.fullName).\(milestone)")
    }

    func notifyNewReleases(_ tags: [String], in repo: TrackedRepository) {
        for tag in tags.prefix(3) {
            notifications.post(.newRelease,
                               title: "New release: \(repo.name) \(tag)",
                               body: "\(repo.fullName) published \(tag).",
                               repositoryFullName: repo.fullName,
                               identifier: "release.\(repo.fullName).\(tag)")
        }
    }

    func notifyNewRepositories(_ repos: [TrackedRepository], account: TrackedAccount) {
        guard !repos.isEmpty else { return }
        let names = repos.prefix(3).map(\.name).joined(separator: ", ") + (repos.count > 3 ? " and \(repos.count - 3) more" : "")
        notifications.post(.newRepository,
                           title: repos.count == 1 ? "New repository from @\(account.login)" : "\(repos.count) new repositories from @\(account.login)",
                           body: "Now tracking \(names).",
                           repositoryFullName: repos.count == 1 ? repos[0].fullName : nil,
                           identifier: "newrepos.\(account.login).\(Date.now.timeIntervalSince1970)")
    }

    /// Notifies once per repository per day when today's downloads are ≥ 3× the recent daily average.
    func checkForSpike(_ repo: TrackedRepository) {
        guard !AppEnvironment.isDemo else { return }
        let daily = RepositoryMetrics.dailyDeltaSeries(repo)
        guard daily.count >= 4, let today = daily.last, Calendar.current.isDateInToday(today.date) else { return }
        let previous = daily.dropLast().suffix(7)
        let average = Double(previous.reduce(0) { $0 + $1.value }) / Double(previous.count)
        guard Double(today.value) >= max(average * 3, 20) else { return }

        let key = "spikeNotified.\(repo.fullName)"
        let stamp = today.date.formatted(.iso8601.year().month().day())
        guard UserDefaults.standard.string(forKey: key) != stamp else { return }
        UserDefaults.standard.set(stamp, forKey: key)

        let multiple = average > 0 ? " — about \(Int((Double(today.value) / average).rounded()))× the usual \(average.perDayFormatted)/day" : ""
        notifications.post(.spike,
                           title: "Download spike: \(repo.name)",
                           body: "\(today.value.formatted()) downloads today\(multiple).",
                           repositoryFullName: repo.fullName,
                           identifier: "spike.\(repo.fullName).\(stamp)")
    }

    func notifyFailureIfNeeded(_ repo: TrackedRepository, error: Error) {
        guard repo.consecutiveFailures == 3 else { return }
        notifications.post(.failure,
                           title: "Can’t refresh \(repo.name)",
                           body: "\(repo.fullName) has failed to refresh 3 times in a row: \(error.localizedDescription)",
                           repositoryFullName: repo.fullName,
                           identifier: "failure.\(repo.fullName).\(repo.consecutiveFailures)")
    }

    /// Once per token: GitHub rejected it, and refreshes carry on with public access only.
    func notifyTokenRejectedIfNeeded() {
        guard hasToken, rateLimit.tokenRejected, !didNotifyTokenRejected else { return }
        didNotifyTokenRejected = true
        notifications.post(.failure,
                           title: "GitHub rejected your token",
                           body: "ElBee Stats is using public access for now. Save a new Personal Access Token in Settings.",
                           repositoryFullName: nil,
                           identifier: "failure.token-rejected")
    }
}
