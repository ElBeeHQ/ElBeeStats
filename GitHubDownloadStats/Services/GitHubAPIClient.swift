import Foundation
import Observation

enum GitHubAPIError: LocalizedError {
    case invalidResponse
    case unauthorized
    /// GitHub answered 401 to a request sent without a token: the endpoint needs one.
    case tokenRequired
    /// `sentToken`: the request carried the Personal Access Token.
    case notFound(String, sentToken: Bool = false)
    /// GitHub answered 404 with the token for a repository the app knows is public: a fine-grained token
    /// that isn't set up for it (GitHub hides those instead of refusing). See `explaining(_:repository:isPublic:)`.
    case tokenCannotReach(repository: String)
    case forbidden(String)
    case rateLimited(reset: Date?)
    case http(status: Int, message: String)
    /// A list ran past `GitHubAPIClient.maxPages` pages.
    case tooManyPages(Int)
    /// GitHub's next-page link pointed somewhere other than https://api.github.com, so it wasn't followed.
    case unexpectedNextPage(String)

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "GitHub returned an unexpected response."
        case .unauthorized:
            return "GitHub rejected the Personal Access Token: it may have expired, been revoked or been copied incompletely. Check it in Settings."
        case .tokenRequired:
            return "GitHub only shares this with a Personal Access Token. Add one in Settings."
        case .notFound(let path, _):
            return "Not found: \(path). The repository may be private (add a token in Settings) or the name may be wrong."
        case .tokenCannotReach(let repository):
            return "Your Personal Access Token can’t reach \(repository). It’s a public repository, but GitHub hides repositories a fine-grained token isn’t set up for. In GitHub’s token settings, add \(repository) under Repository access, or choose All repositories (read-only is enough), then try again."
        case .forbidden(let message):
            return "Access denied: \(message)"
        case .rateLimited(let reset):
            if let reset {
                return "GitHub API rate limit exceeded. Quota resets \(reset.formatted(.relative(presentation: .named)))."
            }
            return "GitHub API rate limit exceeded."
        case .http(let status, let message):
            return "GitHub API error \(status): \(message)"
        case .tooManyPages(let pages):
            return "GitHub’s list ran past \((pages * 100).formatted()) items, so ElBee Stats stopped reading it. The figures from the last refresh are kept."
        case .unexpectedNextPage:
            return "GitHub’s list pointed its next page outside api.github.com, so ElBee Stats didn’t follow it. The figures from the last refresh are kept."
        }
    }

    /// A clearer error for `repository` when the app knows more than GitHub said: a 404 to a request with the
    /// token, for a repository known to be public, means the token can't reach it, not that it's missing.
    static func explaining(_ error: Error, repository: String, isPublic: Bool) -> Error {
        if case GitHubAPIError.notFound(_, sentToken: true) = error, isPublic {
            return GitHubAPIError.tokenCannotReach(repository: repository)
        }
        return error
    }
}

/// Live API quota, updated from `X-RateLimit-*` headers on every response.
@Observable
final class RateLimitStatus {
    var limit: Int?
    var remaining: Int?
    var used: Int?
    var reset: Date?
    var updatedAt: Date?
    var isAuthenticated = false
    /// GitHub answered 401 to the stored token. Requests then go out without it (public access only)
    /// until a different token is saved.
    var tokenRejected = false

    /// The share of the hourly limit that's left, 0 to 1; nil when it isn't known, or belongs to an hour that's over.
    func fraction(now: Date = .now) -> Double? {
        guard let limit, limit > 0, let remaining else { return nil }
        if let reset, reset <= now { return nil }
        return Double(remaining) / Double(limit)
    }

    /// "4 GitHub requests left until 14:05", only when less than a tenth is left.
    func lowText(now: Date = .now) -> String? {
        guard let fraction = fraction(now: now), fraction < 0.1, let remaining else { return nil }
        let until = reset.map { " until \($0.formatted(date: .omitted, time: .shortened))" } ?? ""
        return remaining == 0 ? "No GitHub requests left\(until)" : "\(remaining.formatted()) GitHub request\(remaining == 1 ? "" : "s") left\(until)"
    }

    func update(from response: HTTPURLResponse, authenticated: Bool) {
        func int(_ key: String) -> Int? { response.value(forHTTPHeaderField: key).flatMap { Int($0) } }
        // Only track the "core" bucket; search/graphql have separate quotas.
        if let resource = response.value(forHTTPHeaderField: "X-RateLimit-Resource"), resource != "core" { return }
        guard let newLimit = int("X-RateLimit-Limit") else { return }
        limit = newLimit
        remaining = int("X-RateLimit-Remaining")
        used = int("X-RateLimit-Used")
        if let r = int("X-RateLimit-Reset") { reset = Date(timeIntervalSince1970: TimeInterval(r)) }
        updatedAt = .now
        isAuthenticated = authenticated
    }

    func update(from core: GHRateLimitResponse.Resource, authenticated: Bool) {
        limit = core.limit
        remaining = core.remaining
        used = core.used
        reset = Date(timeIntervalSince1970: TimeInterval(core.reset))
        updatedAt = .now
        isAuthenticated = authenticated
    }
}

/// Thin async client for the GitHub REST API.
final class GitHubAPIClient {
    private let session: URLSession
    private let rateLimit: RateLimitStatus
    private let baseURL = URL(string: "https://api.github.com")!
    var token: String? {
        didSet {
            guard token != oldValue else { return }
            rateLimit.tokenRejected = false
            conditionalCache.removeAll()
        }
    }
    /// Answers kept for `If-None-Match` (see `ConditionalCache`).
    private var conditionalCache = ConditionalCache()

    /// True while a token is stored and GitHub hasn't rejected it.
    var isAuthenticated: Bool { !(token ?? "").isEmpty && !rateLimit.tokenRejected }

    init(rateLimit: RateLimitStatus, token: String?, session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.default
            config.requestCachePolicy = .reloadIgnoringLocalCacheData
            config.timeoutIntervalForRequest = 30
            self.session = URLSession(configuration: config)
        }
        self.rateLimit = rateLimit
        self.token = token
    }

    // MARK: Endpoints

    func repository(owner: String, name: String) async throws -> GHRepository {
        let (data, _) = try await send(endpoint("repos", owner, name))
        return try JSONDecoder.github.decode(GHRepository.self, from: data)
    }

    /// All releases, following `Link: rel="next"` pagination.
    func releases(owner: String, name: String) async throws -> [GHRelease] {
        try await paginated(endpoint("repos", owner, name, "releases", query: [URLQueryItem(name: "per_page", value: "100")]))
    }

    /// GET /users/{login} — works for users and organizations.
    func account(login: String) async throws -> GHAccount {
        let (data, _) = try await send(endpoint("users", login))
        return try JSONDecoder.github.decode(GHAccount.self, from: data)
    }

    /// Every repository owned by an account. When the login is the token's own user,
    /// `/user/repos` is used so private repositories are included too.
    func ownedRepositories(login: String, isAuthenticatedUser: Bool) async throws -> [GHRepository] {
        let perPage = URLQueryItem(name: "per_page", value: "100")
        if isAuthenticatedUser {
            return try await paginated(endpoint("user", "repos", query: [
                perPage, URLQueryItem(name: "affiliation", value: "owner"), URLQueryItem(name: "visibility", value: "all"),
            ]))
        }
        return try await paginated(endpoint("users", login, "repos", query: [perPage, URLQueryItem(name: "type", value: "owner")]))
    }

    /// Most pages one list may take (100 items each). A list is never cut short, since a refresh removes
    /// releases it doesn't see: past this it fails instead, which also stops a link that loops.
    static let maxPages = 100

    private func paginated<T: Decodable>(_ first: URL) async throws -> [T] {
        var next: URL? = first
        var all: [T] = []
        var pages = 0
        while let url = next {
            pages += 1
            guard pages <= Self.maxPages else { throw GitHubAPIError.tooManyPages(Self.maxPages) }
            let (data, response) = try await send(url)
            all += try JSONDecoder.github.decode([T].self, from: data)
            next = try Self.nextPageURL(from: response.value(forHTTPHeaderField: "Link"))
        }
        return all
    }

    // MARK: History repository (Settings › Data)

    /// Paths of every file under `folder` in the repository's default branch, in one request (Git Trees API,
    /// recursive). GitHub cuts that list short for a very large repository (`truncated`); then `folder` is read
    /// folder by folder instead (Contents API, one request per folder).
    func filePaths(owner: String, name: String, under folder: String) async throws -> [String] {
        struct Tree: Decodable { struct Entry: Decodable { let path: String; let type: String }; let tree: [Entry]; let truncated: Bool? }
        let (data, _) = try await send(endpoint("repos", owner, name, "git", "trees", "HEAD", query: [URLQueryItem(name: "recursive", value: "1")]))
        let tree = try JSONDecoder().decode(Tree.self, from: data)
        guard tree.truncated == true else {
            return tree.tree.filter { $0.type == "blob" && $0.path.hasPrefix(folder + "/") }.map(\.path)
        }
        return try await folderFilePaths(owner: owner, name: name, folder: folder, depth: 4)
    }

    /// Files under `folder`, walking at most `depth` levels of folders (the history Action uses snapshots/YYYY/MM).
    private func folderFilePaths(owner: String, name: String, folder: String, depth: Int) async throws -> [String] {
        struct Entry: Decodable { let path: String; let type: String }
        var url = endpoint("repos", owner, name, "contents")
        for part in folder.split(separator: "/") { url.append(path: String(part)) }
        let entries: [Entry]
        do {
            entries = try JSONDecoder().decode([Entry].self, from: try await send(url).0)
        } catch GitHubAPIError.notFound {
            return [] // No such folder yet.
        }
        var paths = entries.filter { $0.type == "file" }.map(\.path)
        if depth > 1 {
            for sub in entries where sub.type == "dir" {
                paths += try await folderFilePaths(owner: owner, name: name, folder: sub.path, depth: depth - 1)
            }
        }
        return paths
    }

    /// A file's raw contents from the default branch.
    func fileContents(owner: String, name: String, path: String) async throws -> Data {
        var url = endpoint("repos", owner, name, "contents")
        for part in path.split(separator: "/") { url.append(path: String(part)) }
        // Each snapshot file is read once and remembered as read, so there's nothing to keep for a 304.
        return try await send(url, accept: "application/vnd.github.raw+json", conditional: false).0
    }

    /// One page (100) of stargazers with the time each star was given, oldest first. GitHub serves at most 400 pages.
    func stargazerDates(owner: String, name: String, page: Int) async throws -> [Date] {
        let url = endpoint("repos", owner, name, "stargazers",
                           query: [URLQueryItem(name: "per_page", value: "100"), URLQueryItem(name: "page", value: String(page))])
        let (data, _) = try await send(url, accept: "application/vnd.github.star+json")
        return try JSONDecoder.github.decode([GHStargazer].self, from: data).map(\.starredAt)
    }

    func clones(owner: String, name: String) async throws -> GHTrafficClones {
        let (data, _) = try await send(endpoint("repos", owner, name, "traffic", "clones"))
        return try JSONDecoder.github.decode(GHTrafficClones.self, from: data)
    }

    func referrers(owner: String, name: String) async throws -> [GHReferrer] {
        let (data, _) = try await send(endpoint("repos", owner, name, "traffic", "popular", "referrers"))
        return try JSONDecoder.github.decode([GHReferrer].self, from: data)
    }

    func popularPaths(owner: String, name: String) async throws -> [GHPopularPath] {
        let (data, _) = try await send(endpoint("repos", owner, name, "traffic", "popular", "paths"))
        return try JSONDecoder.github.decode([GHPopularPath].self, from: data)
    }

    func views(owner: String, name: String) async throws -> GHTrafficViews {
        let (data, _) = try await send(endpoint("repos", owner, name, "traffic", "views"))
        return try JSONDecoder.github.decode(GHTrafficViews.self, from: data)
    }

    /// `GET /rate_limit` does not count against the quota.
    @discardableResult
    func fetchRateLimit() async throws -> GHRateLimitResponse.Resource {
        let (data, _) = try await send(endpoint("rate_limit"), conditional: false) // always the live figures
        let core = try JSONDecoder.github.decode(GHRateLimitResponse.self, from: data).resources.core
        rateLimit.update(from: core, authenticated: isAuthenticated)
        return core
    }

    func authenticatedUser() async throws -> GHUser {
        let (data, _) = try await send(endpoint("user"))
        return try JSONDecoder.github.decode(GHUser.self, from: data)
    }

    // MARK: Transport

    private func endpoint(_ components: String..., query: [URLQueryItem] = []) -> URL {
        var url = baseURL
        for c in components { url.append(path: c) }
        if !query.isEmpty { url.append(queryItems: query) }
        return url
    }

    /// `conditional`: send `If-None-Match` with the ETag of the last answer, and reuse that answer on `304`.
    private func send(_ url: URL, accept: String = "application/vnd.github+json", conditional: Bool = true) async throws -> (Data, HTTPURLResponse) {
        #if DEMO
        // Demo mode shows made-up data and never talks to GitHub.
        guard !AppEnvironment.isDemo else { throw GitHubAPIError.http(status: 0, message: "Demo mode makes no network requests.") }
        #endif
        var request = URLRequest(url: url)
        request.setValue(accept, forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("ElBeeStats-macOS", forHTTPHeaderField: "User-Agent")
        let sentToken = isAuthenticated
        if sentToken, let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        let cacheKey = ConditionalCache.key(url: url, accept: accept, authenticated: sentToken)
        let cached = conditional ? conditionalCache.entry(for: cacheKey) : nil
        if let cached { request.setValue(cached.etag, forHTTPHeaderField: "If-None-Match") }

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw GitHubAPIError.invalidResponse }
        rateLimit.update(from: http, authenticated: sentToken)

        // Nothing changed since the last answer: reuse it (its headers too, such as the next-page link).
        if http.statusCode == 304, let cached { return (cached.data, cached.response) }

        let message = (try? JSONDecoder().decode(GHErrorMessage.self, from: data))?.message
            ?? HTTPURLResponse.localizedString(forStatusCode: http.statusCode)

        switch http.statusCode {
        case 200..<300:
            if conditional { conditionalCache.store(data, response: http, for: cacheKey) }
            return (data, http)
        case 401:
            // A rejected token would otherwise make every request fail, public ones included.
            // Remember it and carry on without the token.
            guard sentToken else { throw GitHubAPIError.tokenRequired }
            rateLimit.tokenRejected = true
            return try await send(url, accept: accept, conditional: conditional)
        case 403, 429:
            if http.value(forHTTPHeaderField: "X-RateLimit-Remaining") == "0" {
                throw GitHubAPIError.rateLimited(reset: rateLimit.reset)
            }
            throw GitHubAPIError.forbidden(message)
        case 404:
            throw GitHubAPIError.notFound(url.path(), sentToken: sentToken)
        default:
            throw GitHubAPIError.http(status: http.statusCode, message: message)
        }
    }

    /// See `GitHubPaging.nextPage(from:)`: only HTTPS links on api.github.com are followed; another link throws
    /// `GitHubAPIError.unexpectedNextPage`.
    nonisolated static func nextPageURL(from linkHeader: String?) throws -> URL? {
        do { return try GitHubPaging.nextPage(from: linkHeader) } catch let rejected as GitHubPaging.RejectedLink {
            throw GitHubAPIError.unexpectedNextPage(rejected.link)
        }
    }
}
