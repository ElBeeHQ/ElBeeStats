import Foundation
import Testing

/// A Debug build (the test host included) must never share the release's bundle identifier. It's signed with the
/// development team, the release ad hoc, and macOS hands an app's container to whichever signature opened it last, so
/// one test run used to lock a running release out of its own container: it couldn't save settings or download an
/// update ("An error occurred while downloading the update").
@Suite("Bundle identifier")
struct BundleIdentifierTests {
    @Test("Debug builds have their own bundle identifier")
    func debugBuildsAreSeparate() {
        #if DEBUG
        let id = Bundle.main.bundleIdentifier ?? ""
        #expect(id == "io.github.elbeehq.ElBeeStats.debug")
        #endif
    }
}
