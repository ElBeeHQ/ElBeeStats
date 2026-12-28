import Foundation

/// Following GitHub's `Link: rel="next"` pagination, shared by the app and the widget.
nonisolated enum GitHubPaging {
    /// The only host a next-page link may point at. Requests carry the Personal Access Token, so a link anywhere
    /// else is never followed.
    static let apiHost = "api.github.com"

    /// A next-page link that isn't an HTTPS address on api.github.com. The list can't be finished, and a partial
    /// list must never be taken as the whole one (a refresh removes releases it doesn't see).
    struct RejectedLink: Error, Equatable {
        let link: String
    }

    /// Parses `<https://…?page=2>; rel="next", <…>; rel="last"`. Returns nil when there's no next page, and
    /// throws `RejectedLink` when there is one that isn't an HTTPS address on api.github.com.
    static func nextPage(from linkHeader: String?) throws -> URL? {
        guard let linkHeader else { return nil }
        for part in linkHeader.split(separator: ",") {
            let sections = part.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
            guard sections.count >= 2, sections.dropFirst().contains(where: { $0 == "rel=\"next\"" }) else { continue }
            let raw = sections[0].trimmingCharacters(in: CharacterSet(charactersIn: "<>"))
            guard let url = URL(string: raw), url.scheme?.lowercased() == "https",
                  url.host()?.lowercased() == apiHost, url.port == nil || url.port == 443 else { throw RejectedLink(link: raw) }
            return url
        }
        return nil
    }
}
