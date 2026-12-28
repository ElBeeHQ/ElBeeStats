import Foundation

/// File extensions, aware of compound ones such as `.tar.gz`. Shared with the widget.
nonisolated enum FileType {
    static let compoundExtensions = ["tar.gz", "tar.xz", "tar.bz2", "tar.zst", "pkg.tar.zst", "tar.lz"]

    static func extensionOf(_ filename: String) -> String {
        let lower = filename.lowercased()
        for ext in compoundExtensions.sorted(by: { $0.count > $1.count }) where lower.hasSuffix("." + ext) {
            return ext
        }
        let ext = (lower as NSString).pathExtension
        return ext.isEmpty ? "(none)" : ext
    }
}
