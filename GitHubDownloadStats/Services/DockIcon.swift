import AppKit

/// Shows or hides ElBee Stats' Dock icon. Hiding it makes the app a menu bar app (an "accessory" app: no Dock icon
/// and no app menu), so it's only allowed while the menu bar icon is showing; otherwise there'd be no way back in.
nonisolated enum DockIcon {
    static func shouldHide(showInDock: Bool, showInMenuBar: Bool) -> Bool {
        !showInDock && showInMenuBar
    }

    /// Reads both settings (each on by default) and applies them.
    @MainActor
    static func apply() {
        guard !AppEnvironment.usesThrowawayState else { return }
        let defaults = UserDefaults.standard
        let hide = shouldHide(showInDock: defaults.object(forKey: SettingsKeys.showInDock) as? Bool ?? true,
                              showInMenuBar: defaults.object(forKey: SettingsKeys.showMenuBarExtra) as? Bool ?? true)
        let policy: NSApplication.ActivationPolicy = hide ? .accessory : .regular
        guard NSApp.activationPolicy() != policy else { return }
        NSApp.setActivationPolicy(policy)
        // Changing the policy sends the app to the background; bring back whichever window was in use.
        DispatchQueue.main.async { NSApp.activate() }
    }
}
