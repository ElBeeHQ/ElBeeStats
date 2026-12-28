import Foundation

/// What a release asset is for. Only `.download` counts toward download totals by default;
/// update feeds and checksums are fetched by auto-updaters and tooling, not people.
nonisolated enum AssetKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case download
    case updateFeed
    case checksum

    var id: String { rawValue }

    var title: String {
        switch self {
        case .download: return "Download"
        case .updateFeed: return "Update / Metadata"
        case .checksum: return "Checksum / Signature"
        }
    }

    var systemImage: String {
        switch self {
        case .download: return "arrow.down.circle"
        case .updateFeed: return "arrow.triangle.2.circlepath"
        case .checksum: return "checkmark.shield"
        }
    }
}

nonisolated enum Platform: String, CaseIterable, Sendable, Identifiable {
    case macOS, windows = "Windows", linux = "Linux", android = "Android", iOS, source = "Source", other = "Other"
    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .macOS: return "apple.logo"
        case .windows: return "pc"
        case .linux: return "terminal"
        case .android: return "smartphone"
        case .iOS: return "iphone"
        case .source: return "chevron.left.forwardslash.chevron.right"
        case .other: return "questionmark.square.dashed"
        }
    }
}

nonisolated enum Architecture: String, CaseIterable, Sendable, Identifiable {
    case arm64 = "arm64"
    case x86_64 = "x86-64"
    case universal = "Universal"
    case arm32 = "ARM 32-bit"
    case x86 = "x86 32-bit"
    case unspecified = "Unspecified"
    var id: String { rawValue }
}

/// Whether a downloadable file is fetched by people installing for the first time or by installed copies updating.
nonisolated enum InstallRole: String, Sendable {
    case install, update, unknown

    var title: String {
        switch self {
        case .install: return "New installs"
        case .update: return "Updates"
        case .unknown: return "Other"
        }
    }
}

/// Filename heuristics for asset kind, platform and CPU architecture.
nonisolated enum AssetClassifier {
    static func tokens(_ name: String) -> Set<String> {
        Set(name.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init))
    }

    static func kind(of name: String) -> AssetKind {
        let lower = name.lowercased()
        let ext = FileType.extensionOf(name)

        let checksumExtensions: Set<String> = ["sha256", "sha512", "sha1", "md5", "sha256sum", "sha512sum",
                                               "sig", "idsig", "asc", "minisig", "pem", "crt", "cert", "sbom", "intoto"]
        let checksumSuffixes = [".intoto.jsonl", ".spdx.json", ".cdx.json", ".sbom.json", ".provenance", ".sigstore", ".sigstore.json"]
        if checksumExtensions.contains(ext)
            || checksumSuffixes.contains(where: lower.hasSuffix)
            || lower.contains("checksum") || lower.contains("sha256sums") || lower.contains("sha512sums") {
            return .checksum
        }

        let feedExtensions: Set<String> = ["json", "yml", "yaml", "xml", "blockmap", "txt", "plist", "toml", "md"]
        if feedExtensions.contains(ext) || lower == "releases" || lower.contains("appcast") {
            return .updateFeed
        }
        return .download
    }

    static let installerExtensions: Set<String> = [
        "dmg", "pkg", "exe", "msi", "msix", "msixbundle", "appx", "appxbundle",
        "appimage", "deb", "rpm", "snap", "flatpak", "apk", "aab", "xapk", "ipa",
    ]
    static let archiveExtensions: Set<String> = ["zip", "tar.gz", "tgz", "tar.xz", "tar.bz2", "tar.zst", "7z"]

    /// New install or update, judged from the file and the other files in the same release.
    /// - Update: an updater's own format (`.nupkg`, delta files, "update" in the name), or an archive released next to
    ///   an installer for the same platform, as Sparkle (a zip beside a DMG) and Electron (a zip beside a DMG) ship.
    /// - Install: an installer, or an archive that is the only way to get the app on its platform.
    /// - Unknown: source archives and anything else.
    static func installRole(of name: String, siblings: [String]) -> InstallRole {
        let lower = name.lowercased()
        let ext = FileType.extensionOf(name)
        let t = tokens(name)
        if ext == "nupkg" || ext == "delta" || t.contains("delta") || t.contains("update") || t.contains("updater") {
            return .update
        }
        if installerExtensions.contains(ext) { return .install }
        guard archiveExtensions.contains(ext) else { return .unknown }
        let platform = platform(of: name)
        if platform == .source || t.contains("src") || lower.contains("source") { return .unknown }
        let installerPlatforms = Set(siblings.filter { $0 != name && installerExtensions.contains(FileType.extensionOf($0)) }
            .map { self.platform(of: $0) })
        // An archive with no platform of its own sits beside the only installers there are (ElBeeStats-1.1.0.zip next
        // to ElBeeStats-1.1.0.dmg), so it shares their platform.
        let archivePlatform = platform == .other && installerPlatforms.count == 1 ? installerPlatforms.first! : platform
        if installerPlatforms.contains(archivePlatform) { return .update }
        return archivePlatform == .other ? .unknown : .install
    }

    static func platform(of name: String) -> Platform {
        let lower = name.lowercased()
        let ext = FileType.extensionOf(name)
        let t = tokens(name)

        if ["apk", "aab", "xapk"].contains(ext) || t.contains("android") { return .android }
        if ext == "ipa" || t.contains("ios") { return .iOS }
        if ["dmg", "pkg"].contains(ext) || lower.contains("macos")
            || !t.isDisjoint(with: ["mac", "macos", "darwin", "osx", "macosx", "apple"]) { return .macOS }
        if ["exe", "msi", "msix", "appx", "msixbundle", "appxbundle"].contains(ext) || lower.contains("windows")
            || !t.isDisjoint(with: ["win", "windows", "win32", "win64", "mingw", "msvc", "pc"]) { return .windows }
        if ["deb", "rpm", "appimage", "snap", "flatpak", "pkg.tar.zst"].contains(ext) || lower.contains("linux")
            || !t.isDisjoint(with: ["linux", "ubuntu", "debian", "fedora", "musl", "gnu", "freebsd"]) { return .linux }
        if !t.isDisjoint(with: ["source", "src", "sources"]) { return .source }
        return .other
    }

    static func architecture(of name: String) -> Architecture {
        let lower = name.lowercased()
        let t = tokens(name)
        if ["arm64", "aarch64", "armv8", "apple-silicon", "applesilicon", "arm64-v8a"].contains(where: lower.contains) { return .arm64 }
        if lower.contains("universal") { return .universal }
        if ["x86_64", "x86-64", "amd64", "x64", "win64", "64bit", "64-bit"].contains(where: lower.contains) { return .x86_64 }
        if ["armv7", "armhf", "armv6", "arm32", "armeabi"].contains(where: lower.contains) || t.contains("arm") { return .arm32 }
        if ["i386", "i686", "win32", "ia32", "32bit", "32-bit"].contains(where: lower.contains) || !t.isDisjoint(with: ["x86", "386"]) { return .x86 }
        return .unspecified
    }
}
