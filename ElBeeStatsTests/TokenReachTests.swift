import Foundation
import Testing
@testable import ElBee_Stats

/// Answers like GitHub does for a public repository that a fine-grained token isn't set up for:
/// 404 when the token is sent, 401 (stargazer dates need a token) when it isn't.
nonisolated private final class UnreachableRepoProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let withToken = request.value(forHTTPHeaderField: "Authorization") != nil
        let status = withToken ? 404 : 401
        let body = withToken ? #"{"message":"Not Found"}"# : #"{"message":"Requires authentication"}"#
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1",
                                       headerFields: ["X-RateLimit-Limit": "5000", "X-RateLimit-Remaining": "4999"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@Suite("Token can't reach a repository", .serialized)
struct TokenReachTests {
    private func makeClient(token: String?) -> GitHubAPIClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [UnreachableRepoProtocol.self]
        return GitHubAPIClient(rateLimit: RateLimitStatus(), token: token, session: URLSession(configuration: config))
    }

    @Test func notFoundWithATokenSaysTheTokenWasSent() async {
        let client = makeClient(token: "github_pat_made_up_for_tests")
        await #expect {
            _ = try await client.stargazerDates(owner: "example-org", name: "seam", page: 1)
        } throws: { error in
            guard case GitHubAPIError.notFound(_, let sentToken) = error else { return false }
            return sentToken
        }
    }

    @Test func publicRepositoryExplainsTheTokenCantReachIt() {
        let error = GitHubAPIError.notFound("/repos/example-org/seam/stargazers", sentToken: true)
        let explained = GitHubAPIError.explaining(error, repository: "example-org/seam", isPublic: true)
        guard case GitHubAPIError.tokenCannotReach(let repository) = explained else {
            Issue.record("Expected tokenCannotReach, got \(explained)")
            return
        }
        #expect(repository == "example-org/seam")
        let text = explained.localizedDescription
        #expect(text.contains("example-org/seam"))
        #expect(text.contains("All repositories"))
        #expect(!text.contains("may be private"))
    }

    @Test func unknownRepositoryKeepsTheGenericText() {
        let error = GitHubAPIError.notFound("/repos/example-org/nope/stargazers", sentToken: true)
        let explained = GitHubAPIError.explaining(error, repository: "example-org/nope", isPublic: false)
        #expect(explained.localizedDescription.contains("the name may be wrong"))
    }

    @Test func notFoundWithoutATokenIsLeftAlone() {
        // Without a token a public repository answers 200 or 401, so a 404 really is "not found or private".
        let error = GitHubAPIError.notFound("/repos/example-org/seam", sentToken: false)
        let explained = GitHubAPIError.explaining(error, repository: "example-org/seam", isPublic: true)
        guard case GitHubAPIError.notFound = explained else { Issue.record("Changed: \(explained)"); return }
    }

    @Test func withoutATokenStargazersStillNeedOne() async {
        let client = makeClient(token: nil)
        await #expect(throws: GitHubAPIError.self) {
            _ = try await client.stargazerDates(owner: "example-org", name: "seam", page: 1)
        }
    }
}
