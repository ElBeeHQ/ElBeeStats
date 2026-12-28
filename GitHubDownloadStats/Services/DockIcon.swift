import AppKit

/// Shows or hides ElBee Stats' Dock icon. Hiding it makes the app a menu bar app (an "accessory" app: no Dock icon
/// and no app menu), so it's only allowed while the menu bar icon is showing; otherwise there'd be no way back in.
///
/// macOS never shows an accessory app's menus, even when its window is in front: they stay the previous app's. So the
/// Dock icon is hidden only while no window is open. Opening one makes this a regular app until the last one closes.
nonisolated enum DockIcon {
    static func shouldHide(showInDock: Bool, showInMenuBar: Bool, hasOpenWindow: Bool) -> Bool {
        !showInDock && showInMenuBar && !hasOpenWindow
    }

    /// Applies the settings now, and again whenever a window opens or closes. Call once, before launch finishes.
    @MainActor
    static func start() {
        guard !AppEnvironment.usesThrowawayState else { return }
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didChangeOcclusionStateNotification, NSWindow.willCloseNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                // Afterwards, because a closing window still counts as open.
                Task { @MainActor in apply() }
            }
        }
        apply()
    }

    /// Reads both settings (each on by default) and applies them.
    @MainActor
    static func apply() {
        // Hiding the app (⌘H) hides its windows without closing them.
        guard !AppEnvironment.usesThrowawayState, !NSApp.isHidden else { return }
        let defaults = UserDefaults.standard
        let hide = shouldHide(showInDock: defaults.object(forKey: SettingsKeys.showInDock) as? Bool ?? true,
                              showInMenuBar: defaults.object(forKey: SettingsKeys.showMenuBarExtra) as? Bool ?? true,
                              hasOpenWindow: hasOpenWindow)
        use(hide ? .accessory : .regular)
    }

    /// Opens a window from the menu bar icon or a notification, in front and with this app's menus.
    @MainActor
    static func open(_ openWindow: () -> Void) {
        // First, so the window opens in an app that can have menus.
        if !AppEnvironment.usesThrowawayState { use(.regular) }
        openWindow()
        NSApp.activate()
    }

    /// The main window, Settings, About or an update window, minimised or not. The menu bar icon's own panel isn't one.
    @MainActor
    private static var hasOpenWindow: Bool {
        NSApp.windows.contains { ($0.isVisible || $0.isMiniaturized) && $0.styleMask.contains(.titled) && $0.level == .normal }
    }

    @MainActor
    private static func use(_ policy: NSApplication.ActivationPolicy) {
        guard NSApp.activationPolicy() != policy else { return }
        NSApp.setActivationPolicy(policy)
        // Becoming a regular app doesn't bring its menus up by itself.
        if policy == .regular { DispatchQueue.main.async { NSApp.activate() } }
    }
}
