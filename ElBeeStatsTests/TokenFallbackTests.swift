import Foundation
import Testing
@testable import ElBee_Stats

/// Answers like GitHub does for a rejected token: 401 when an Authorization header is sent,
/// the public data otherwise.
nonisolated private final class RejectedTokenProtocol: URLProtocol {
    nonisolated(unsafe) static var requests: [URLRequest] = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.requests.append(request)
        // GET /user is only for a signed-in user, so it's 401 either way.
        let authorised = request.value(forHTTPHeaderField: "Authorization") != nil || request.url?.path() == "/user"
        let status = authorised ? 401 : 200
        let body = authorised
            ? #"{"message":"Bad credentials"}"#
            : #"{"login":"octocat","name":"The Octocat","avatar_url":null,"html_url":"https://github.com/octocat","type":"User","public_repos":8}"#
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1",
                                       headerFields: ["X-RateLimit-Limit": authorised ? "5000" : "60",
                                                      "X-RateLimit-Remaining": authorised ? "4999" : "59"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@Suite(.serialized)
struct TokenFallbackTests {
    private func makeClient(token: String?) -> (GitHubAPIClient, RateLimitStatus) {
        RejectedTokenProtocol.requests = []
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [RejectedTokenProtocol.self]
        let status = RateLimitStatus()
        return (GitHubAPIClient(rateLimit: status, token: token, session: URLSession(configuration: config)), status)
    }

    @Test func rejectedTokenFallsBackToPublicAccess() async throws {
        let (client, status) = makeClient(token: "github_pat_expired")
        #expect(client.isAuthenticated)

        // Following an account looks the login up first; this used to fail with the 401.
        let account = try await client.account(login: "octocat")
        #expect(account.login == "octocat")
        #expect(status.tokenRejected)
        #expect(!client.isAuthenticated)
        #expect(status.isAuthenticated == false)

        // Later requests skip the rejected token instead of trying it again.
        _ = try await client.account(login: "octocat")
        let authorised = RejectedTokenProtocol.requests.filter { $0.value(forHTTPHeaderField: "Authorization") != nil }
        #expect(authorised.count == 1)
        #expect(RejectedTokenProtocol.requests.count == 3)
    }

    @Test func newTokenIsTriedAgain() async throws {
        let (client, status) = makeClient(token: "github_pat_expired")
        _ = try await client.account(login: "octocat")
        #expect(status.tokenRejected)

        client.token = "github_pat_new"
        #expect(!status.tokenRejected)
        #expect(client.isAuthenticated)
    }

    @Test func tokenOnlyEndpointStillReportsRejection() async throws {
        // GET /user needs a token; without one GitHub answers 401 again, which must surface as an error.
        let (client, _) = makeClient(token: "github_pat_expired")
        await #expect(throws: GitHubAPIError.self) { _ = try await client.authenticatedUser() }
    }
}
