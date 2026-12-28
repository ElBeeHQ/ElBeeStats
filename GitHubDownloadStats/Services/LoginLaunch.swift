import AppKit
import CoreServices

/// Starts ElBee Stats without its main window when macOS opens it at login, so it waits in the menu bar.
/// Opening it yourself still shows the window.
nonisolated enum LoginLaunch {
    /// Only with the menu bar icon showing: without it, closing the last window quits the app.
    static func shouldHideMainWindow(openedAtLogin: Bool, showInMenuBar: Bool) -> Bool {
        openedAtLogin && showInMenuBar
    }

    /// True for the "open application" event macOS sends a login item. Valid only while the app is launching.
    static func isLoginItemEvent(_ event: NSAppleEventDescriptor?) -> Bool {
        guard let event, event.eventID == AEEventID(kAEOpenApplication) else { return false }
        return event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
    }

    /// Call from `applicationDidFinishLaunching`, while the launch event is still current.
    @MainActor
    static func hideMainWindowIfNeeded() {
        guard !AppEnvironment.usesThrowawayState,
              shouldHideMainWindow(openedAtLogin: isLoginItemEvent(NSAppleEventManager.shared().currentAppleEvent),
                                   showInMenuBar: UserDefaults.standard.object(forKey: SettingsKeys.showMenuBarExtra) as? Bool ?? true)
        else { return }
        closeMainWindow()
        // SwiftUI may show the window just after launch finishes.
        DispatchQueue.main.async { closeMainWindow() }
    }

    @MainActor
    private static func closeMainWindow() {
        for window in NSApp.windows where window.isVisible && window.identifier?.rawValue.hasPrefix("main") == true {
            window.close()
        }
    }
}
