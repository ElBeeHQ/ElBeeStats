import Testing
@testable import ElBee_Stats

@Suite("Asset classification")
struct ClassifierTests {
    @Test(arguments: [
        ("MyApp-1.2.0-arm64.dmg", AssetKind.download),
        ("myapp_1.2.0_amd64.deb", .download),
        ("MyApp-Setup-1.2.0.exe", .download),
        ("latest-mac.yml", .updateFeed),
        ("latest.json", .updateFeed),
        ("MyApp-1.2.0.dmg.blockmap", .updateFeed),
        ("appcast.xml", .updateFeed),
        ("SHA256SUMS", .checksum),
        ("myapp.tar.gz.sha256", .checksum),
        ("myapp.tar.gz.sig", .checksum),
        ("app-release.apk.idsig", .checksum),
        ("checksums.txt", .checksum),
        ("myapp.intoto.jsonl", .checksum),
    ])
    func kind(_ name: String, _ expected: AssetKind) {
        #expect(AssetClassifier.kind(of: name) == expected)
    }

    @Test(arguments: [
        ("MyApp-1.2.0-arm64.dmg", Platform.macOS),
        ("tool-darwin-amd64.tar.gz", .macOS),
        ("MyApp-Setup-1.2.0.exe", .windows),
        ("tool_windows_x86_64.zip", .windows),
        ("myapp_1.2.0_amd64.deb", .linux),
        ("MyApp-1.2.0.AppImage", .linux),
        ("tool-x86_64-unknown-linux-musl.tar.gz", .linux),
        ("app-release.apk", .android),
        ("MyApp.ipa", .iOS),
        ("myapp-source.tar.gz", .source),
        ("data.bin", .other),
    ])
    func platform(_ name: String, _ expected: Platform) {
        #expect(AssetClassifier.platform(of: name) == expected)
    }

    @Test(arguments: [
        ("tool-aarch64-apple-darwin.tar.gz", Architecture.arm64),
        ("MyApp-1.2.0-universal.dmg", .universal),
        ("tool_linux_amd64.tar.gz", .x86_64),
        ("tool-x64-setup.exe", .x86_64),
        ("tool_linux_armv7.tar.gz", .arm32),
        ("tool-i686-pc-windows.zip", .x86),
        ("MyApp.dmg", .unspecified),
    ])
    func architecture(_ name: String, _ expected: Architecture) {
        #expect(AssetClassifier.architecture(of: name) == expected)
    }

    @Test func compoundExtensions() {
        #expect(FileType.extensionOf("tool.tar.gz") == "tar.gz")
        #expect(FileType.extensionOf("pkg-1.0.pkg.tar.zst") == "pkg.tar.zst")
        #expect(FileType.extensionOf("App.DMG") == "dmg")
    }

    @Test(arguments: [
        // Sparkle, as ElBee Stats and ElBee Player ship: a zip with no platform in its name beside a DMG.
        ("ElBeeStats-1.1.0.zip", ["ElBeeStats-1.1.0.dmg", "ElBeeStats-1.1.0.zip"], InstallRole.update),
        ("ElBeeStats-1.1.0.dmg", ["ElBeeStats-1.1.0.dmg", "ElBeeStats-1.1.0.zip"], .install),
        // Electron: the Mac zip updates, the Windows installer installs, Squirrel packages update.
        ("App-2.0.0-mac.zip", ["App-2.0.0.dmg", "App-2.0.0-mac.zip", "App-Setup-2.0.0.exe"], .update),
        ("App-Setup-2.0.0.exe", ["App-2.0.0.dmg", "App-Setup-2.0.0.exe"], .install),
        ("App-2.0.0-full.nupkg", ["App-Setup-2.0.0.exe", "App-2.0.0-full.nupkg"], .update),
        // A zip that is the only way to get the app is an install.
        ("tool-darwin-arm64.zip", ["tool-darwin-arm64.zip", "tool-linux-amd64.tar.gz"], .install),
        ("tool-linux-amd64.tar.gz", ["tool-darwin-arm64.zip", "tool-linux-amd64.tar.gz"], .install),
        // A Windows zip next to a Mac DMG is a different platform: still an install.
        ("tool_windows_x86_64.zip", ["App.dmg", "tool_windows_x86_64.zip"], .install),
        // Source archives, and archives with no platform beside installers for several, are left out.
        ("project-source.tar.gz", ["App.dmg", "project-source.tar.gz"], .unknown),
        ("bundle.zip", ["App.dmg", "App-Setup.exe", "bundle.zip"], .unknown),
    ])
    func installRole(_ name: String, _ siblings: [String], _ expected: InstallRole) {
        #expect(AssetClassifier.installRole(of: name, siblings: siblings) == expected)
    }
}
