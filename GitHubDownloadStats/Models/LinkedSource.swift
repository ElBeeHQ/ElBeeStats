import Foundation
import SwiftData

/// Where else people get a repository's software, beyond GitHub's release downloads. Only Homebrew for now;
/// npm, PyPI and Docker Hub can be added as further kinds.
nonisolated enum LinkedSourceKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case homebrewCask
    case homebrewFormula

    var id: String { rawValue }

    var title: String {
        switch self {
        case .homebrewCask: "Homebrew cask"
        case .homebrewFormula: "Homebrew formula"
        }
    }

    /// "Homebrew", for rows and notes.
    var serviceName: String { "Homebrew" }
}

/// A place, besides GitHub, that a tracked repository's installs are counted: its last-fetched figures.
/// The figures are rolling windows (the last 30, 90 and 365 days), never lifetime totals.
@Model
final class LinkedSource {
    var kindRaw: String
    /// The cask token or formula name.
    var name: String
    var addedAt: Date
    var lastFetchedAt: Date?
    var lastError: String?
    /// JSON `[String: Int]` keyed "30d", "90d" and "365d".
    var countsData: Data?
    /// Where the package downloads from, used to tell whether GitHub already counts its installs.
    var downloadURL: String?

    var repository: TrackedRepository?

    init(kind: LinkedSourceKind, name: String) {
        self.kindRaw = kind.rawValue
        self.name = name
        self.addedAt = .now
    }

    var kind: LinkedSourceKind {
        get { LinkedSourceKind(rawValue: kindRaw) ?? .homebrewCask }
        set { kindRaw = newValue.rawValue }
    }

    var counts: [String: Int] {
        get { countsData.flatMap { try? JSONDecoder().decode([String: Int].self, from: $0) } ?? [:] }
        set { countsData = try? JSONEncoder().encode(newValue) }
    }

    /// "Homebrew (media-player)".
    var displayTitle: String { "\(kind.serviceName) (\(name))" }

    /// Whether GitHub's own download count already includes these installs.
    var isIncludedInGitHub: Bool {
        guard let repository else { return false }
        return ElBee_Stats.isIncludedInGitHub(downloadURL: downloadURL, repositoryFullName: repository.fullName)
    }
}
