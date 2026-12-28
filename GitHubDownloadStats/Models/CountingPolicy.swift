import Foundation

/// Global switch: whether update-feed and checksum files count toward download totals.
nonisolated enum CountingPolicy {
    static var includeAuxiliary: Bool {
        UserDefaults.standard.bool(forKey: SettingsKeys.countAuxiliaryAssets)
    }
}
