import AppKit
import Foundation
import Observation
import UserNotifications

/// Posts native notifications and routes clicks back to the right repository.
@Observable
final class NotificationService: NSObject, UNUserNotificationCenterDelegate {
    nonisolated enum Kind: String, CaseIterable, Identifiable, Sendable {
        case weeklySummary, milestone, newRelease, newRepository, spike, failure
        var id: String { rawValue }
        var settingsKey: String { "notify.\(rawValue)" }

        var title: String {
            switch self {
            case .weeklySummary: return "Weekly summary"
            case .milestone: return "Download milestones"
            case .newRelease: return "New releases"
            case .newRepository: return "New repositories from followed accounts"
            case .spike: return "Download spikes"
            case .failure: return "Refresh problems"
            }
        }

        var detail: String {
            switch self {
            case .weeklySummary: return "On Mondays: downloads in the last 7 days against the week before, and your most downloaded repositories."
            case .milestone: return "When a repository passes 100, 250, 500, 1,000… downloads."
            case .newRelease: return "When a tracked repository publishes a release."
            case .newRepository: return "When a person or organisation you follow creates a repository."
            case .spike: return "When a day’s downloads reach at least 3× the usual pace."
            case .failure: return "When a repository fails to refresh 3 times in a row, or the token is rejected."
            }
        }
    }

    var authorizationStatus: UNAuthorizationStatus = .notDetermined
    /// Opens a repository by full name, or just the main window for nil.
    @ObservationIgnored var onOpenRepository: ((String?) -> Void)?

    override init() {
        super.init()
        UNUserNotificationCenter.current().delegate = self
    }

    nonisolated static func isEnabled(_ kind: Kind) -> Bool {
        UserDefaults.standard.object(forKey: kind.settingsKey) as? Bool ?? true
    }

    func refreshStatus() async {
        authorizationStatus = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    /// Asks for permission the first time; afterwards just reads the current status.
    func requestAuthorizationIfNeeded() async {
        guard !AppEnvironment.isDemo else { return }
        await refreshStatus()
        guard authorizationStatus == .notDetermined, Kind.allCases.contains(where: Self.isEnabled) else { return }
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        await refreshStatus()
    }

    func post(_ kind: Kind, title: String, body: String, repositoryFullName: String? = nil, identifier: String) {
        guard Self.isEnabled(kind), !AppEnvironment.isDemo else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.threadIdentifier = repositoryFullName ?? kind.rawValue
        if let repositoryFullName { content.userInfo = ["repository": repositoryFullName] }
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        Task { try? await UNUserNotificationCenter.current().add(request) }
    }

    // MARK: UNUserNotificationCenterDelegate

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        let fullName = response.notification.request.content.userInfo["repository"] as? String
        await MainActor.run {
            NSApp.activate()
            self.onOpenRepository?(fullName)
        }
    }
}
