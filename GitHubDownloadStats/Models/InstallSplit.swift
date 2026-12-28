import Foundation

/// Downloads split into new installs (installers such as a DMG) and updates (the archive an updater fetches, such as
/// Sparkle's zip). Shown only for repositories that publish update files.
struct InstallSplit {
    struct ReleaseRow: Identifiable {
        let tagName: String
        let date: Date
        let installs: Int
        let updates: Int
        var id: String { tagName }
    }

    let installs: Int
    let updates: Int
    /// Since the 7-day baseline snapshot (nil until there are two snapshots).
    let installs7d: Int?
    let updates7d: Int?
    let isPartial: Bool
    /// Releases that have update files, oldest → newest, at most the last 12.
    let releases: [ReleaseRow]

    /// Whether the split means anything: some release ships update files.
    var isAvailable: Bool { !releases.isEmpty }

    init(repository: TrackedRepository, now: Date = .now) {
        let published = repository.chronologicalReleases.filter { !$0.draft }
        var roles: [Int: InstallRole] = [:]
        for release in published {
            for asset in release.assets { roles[asset.assetID] = asset.installRole }
        }
        func sum(_ role: InstallRole, _ assets: [AssetRecord]) -> Int {
            assets.reduce(0) { $0 + (roles[$1.assetID] == role ? $1.downloadCount : 0) }
        }

        let all = published.flatMap(\.assets)
        installs = sum(.install, all)
        updates = sum(.update, all)

        releases = Array(published
            .filter { $0.assets.contains { roles[$0.assetID] == .update } }
            .map { ReleaseRow(tagName: $0.tagName, date: $0.sortDate, installs: sum(.install, $0.assets), updates: sum(.update, $0.assets)) }
            .suffix(12))

        if let (base, partial) = RepositoryMetrics.baseline(repository.sortedSnapshots, window: 7 * 86_400, now: now) {
            let baseCounts = base.assetCounts
            func recent(_ role: InstallRole) -> Int {
                all.reduce(0) { total, asset in
                    roles[asset.assetID] == role ? total + max(asset.downloadCount - (baseCounts[asset.assetID] ?? 0), 0) : total
                }
            }
            installs7d = recent(.install)
            updates7d = recent(.update)
            isPartial = partial
        } else {
            installs7d = nil
            updates7d = nil
            isPartial = false
        }
    }
}
