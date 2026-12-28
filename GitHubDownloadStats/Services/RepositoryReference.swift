import Foundation

/// Parses `owner/repo`, `https://github.com/owner/repo[/…]`, `github.com/owner/repo`, or `git@github.com:owner/repo.git`.
nonisolated struct RepositoryReference: Equatable, Sendable {
    let owner: String
    let name: String

    var fullName: String { "\(owner)/\(name)" }

    init?(_ input: String) {
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }

        if s.hasPrefix("git@github.com:") {
            s = String(s.dropFirst("git@github.com:".count))
        } else if s.contains("github.com") {
            if !s.contains("://") { s = "https://" + s }
            guard let url = URL(string: s), let host = url.host(),
                  host == "github.com" || host == "www.github.com" else { return nil }
            s = url.path()
        }

        let parts = s.split(separator: "/").map(String.init)
        guard parts.count >= 2 else { return nil }
        var repo = parts[1]
        if repo.hasSuffix(".git") { repo.removeLast(4) }

        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        func valid(_ v: String) -> Bool {
            !v.isEmpty && v.unicodeScalars.allSatisfy { allowed.contains($0) && $0.isASCII }
        }
        guard valid(parts[0]), valid(repo) else { return nil }
        owner = parts[0]
        name = repo
    }
}

/// Parses a bare GitHub username/organization: `octocat`, `@octocat`, or `https://github.com/octocat`.
nonisolated struct AccountReference: Equatable, Sendable {
    let login: String

    init?(_ input: String) {
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("@") { s.removeFirst() }
        if s.contains("github.com") {
            if !s.contains("://") { s = "https://" + s }
            guard let url = URL(string: s), let host = url.host(),
                  host == "github.com" || host == "www.github.com" else { return nil }
            s = url.path()
        }
        let parts = s.split(separator: "/")
        guard parts.count == 1, let candidate = parts.first.map(String.init) else { return nil }

        // GitHub logins: 1–39 alphanumerics or single hyphens, not starting/ending with a hyphen.
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-")
        guard (1...39).contains(candidate.count),
              candidate.unicodeScalars.allSatisfy({ allowed.contains($0) }),
              !candidate.hasPrefix("-"), !candidate.hasSuffix("-") else { return nil }
        login = candidate
    }
}

/// What the user typed in the Add sheet.
nonisolated enum TrackingInput: Equatable, Sendable {
    case repository(RepositoryReference)
    case account(AccountReference)

    init?(_ input: String) {
        if let repo = RepositoryReference(input) { self = .repository(repo) }
        else if let account = AccountReference(input) { self = .account(account) }
        else { return nil }
    }
}
