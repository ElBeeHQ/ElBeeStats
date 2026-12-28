<p align="center">
  <img src="assets/icon.png" alt="ElBee Stats icon" width="128" height="128">
</p>

<h1 align="center">ElBee Stats</h1>

<p align="center">
  <strong>Your GitHub release downloads, tracked over time, in a native Mac app.</strong>
</p>

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="assets/brand/elbeehq-hive-on-dark.svg"><img src="assets/brand/elbeehq-hive-on-light.svg" alt="" width="36" height="36"></picture>&nbsp;<picture><source media="(prefers-color-scheme: dark)" srcset="assets/brand/elbeehq-wordmark-on-dark.svg"><img src="assets/brand/elbeehq-wordmark-on-light.svg" alt="ElBeeHQ" height="24"></picture>
</p>

<p align="center">
  <a href="https://github.com/ElBeeHQ/ElBeeStats/releases/latest"><img src="https://img.shields.io/github/v/release/ElBeeHQ/ElBeeStats?label=release&color=FFB020" alt="Latest release"></a>
  <a href="https://elbeehq.com/stats/"><img src="https://img.shields.io/endpoint?url=https%3A%2F%2Fraw.githubusercontent.com%2FElBeeHQ%2FElBeeStats%2Fmain%2Fassets%2Fbadges%2Fminimum.json" alt="macOS 14 or later"></a>
  <a href="https://elbeehq.com/stats/"><img src="https://img.shields.io/endpoint?url=https%3A%2F%2Fraw.githubusercontent.com%2FElBeeHQ%2FElBeeStats%2Fmain%2Fassets%2Fbadges%2Fruns-on.json" alt="Runs on Apple silicon or Intel"></a>
  <a href="https://github.com/ElBeeHQ/ElBeeStats/releases"><img src="https://img.shields.io/github/downloads/ElBeeHQ/ElBeeStats/total?label=downloads&color=FFB020" alt="Total downloads"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/licence-GPLv3-FFB020" alt="Licence: GPLv3"></a>
  <a href="https://elbeehq.com/privacy"><img src="https://img.shields.io/badge/privacy-no%20tracking-FFB020" alt="Privacy: no tracking"></a>
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/screenshot-dark.jpg">
    <img src="assets/screenshot-light.jpg" alt="ElBee Stats' Overview for a made-up repository: what happened in the last 30 days, downloads each day and what stands out">
  </picture>
</p>

GitHub keeps only a running total for each release file. ElBee Stats saves a snapshot every time it refreshes, so
you see trends, release adoption, new installs against updates, stars and traffic, for single repositories or whole
accounts.

## Why ElBee Stats

- **Easy to understand.** Every page says what happened in a plain sentence, then shows the chart.
- **The history GitHub doesn't keep:** downloads per day, the change over 24 hours and 7 days, and dashed lines
  marking each release.
- **Real downloads, not update checks.** Update feeds and checksum files stay out of the totals and are shown
  separately.
- **Release adoption:** how quickly people move to a new release, new installs against updates, and each release's
  first 30 days laid over the others.
- **Repositories or whole accounts:** follow a user or organisation and every repository in it is tracked, new ones
  included. A menu bar summary and a desktop widget keep it in view.
- **Private by design.** No account, analytics, ads or tracking. It connects only to GitHub, and an optional token
  stays in your Mac's Keychain.
- **Your history is safe.** Back it up to one file and restore it any time. Removing something can be undone.
- **Updates itself,** from this page, checked against ElBee Stats' signing key. Your repositories and history are kept.

## Download

<p>
  <a href="https://github.com/ElBeeHQ/ElBeeStats/releases/latest"><img src="https://img.shields.io/badge/Download%20for%20Mac-FFB020?style=for-the-badge" alt="Download for Mac" height="36"></a>
</p>

1. Download the disk image from the [latest release](https://github.com/ElBeeHQ/ElBeeStats/releases/latest) or
   [elbeehq.com/stats](https://elbeehq.com/stats/), open it and drag **ElBee Stats** onto **Applications**.
2. Allow it once. ElBee Stats isn't notarised by Apple, so the first time you open it macOS may say it can't verify
   it: open **System Settings › Privacy & Security**, scroll to the message about ElBee Stats and click **Open Anyway**.
3. Press **⌘N** and enter a repository (`owner/repo` or its GitHub link), or a user or organisation name.

Needs macOS 14 or later on Apple silicon or Intel. A GitHub token is optional: it raises GitHub's limit from 60 to
5,000 requests an hour, adds your private repositories, and shows clone and view traffic for repositories you own.

## Open source

ElBee Stats is free software under the [GNU GPL v3](LICENSE). You can use, study, share and change it. If you distribute
a changed version, share its source under the same licence and keep the credit to ElBeeHQ. The ElBee names, logos and
icons aren't included. [NOTICE.md](NOTICE.md) has the details, and [DEVELOPMENT.md](DEVELOPMENT.md) explains how to
build it and contribute.

## Links

[What's New](CHANGELOG.md) · [Help](https://elbeehq.com/support) · [Report a problem](https://github.com/ElBeeHQ/ElBeeStats/issues) ·
[Privacy](https://elbeehq.com/privacy) · [Legal & Terms](https://elbeehq.com/legal) · [elbeehq.com](https://elbeehq.com)

<sub>ElBeeHQ is not affiliated with, endorsed by or sponsored by GitHub or Apple. GitHub is a trademark of GitHub,
Inc. Mac and macOS are trademarks of Apple Inc. The screenshot shows made-up repositories. Other names belong to their
owners and are used only to describe compatibility.</sub>

<sub>© 2026 ElBeeHQ. Licensed under the GNU GPL v3; see [NOTICE.md](NOTICE.md). ElBee Stats includes Sparkle
(MIT) for its updates.</sub>
