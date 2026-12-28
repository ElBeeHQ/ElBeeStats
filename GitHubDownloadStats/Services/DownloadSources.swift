import Foundation

/// What a source reported: installs per rolling window ("30d", "90d", "365d") and where the package downloads from.
nonisolated struct SourceReading: Sendable, Equatable {
    var counts: [String: Int]
    var downloadURL: String?
}

nonisolated enum SourceError: LocalizedError {
    case notFound(kind: LinkedSourceKind, name: String)
    case invalidName(String)
    case noCounts(name: String)
    case http(status: Int)
    case unreadable

    var errorDescription: String? {
        switch self {
        case .notFound(let kind, let name):
            return "No \(kind.title) called \(name)"
        case .invalidName(let name):
            return "“\(name)” isn’t a valid Homebrew name. Use letters, numbers and dashes, like my-app."
        case .noCounts(let name):
            return "Homebrew has no install counts for \(name)."
        case .http(let status):
            return "Homebrew’s website answered with an error (\(status)). Try again later."
        case .unreadable:
            return "Homebrew’s website sent something ElBee Stats couldn’t read."
        }
    }
}

/// A place that can say how many times a package was installed. Implemented once per service.
nonisolated protocol DownloadSource: Sendable {
    var kind: LinkedSourceKind { get }
    func fetch(name: String) async throws -> SourceReading
}

/// Homebrew's public install analytics (formulae.brew.sh): no account or token.
nonisolated struct HomebrewSource: DownloadSource {
    let kind: LinkedSourceKind
    private let session: URLSession

    init(kind: LinkedSourceKind, session: URLSession = .shared) {
        self.kind = kind
        self.session = session
    }

    func fetch(name rawName: String) async throws -> SourceReading {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard Self.isValid(name),
              let url = URL(string: "https://formulae.brew.sh/api/\(kind == .homebrewCask ? "cask" : "formula")/\(name).json")
        else { throw SourceError.invalidName(rawName) }

        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 20
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw SourceError.unreadable }
        switch http.statusCode {
        case 200..<300: return try Self.reading(from: data, kind: kind, name: name)
        case 404: throw SourceError.notFound(kind: kind, name: name)
        default: throw SourceError.http(status: http.statusCode)
        }
    }

    /// Homebrew names are lower case letters, digits and `- _ . @ +`.
    static func isValid(_ name: String) -> Bool {
        !name.isEmpty && name.count <= 100 && !name.hasPrefix(".")
            && name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "-_.@+".contains($0)) }
    }

    /// Reads one cask or formula's JSON. Only the install count under the package's own name counts: formulae also list
    /// variants such as "wget --HEAD", and "install_on_request" is a different measure.
    static func reading(from data: Data, kind: LinkedSourceKind, name: String) throws -> SourceReading {
        guard let payload = try? JSONDecoder().decode(Payload.self, from: data) else { throw SourceError.unreadable }
        guard let install = payload.analytics?.install else { throw SourceError.noCounts(name: name) }
        var counts: [String: Int] = [:]
        for window in SourceWindow.allCases {
            counts[window.key] = install[window.key]?[name] ?? 0
        }
        let url = kind == .homebrewCask ? payload.url : payload.urls?.stable?.url
        return SourceReading(counts: counts, downloadURL: url)
    }

    private struct Payload: Decodable {
        let url: String?
        let urls: Urls?
        let analytics: Analytics?

        struct Urls: Decodable { let stable: Stable? }
        struct Stable: Decodable { let url: String? }
        struct Analytics: Decodable { let install: [String: [String: Int]]? }
    }
}
