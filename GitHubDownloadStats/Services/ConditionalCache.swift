import Foundation

/// The last answer to each GET that carried an `ETag`, so the next request can send `If-None-Match`. GitHub answers
/// `304 Not Modified` when nothing changed, and a `304` doesn't count against the hourly request limit.
/// Kept in memory for the app's lifetime, up to `byteLimit` of response bodies (oldest dropped first).
nonisolated struct ConditionalCache {
    struct Entry {
        let etag: String
        let data: Data
        let response: HTTPURLResponse
    }

    let byteLimit: Int
    private var entries: [String: Entry] = [:]
    private var order: [String] = []
    private(set) var byteCount = 0

    init(byteLimit: Int = 32 * 1_024 * 1_024) { self.byteLimit = byteLimit }

    /// Answers differ by what was asked for (`Accept`) and whether the token went with the request.
    static func key(url: URL, accept: String, authenticated: Bool) -> String {
        "\(authenticated ? "token" : "public") \(accept) \(url.absoluteString)"
    }

    func entry(for key: String) -> Entry? { entries[key] }

    mutating func store(_ data: Data, response: HTTPURLResponse, for key: String) {
        remove(key)
        guard let etag = response.value(forHTTPHeaderField: "ETag"), !etag.isEmpty, data.count <= byteLimit else { return }
        entries[key] = Entry(etag: etag, data: data, response: response)
        order.append(key)
        byteCount += data.count
        while byteCount > byteLimit, let oldest = order.first { remove(oldest) }
    }

    mutating func remove(_ key: String) {
        guard let old = entries.removeValue(forKey: key) else { return }
        byteCount -= old.data.count
        order.removeAll { $0 == key }
    }

    mutating func removeAll() {
        entries = [:]
        order = []
        byteCount = 0
    }
}
