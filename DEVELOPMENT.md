# Developing ElBee Stats

A native macOS app for tracking GitHub release download statistics over time. Built with Swift 6, SwiftUI, Swift Charts and SwiftData. Requires macOS 14 Sonoma or later.

GitHub only reports cumulative `download_count` totals. ElBee Stats saves a snapshot on every refresh, which lets it show deltas, trends and adoption over time.

## Features
- **Track repositories or whole accounts.** Enter `owner/repo`, a GitHub URL, or a username or organisation. For an account, every repository is tracked and new ones are picked up automatically.
- **Four tabs for each repository:** Overview (what happened, and what stands out), Downloads, Releases (notes, files, which versions people get) and Audience (stars, forks, watchers, issues, visitors). One date range applies to all of them (`StatsRange`, `RangeStats`).
- **Plain sentences first:** every chart starts with a sentence saying what it shows (`Takeaway`), compares fairly or says why it can't (`PeriodComparison`), and most have a table behind them.
- **Backup, restore and undo:** one JSON file with every stored property; restoring only adds (`BackupDocument`, `BackupService`). Removals use the same code for Undo.
- **A database that can't be opened** is kept and explained (`StatsStore`, `StoreRecoveryView`), never replaced silently.
- **What changed since the last refresh:** after a refresh you start, each sidebar row shows its new downloads as "+N" for an hour, and a banner and a menu bar line give the totals (`RefreshChange`).
- **Downloads by Source:** link a Homebrew cask or formula to a repository and see its installs beside GitHub downloads for the last 30, 90 and 365 days, with a combined total. A cask that downloads your GitHub release file is already in GitHub's count, so it isn't added twice (`LinkedSource`, `DownloadSource`, `SourceComparison`). Built so npm, PyPI and Docker Hub can be added later.
- **Estimated people** (optional, off by default): flags downloads that look automated (rate bursts, a single file spiking after a release, the same rise on every file) and shows an estimate beside the raw total (`AutomatedDownloads`).
- **History with no gaps** (optional): a daily GitHub Action in a repository of your own saves snapshots, and the app imports them without touching its own (`Distribution/history-action`, `HistoryImport`, Settings › Data).
- **Real downloads vs update checks:** update feeds and checksum files are excluded from totals by default, and update-feed downloads are shown separately as "Update Checks". Any file can be reclassified in the inspector.
- **All Files,** in Releases: a sortable, filterable table of every release file, with an inspector showing all metadata, the SHA-256 digest, the download URL and the release notes.
- **Release markers:** dashed lines on the history and trend charts show when each release came out.
- **Menu bar and background:** a menu bar summary (last 24 hours, last 7 days, total, top repositories this week). Refreshes and account checks keep running after the main window is closed. Optional launch at login, without the main window (`LoginLaunch`).
- **New installs vs updates:** installers against the archives updaters fetch (Sparkle's .zip beside a .dmg), per release and over 7 days (`InstallSplit`, `AssetClassifier.installRole`).
- **Notes on charts:** `ChartNote`s drawn as solid lines on the history and trend charts.
- **Weekly summary** notification on Monday from 9:00 (`WeeklySummary`).
- **Star history:** stars over time from GitHub's dated stargazer list, read in full up to 2,400 stars and sampled above (`StarHistory`).
- **Release launches:** each release's first 30 days from its snapshots, laid over the others from day 0 (`LaunchCurve`).
- **Desktop widget** (`ElBeeStatsWidget` target): total, last 24 hours and a 7-day chart for one public repository. It fetches GitHub itself and keeps its own history, because sharing the app's store needs an App Group, which needs a signing team; the counting rules and its view live in `Shared/`, which both targets build.
- **Notifications:** download milestones, new releases, new repositories from followed accounts, download spikes and refresh problems. Each can be turned off in Settings.
- **History clean-up:** old snapshots are thinned automatically (all from the last 7 days, hourly up to 90 days, then daily), so the database stays small without changing the charts.
- **Share:** copy, save or share a summary image, or copy a shields.io download badge (Markdown or HTML) for a README.
- **Export:** CSV or JSON.
- **Optional Personal Access Token**, stored in the Keychain. It raises the rate limit to 5,000 requests per hour, gives access to private repositories, and unlocks traffic data.

## Run
1. Open `GitHubDownloadStats.xcodeproj` in Xcode 26 or later.
2. Press ⌘R. Debug builds are signed with your own Apple Development team, so the Keychain recognises each new build: put `DEVELOPMENT_TEAM = <your team ID>` in a file named `Signing.local.xcconfig` beside the project. Git ignores it; don't choose the team under Signing & Capabilities, which writes it into the project file.
3. Press ⌘N to add a repository or follow an account.
4. Optional: add a Personal Access Token in Settings (⌘,).

Command-line build:
```
xcodebuild -project GitHubDownloadStats.xcodeproj -scheme GitHubDownloadStats -configuration Release build
```

## Contributing
Report problems and suggest changes on [ElBeeHQ/ElBeeStats](https://github.com/ElBeeHQ/ElBeeStats/issues). Pull requests are welcome there; please open an issue first for anything large. ElBeeHQ works in a separate repository and publishes the source with each release, so an accepted change is applied there and appears in the next release. By contributing, you agree that your change is licensed as ElBee Stats is (`LICENSE` and `NOTICE.md`).

## Distributing your own version
Read `NOTICE.md` first. Then, so your copy isn't mistaken for ElBee Stats or replaced by its updates:
- Change the name, the icons and logos, and the bundle identifiers (`io.github.elbeehq.…`).
- Set your own `SUFeedURL` and `SUPublicEDKey` in `GitHubDownloadStats-Info.plist`, or remove them.
- Add "Based on ElBee Stats by ElBeeHQ: https://github.com/ElBeeHQ/ElBeeStats" to the About window (`MadeByElBeeHQ.aboutCredits`).

## Releasing
For ElBeeHQ. Releases are made from the working repository and published to [ElBeeHQ/ElBeeStats](https://github.com/ElBeeHQ/ElBeeStats) with the README, the update feed and the source at that tag. The working repository's history isn't published. `Scripts/export-source.sh` copies the source and stops if it finds personal details, including anything listed in `Scripts/private-words.local.txt`, which git ignores. `Scripts/check-private.sh` checks the finished app and disk image the same way.

1. Add a `## vX.Y.Z: Theme` entry to `CHANGELOG.md`; it becomes the release notes.
2. Update `Distribution/README.md` (the public README) if anything users see has changed. **README current?** Run `Scripts/test-readme.sh`: it fills the minimum macOS and the architectures from the project, and fails on a placeholder left unfilled, an older version named, or a missing image (a screenshot unchanged for 6 releases gets a reminder). The publish script runs the same check before it builds.
3. Bump `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION`, commit, tag `vX.Y.Z` and push the tag.
4. Run `Scripts/publish-release.sh vX.Y.Z`. It builds the Release app, signs it ad hoc (as ElBee Player does, so no certificate can be revoked), packages `ElBeeStats-X.Y.Z.dmg` with the install window from `Distribution/dmg/` and a Sparkle-signed `ElBeeStats-X.Y.Z.zip`, publishes the source and the release on the public repository, updates its README and adds the release to its `appcast.xml`. `BUILD_ONLY=1` builds into `build/` without publishing.

Updates use [Sparkle](https://sparkle-project.org) (`Updates/AppUpdater.swift`). The feed is `appcast.xml` on the public repository (`SUFeedURL` in `GitHubDownloadStats-Info.plist`), and every update is signed with ElBee Stats' own EdDSA key; see `Scripts/SPARKLE-SETUP.md` for the one-time key setup.

## Tests
Unit tests use Swift Testing and live in `ElBeeStatsTests/`. They cover the sentences and comparisons, backup and restore, opening a database from 1.3 and 1.5, input parsing, file classification, snapshot clean-up, API decoding, metrics, the share image, the refresh change and the automated-downloads rules. Run them with ⌘U, or:
```
xcodebuild test -project GitHubDownloadStats.xcodeproj -scheme GitHubDownloadStats -destination 'platform=macOS'
```
When the app hosts the tests it uses an in-memory store and never reads the Keychain, so your data and token aren't touched.

`Scripts/test-login-launch.swift` checks a built app's launch at login without logging out: it opens the app with the event macOS sends a login item and watches for its window.

`Scripts/test-menu-bar.swift` clicks the menu bar icon, then **Open ElBee Stats** or Settings, with Show in Dock on and off. It checks that the menus at the top of the screen are the app's own (`DockIcon`) and that the icon's panel closes. It uses the mouse and needs Accessibility permission.

GitHub Actions (`.github/workflows/ci.yml`) builds the app and runs the tests on every push to `main` and on pull requests. CI signs the build ad hoc because it has no certificate.

## Keyboard shortcuts
| Shortcut | Action |
|---|---|
| ⌘N | Add repository or account |
| ⌘R / ⇧⌘R | Refresh selected / Refresh all |
| ⇧⌘K | Check followed accounts for new repositories |
| ⌘1 to ⌘4 | Overview / Downloads / Releases / Audience |
| ⌘F | Filter the sidebar |
| ⇧⌘E / ⇧⌘J | Export CSV / JSON |
| ⌥⌘I | Toggle inspector |

## Project structure
- `App/`: app entry point, scenes, menu commands
- `Models/`: `Takeaway` and `PeriodComparison` (the sentences and the comparisons behind them), `SchemaVersions` (how to change the database), GitHub API types, SwiftData models (`TrackedAccount`, `TrackedRepository`, `ReleaseRecord`, `AssetRecord`, `Snapshot`), `RepositoryMetrics`, `AssetClassifier`
- `Updates/`: `AppUpdater`, a small wrapper around Sparkle's standard updater
- `Services/`: `GitHubAPIClient` (pagination, rate-limit headers), `KeychainHelper`, input parsing, `ExportService`, `NotificationService`, `ShareService` and README badges, `LaunchAtLogin`, `LoginLaunch`
- `Licences/`: the GPL and Sparkle's licence, copied into the app
- `Theme/Tokens.swift`: colours with a meaning (`statusRise`, `statusWarning`, `statusFailure`) and spacing. Use them instead of `.green`, `.orange` and `.red`, which are too faint for text
- `Theme/Brand.swift`: ElBee brand colours, matching ElBee Player and the ElBee design system: the amber accent (also the `AccentColor` asset), `brandAccentText` for amber text, the honey → amber → ember gradient for artwork only, a chart series palette with no violet, and the wordmark
- `ViewModels/`: `AppModel` (refresh and account-sync pipeline, quota guard, selection and token state) and `AppModel+Background` (scheduler, snapshot clean-up, notification triggers)
- `Design/`: the app icon (`Honeycomb/`), the previous Stats Monitor icon (`StatsMonitor/`) and the first logo concepts (`Logo/`)
- `Views/`: sidebar, the four repository pages and their charts, the files table and inspector, account dashboard, menu bar, share card, Settings
- `ElBeeStatsTests/`: unit tests

The app runs in the App Sandbox with outgoing network connections and user-selected file access (for export) enabled.
