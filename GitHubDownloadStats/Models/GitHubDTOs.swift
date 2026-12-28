import Foundation

// MARK: - Wire types decoded from the GitHub REST API (v2022-11-28)
// Decoded with `.convertFromSnakeCase` and ISO-8601 dates.

nonisolated struct GHUser: Codable, Sendable, Hashable {
    let login: String
    let avatarUrl: String?
    let htmlUrl: String?
}

nonisolated struct GHLicense: Codable, Sendable, Hashable {
    let key: String?
    let name: String?
    let spdxId: String?
}

nonisolated struct GHRepository: Codable, Sendable {
    let id: Int
    let name: String
    let fullName: String
    let owner: GHUser
    let description: String?
    let htmlUrl: String
    let stargazersCount: Int
    let forksCount: Int
    let watchersCount: Int
    let subscribersCount: Int?
    let openIssuesCount: Int
    let defaultBranch: String?
    let pushedAt: Date?
    let license: GHLicense?
    let visibility: String?
    let fork: Bool?
    let archived: Bool?
}

/// A user or organization (GET /users/{login}).
/// A stargazer with the `application/vnd.github.star+json` media type.
nonisolated struct GHStargazer: Codable, Sendable {
    let starredAt: Date
}

nonisolated struct GHAccount: Codable, Sendable {
    let login: String
    let name: String?
    let avatarUrl: String?
    let htmlUrl: String?
    let type: String
    let publicRepos: Int?
}

nonisolated struct GHAsset: Codable, Sendable {
    let id: Int
    let name: String
    let label: String?
    let downloadCount: Int
    let size: Int
    let contentType: String
    let state: String
    let createdAt: Date
    let updatedAt: Date
    let browserDownloadUrl: String
    let digest: String?
    let uploader: GHUser?
}

nonisolated struct GHRelease: Codable, Sendable {
    let id: Int
    let tagName: String
    let name: String?
    let targetCommitish: String
    let publishedAt: Date?
    let createdAt: Date
    let prerelease: Bool
    let draft: Bool
    let author: GHUser?
    let htmlUrl: String
    let body: String?
    let assets: [GHAsset]
    let reactions: GHReactions?
}

/// Release reactions. Keys are matched after `.convertFromSnakeCase`, so `total_count` → `totalCount`.
nonisolated struct GHReactions: Codable, Sendable, Hashable {
    let totalCount: Int
    let plusOne: Int
    let minusOne: Int
    let laugh: Int
    let hooray: Int
    let confused: Int
    let heart: Int
    let rocket: Int
    let eyes: Int

    enum CodingKeys: String, CodingKey {
        case totalCount, plusOne = "+1", minusOne = "-1", laugh, hooray, confused, heart, rocket, eyes
    }

    /// Non-zero reactions as (emoji, count), in GitHub's display order.
    var summary: [(emoji: String, count: Int)] {
        [("👍", plusOne), ("👎", minusOne), ("😄", laugh), ("🎉", hooray), ("😕", confused),
         ("❤️", heart), ("🚀", rocket), ("👀", eyes)].filter { $0.1 > 0 }
    }
}

/// GET /repos/{owner}/{repo}/traffic/popular/referrers (top 10, last 14 days).
nonisolated struct GHReferrer: Codable, Sendable, Hashable, Identifiable {
    let referrer: String
    let count: Int
    let uniques: Int
    var id: String { referrer }
}

/// GET /repos/{owner}/{repo}/traffic/popular/paths (top 10, last 14 days).
nonisolated struct GHPopularPath: Codable, Sendable, Hashable, Identifiable {
    let path: String
    let title: String
    let count: Int
    let uniques: Int
    var id: String { path }
}

nonisolated struct GHTrafficPoint: Codable, Sendable {
    let timestamp: Date
    let count: Int
    let uniques: Int
}

nonisolated struct GHTrafficClones: Codable, Sendable {
    let count: Int
    let uniques: Int
    let clones: [GHTrafficPoint]
}

nonisolated struct GHTrafficViews: Codable, Sendable {
    let count: Int
    let uniques: Int
    let views: [GHTrafficPoint]
}

nonisolated struct GHRateLimitResponse: Codable, Sendable {
    nonisolated struct Resource: Codable, Sendable {
        let limit: Int
        let remaining: Int
        let reset: Int
        let used: Int?
    }
    nonisolated struct Resources: Codable, Sendable {
        let core: Resource
    }
    let resources: Resources
}

nonisolated struct GHErrorMessage: Codable, Sendable {
    let message: String
}

// MARK: - Locally stored traffic series (merged across refreshes)

nonisolated struct TrafficPoint: Codable, Sendable, Hashable, Identifiable {
    var timestamp: Date
    var count: Int
    var uniques: Int
    var id: Date { timestamp }
}

nonisolated struct TrafficSeries: Codable, Sendable {
    /// 14-day totals as reported by GitHub on the most recent refresh.
    var count: Int
    var uniques: Int
    /// Daily points, accumulated across refreshes (so history can exceed 14 days).
    var points: [TrafficPoint]

    func merging(_ newer: TrafficSeries) -> TrafficSeries {
        var byDay: [Date: TrafficPoint] = [:]
        for p in points { byDay[p.timestamp] = p }
        for p in newer.points { byDay[p.timestamp] = p }
        return TrafficSeries(count: newer.count, uniques: newer.uniques,
                             points: byDay.values.sorted { $0.timestamp < $1.timestamp })
    }
}

nonisolated enum TrafficStatus: String, Codable, Sendable {
    case available
    case unauthenticated
    case forbidden
    case error
}
