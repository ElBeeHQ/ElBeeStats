import Foundation
import Testing
@testable import ElBee_Stats

@Suite("Input parsing")
struct ParsingTests {
    @Test(arguments: [
        "octocat/hello-world",
        "https://github.com/octocat/hello-world",
        "https://github.com/octocat/hello-world/releases/tag/v1.0",
        "github.com/octocat/hello-world",
        "www.github.com/octocat/hello-world",
        "git@github.com:octocat/hello-world.git",
        "  octocat/hello-world.git  ",
    ])
    func repositoryReferenceParses(_ input: String) throws {
        let ref = try #require(RepositoryReference(input))
        #expect(ref.owner == "octocat")
        #expect(ref.name == "hello-world")
        #expect(ref.fullName == "octocat/hello-world")
    }

    @Test(arguments: ["", "octocat", "https://gitlab.com/octocat/hello-world", "octo cat/repo", "owner/rëpo"])
    func repositoryReferenceRejects(_ input: String) {
        #expect(RepositoryReference(input) == nil)
    }

    @Test(arguments: ["octocat", "@octocat", "https://github.com/octocat", "github.com/octocat/"])
    func accountReferenceParses(_ input: String) {
        #expect(AccountReference(input)?.login == "octocat")
    }

    @Test(arguments: ["-octocat", "octocat-", "octo_cat", String(repeating: "a", count: 40), ""])
    func accountReferenceRejects(_ input: String) {
        #expect(AccountReference(input) == nil)
    }

    @Test func trackingInputPrefersRepository() {
        #expect(TrackingInput("apple/swift") == .repository(RepositoryReference("apple/swift")!))
        #expect(TrackingInput("apple") == .account(AccountReference("apple")!))
        #expect(TrackingInput("not a thing!") == nil)
    }

    @Test func linkHeaderNextPage() throws {
        let header = #"<https://api.github.com/repositories/1/releases?page=2>; rel="next", <https://api.github.com/repositories/1/releases?page=5>; rel="last""#
        #expect(try GitHubAPIClient.nextPageURL(from: header)?.absoluteString == "https://api.github.com/repositories/1/releases?page=2")
        #expect(try GitHubAPIClient.nextPageURL(from: #"<https://x/?page=1>; rel="prev""#) == nil)
        #expect(try GitHubAPIClient.nextPageURL(from: nil) == nil)
    }
}

struct DockIconTests {
    @Test(arguments: [
        (true, true, false),   // both on: Dock icon shows
        (false, true, true),   // Dock off, menu bar on: menu bar only
        (true, false, false),  // menu bar off: Dock icon shows
        (false, false, false), // both off would leave no way in: Dock icon shows
    ])
    func dockIconHidesOnlyWithMenuBar(showInDock: Bool, showInMenuBar: Bool, hidden: Bool) {
        #expect(DockIcon.shouldHide(showInDock: showInDock, showInMenuBar: showInMenuBar, hasOpenWindow: false) == hidden)
        // An open window needs the app's menus, which macOS gives only to apps in the Dock.
        #expect(!DockIcon.shouldHide(showInDock: showInDock, showInMenuBar: showInMenuBar, hasOpenWindow: true))
    }
}
