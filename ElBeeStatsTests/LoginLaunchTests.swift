import AppKit
import CoreServices
import Testing
@testable import ElBee_Stats

struct LoginLaunchTests {
    @Test(arguments: [
        (true, true, true),    // opened at login, in the menu bar: no window
        (true, false, false),  // no menu bar icon: the window is the way in
        (false, true, false),  // opened by the person: window shows
        (false, false, false),
    ])
    func windowHidesOnlyAtLoginWithMenuBar(openedAtLogin: Bool, showInMenuBar: Bool, hidden: Bool) {
        #expect(LoginLaunch.shouldHideMainWindow(openedAtLogin: openedAtLogin, showInMenuBar: showInMenuBar) == hidden)
    }

    @Test func recognisesTheLoginItemEvent() {
        #expect(LoginLaunch.isLoginItemEvent(event(kAEOpenApplication, launchedAs: OSType(keyAELaunchedAsLogInItem))))
        #expect(!LoginLaunch.isLoginItemEvent(event(kAEOpenApplication, launchedAs: nil)))
        #expect(!LoginLaunch.isLoginItemEvent(event(kAEOpenApplication, launchedAs: OSType(keyAELaunchedAsServiceItem))))
        #expect(!LoginLaunch.isLoginItemEvent(event(kAEReopenApplication, launchedAs: OSType(keyAELaunchedAsLogInItem))))
        #expect(!LoginLaunch.isLoginItemEvent(nil))
    }

    private func event(_ id: some BinaryInteger, launchedAs code: OSType?) -> NSAppleEventDescriptor {
        let event = NSAppleEventDescriptor(eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(id), targetDescriptor: nil,
                                           returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        if let code { event.setParam(NSAppleEventDescriptor(enumCode: code), forKeyword: AEKeyword(keyAEPropData)) }
        return event
    }
}
