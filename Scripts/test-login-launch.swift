// Checks that ElBee Stats starts without its window at login, without logging out. It opens a built app with the same
// "open application" event macOS sends a login item, watches the screen for its main window, opens the app again as a
// click on its icon would, then starts it normally. It quits only the copies it opened.
//
//   swift Scripts/test-login-launch.swift "/path/to/ElBee Stats.app"
//
// Quit ElBee Stats first. "Show in menu bar" must be on, as it is by default.
import AppKit
import CoreServices

func stop(_ message: String) -> Never { print("FAIL  \(message)"); exit(1) }

guard CommandLine.arguments.count == 2, let bundle = Bundle(path: CommandLine.arguments[1]), let id = bundle.bundleIdentifier
else { stop("Give the path of the built app.") }
let appURL = bundle.bundleURL
guard NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty else { stop("ElBee Stats is running. Quit it, then try again.") }

func wait(_ seconds: Double) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }

/// The app's main window is the only one this wide. Reading window sizes needs no screen recording permission.
func mainWindowIsOnScreen(_ pid: pid_t) -> Bool {
    let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    return windows.contains { window in
        guard window[kCGWindowOwnerPID as String] as? pid_t == pid, window[kCGWindowLayer as String] as? Int == 0,
              let bounds = window[kCGWindowBounds as String] as? [String: Any], let width = bounds["Width"] as? Double else { return false }
        return width >= 900
    }
}

final class Box: @unchecked Sendable { var app: NSRunningApplication?; var error: Error?; var done = false }

func open(atLogin: Bool) -> NSRunningApplication {
    let configuration = NSWorkspace.OpenConfiguration()
    if atLogin {
        let event = NSAppleEventDescriptor(eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEOpenApplication), targetDescriptor: nil,
                                           returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        event.setParam(NSAppleEventDescriptor(enumCode: OSType(keyAELaunchedAsLogInItem)), forKeyword: AEKeyword(keyAEPropData))
        configuration.appleEvent = event
    }
    let box = Box()
    NSWorkspace.shared.openApplication(at: appURL, configuration: configuration) { app, error in
        DispatchQueue.main.async { box.app = app; box.error = error; box.done = true }
    }
    let limit = Date(timeIntervalSinceNow: 30)
    while !box.done, Date() < limit { wait(0.01) }
    guard let app = box.app else { stop("The app didn't open: \(box.error?.localizedDescription ?? "timed out")") }
    return app
}

/// How long the main window was on screen during the given time, in seconds.
func timeOnScreen(_ app: NSRunningApplication, during seconds: Double) -> Double {
    let end = Date(timeIntervalSinceNow: seconds)
    var last = Date(), total = 0.0
    while Date() < end {
        wait(0.01)
        let now = Date()
        if mainWindowIsOnScreen(app.processIdentifier) { total += now.timeIntervalSince(last) }
        last = now
    }
    return total
}

func quit(_ app: NSRunningApplication) {
    app.terminate()
    let limit = Date(timeIntervalSinceNow: 10)
    while !app.isTerminated, Date() < limit { wait(0.05) }
    if !app.isTerminated { app.forceTerminate(); wait(1) }
}

var failed = false
func check(_ passed: Bool, _ message: String) { print("\(passed ? "PASS" : "FAIL")  \(message)"); if !passed { failed = true } }

let login = open(atLogin: true)
let seen = timeOnScreen(login, during: 8)
check(!login.isTerminated, "Opened at login: the app keeps running")
check(!mainWindowIsOnScreen(login.processIdentifier), "Opened at login: no window")
check(seen == 0, seen == 0 ? "Opened at login: the window never flashed up" : String(format: "Opened at login: the window showed for %.2f seconds", seen))
_ = open(atLogin: false)
wait(4)
check(mainWindowIsOnScreen(login.processIdentifier), "Opened again while running: the window shows")
quit(login)

let normal = open(atLogin: false)
wait(6)
check(mainWindowIsOnScreen(normal.processIdentifier), "Opened normally: the window shows")
quit(normal)
exit(failed ? 1 : 0)
