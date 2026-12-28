// Checks that ElBee Stats takes over the menus at the top of the screen when it's opened from its menu bar icon, with
// Show in Dock on and off. It starts a built app as macOS does at login, brings Finder to the front, clicks the menu bar
// icon and Open ElBee Stats or Settings, and looks at whose menus are showing and that the icon's panel has closed. It
// quits only the copies it opened.
//
//   swift Scripts/test-menu-bar.swift "/path/to/ElBee Stats.app" [folder for pictures of the menu bar]
//
// Quit ElBee Stats first. It clicks with the mouse, so leave the mouse alone while it runs, and the program running it
// needs System Settings > Privacy & Security > Accessibility. Settings are passed for one run only, never saved.
import AppKit
import ApplicationServices
import CoreServices

func stop(_ message: String) -> Never { print("FAIL  \(message)"); exit(1) }

guard CommandLine.arguments.count >= 2, let bundle = Bundle(path: CommandLine.arguments[1]), let id = bundle.bundleIdentifier
else { stop("Give the path of the built app.") }
let pictures = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : nil
guard AXIsProcessTrusted() else { stop("Allow this program in System Settings > Privacy & Security > Accessibility, then try again.") }
guard NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty else { stop("ElBee Stats is running. Quit it, then try again.") }

func wait(_ seconds: Double) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }

final class Box: @unchecked Sendable { var app: NSRunningApplication?; var done = false }

func openAtLogin(showInDock: Bool) -> NSRunningApplication {
    let configuration = NSWorkspace.OpenConfiguration()
    configuration.activates = false
    // Property list values, so they read as true and false rather than text.
    configuration.arguments = ["-showInDock", showInDock ? "<true/>" : "<false/>", "-showMenuBarExtra", "<true/>"]
    let event = NSAppleEventDescriptor(eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEOpenApplication), targetDescriptor: nil,
                                       returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
    event.setParam(NSAppleEventDescriptor(enumCode: OSType(keyAELaunchedAsLogInItem)), forKeyword: AEKeyword(keyAEPropData))
    configuration.appleEvent = event
    let box = Box()
    NSWorkspace.shared.openApplication(at: bundle.bundleURL, configuration: configuration) { app, _ in
        DispatchQueue.main.async { box.app = app; box.done = true }
    }
    let limit = Date(timeIntervalSinceNow: 30)
    while !box.done, Date() < limit { wait(0.05) }
    guard let app = box.app else { stop("The app didn't open.") }
    return app
}

// MARK: Reading and clicking what's on screen

func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var result: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, name as CFString, &result) == .success ? result : nil
}
func children(_ element: AXUIElement) -> [AXUIElement] { value(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] }

func find(_ element: AXUIElement, depth: Int = 0, where matches: (AXUIElement) -> Bool) -> AXUIElement? {
    if matches(element) { return element }
    guard depth < 14 else { return nil }
    for child in children(element) { if let found = find(child, depth: depth + 1, where: matches) { return found } }
    return nil
}

func isButton(_ element: AXUIElement, named name: String) -> Bool {
    guard value(element, kAXRoleAttribute) as? String == kAXButtonRole else { return false }
    return [kAXTitleAttribute, kAXDescriptionAttribute].contains { value(element, $0) as? String == name }
}

/// The panel under the menu bar icon: the app's only window that isn't at the ordinary level and is taller than the menu bar.
func panelIsOpen(_ app: NSRunningApplication) -> Bool {
    let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    return windows.contains { window in
        guard window[kCGWindowOwnerPID as String] as? pid_t == app.processIdentifier, window[kCGWindowLayer as String] as? Int != 0,
              let bounds = window[kCGWindowBounds as String] as? [String: Double] else { return false }
        return bounds["Height"] ?? 0 > 100 && bounds["Width"] ?? 0 > 200
    }
}

func click(_ element: AXUIElement) -> Bool {
    guard let p = value(element, kAXPositionAttribute), let s = value(element, kAXSizeAttribute) else { return false }
    var origin = CGPoint.zero, size = CGSize.zero
    AXValueGetValue(p as! AXValue, .cgPoint, &origin)
    AXValueGetValue(s as! AXValue, .cgSize, &size)
    let point = CGPoint(x: origin.x + size.width / 2, y: origin.y + size.height / 2)
    for type in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] {
        CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap)
        wait(0.1)
    }
    return true
}

func picture(_ name: String) {
    guard let pictures else { return }
    let task = Process()
    task.executableURL = URL(filePath: "/usr/sbin/screencapture")
    task.arguments = ["-x", "-R0,0,900,60", "\(pictures)/\(name).png"]
    try? task.run()
    task.waitUntilExit()
}

var failed = false
func check(_ passed: Bool, _ message: String) { print("\(passed ? "PASS" : "FAIL")  \(message)"); if !passed { failed = true } }
func menus() -> String { NSWorkspace.shared.menuBarOwningApplication?.bundleIdentifier ?? "nobody" }

for showInDock in [true, false] {
    let name = "Show in Dock \(showInDock ? "on" : "off")"
    let app = openAtLogin(showInDock: showInDock)
    let ax = AXUIElementCreateApplication(app.processIdentifier)
    wait(5)
    check(app.activationPolicy == (showInDock ? .regular : .accessory), "\(name): in the Dock only when it should be")

    for (round, button) in [("first time", "Open ElBee Stats"), ("again after closing", "Open ElBee Stats"), ("Settings", "Settings")] {
        NSWorkspace.shared.open(URL(filePath: "/System/Library/CoreServices/Finder.app"))
        wait(2)
        guard menus() == "com.apple.finder" else { print("NOTE  Finder's menus should be showing, not \(menus())"); continue }

        guard let extras = value(ax, kAXExtrasMenuBarAttribute), let icon = children(extras as! AXUIElement).first, click(icon)
        else { check(false, "\(name), \(round): the menu bar icon is there to click"); break }
        wait(1.5)
        // One click each time: a panel closed badly leaves the icon needing two.
        check(panelIsOpen(app), "\(name), \(round): one click on the icon opens its panel")
        guard let target = find(ax, where: { isButton($0, named: button) }), click(target)
        else { check(false, "\(name), \(round): \(button) is there to click"); break }
        wait(2.5)
        check(!panelIsOpen(app), "\(name), \(round): the panel closes")
        picture("\(showInDock ? "dock" : "nodock")-\(round.prefix(5))-opened")
        check(menus() == id, "\(name), \(round): its menus show after opening it (showing: \(menus()))")

        // What someone would try next: clicking the window.
        let window = (value(ax, kAXWindowsAttribute) as? [AXUIElement])?.first { value($0, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole }
        guard let window else { check(false, "\(name), \(round): its window is open"); break }
        _ = click(window)
        wait(1)
        check(menus() == id, "\(name), \(round): its menus show after clicking the window (showing: \(menus()))")

        if let close = value(window, kAXCloseButtonAttribute) { AXUIElementPerformAction(close as! AXUIElement, kAXPressAction as CFString) }
        wait(1.5)
        check(app.activationPolicy == (showInDock ? .regular : .accessory), "\(name), \(round): in the Dock only when it should be, once closed")
    }
    app.terminate()
    let limit = Date(timeIntervalSinceNow: 10)
    while !app.isTerminated, Date() < limit { wait(0.05) }
    if !app.isTerminated { app.forceTerminate(); wait(1) }
}

exit(failed ? 1 : 0)
