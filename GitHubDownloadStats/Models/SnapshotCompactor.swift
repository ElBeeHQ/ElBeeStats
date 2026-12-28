import Foundation

/// Thins old snapshots so history stays fast without losing useful detail:
/// - last 7 days: every snapshot
/// - 7–90 days: the last snapshot of each hour
/// - older: the last snapshot of each day
/// The very first and the latest snapshot are always kept.
nonisolated enum SnapshotCompactor {
    static let keepAllWindow: TimeInterval = 7 * 86_400
    static let hourlyWindow: TimeInterval = 90 * 86_400

    /// Indices (into `timestamps`, which must be sorted ascending) of snapshots to delete.
    static func indicesToRemove(_ timestamps: [Date], now: Date, calendar: Calendar = .current) -> [Int] {
        guard timestamps.count > 2 else { return [] }
        var keep: Set<Int> = [0, timestamps.count - 1]
        var lastInBucket: [String: Int] = [:]

        for (index, time) in timestamps.enumerated() {
            let age = now.timeIntervalSince(time)
            if age <= keepAllWindow {
                keep.insert(index)
                continue
            }
            let key: String
            if age <= hourlyWindow {
                key = "h\(Int(time.timeIntervalSince1970 / 3600))"
            } else {
                let c = calendar.dateComponents([.year, .month, .day], from: time)
                key = "d\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
            }
            lastInBucket[key] = index // ascending order, so the last one in each bucket wins
        }
        keep.formUnion(lastInBucket.values)
        return timestamps.indices.filter { !keep.contains($0) }
    }
}
