import AppKit
import Observation
import Sparkle

/// Wraps Sparkle's standard updater (scheduled checks, the native update prompts, signed downloads and the
/// install-and-relaunch step), as ElBee Player does. Updates are described by the appcast named in Info.plist
/// (SUFeedURL, on the public ElBeeHQ/ElBeeStats repository) and are accepted only if they carry a valid EdDSA
/// signature for SUPublicEDKey.
@Observable
final class AppUpdater: NSObject {
    private let controller: SPUStandardUpdaterController
    @ObservationIgnored private var canCheckObservation: NSKeyValueObservation?
    @ObservationIgnored private var lastCheckObservation: NSKeyValueObservation?

    /// False until a public signing key is in Info.plist (Sparkle refuses unsigned updates), and while tests run.
    let isConfigured: Bool

    private(set) var canCheckForUpdates = false
    private(set) var lastCheck: Date?
    var automaticallyChecks: Bool {
        didSet { controller.updater.automaticallyChecksForUpdates = automaticallyChecks }
    }

    /// The version being run (MARKETING_VERSION).
    var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
    }

    override init() {
        let key = (Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        isConfigured = !key.isEmpty && !AppEnvironment.usesThrowawayState
        controller = SPUStandardUpdaterController(startingUpdater: isConfigured, updaterDelegate: nil, userDriverDelegate: nil)
        automaticallyChecks = controller.updater.automaticallyChecksForUpdates
        super.init()
        // Follow Sparkle's own record, so cancelled or scheduled checks show the right time too.
        lastCheckObservation = controller.updater.observe(\.lastUpdateCheckDate, options: [.initial, .new]) { [weak self] updater, _ in
            let date = updater.lastUpdateCheckDate
            Task { @MainActor [weak self] in self?.lastCheck = date }
        }
        canCheckObservation = controller.updater.observe(\.canCheckForUpdates, options: [.initial, .new]) { [weak self] updater, _ in
            let can = updater.canCheckForUpdates
            Task { @MainActor [weak self] in self?.canCheckForUpdates = can }
        }
    }

    /// Sparkle's own "Check for Updates…": shows its progress, release notes, install and relaunch prompts.
    func checkForUpdates() {
        guard isConfigured else { return }
        NSApp.activate()
        controller.checkForUpdates(nil)
    }
}
