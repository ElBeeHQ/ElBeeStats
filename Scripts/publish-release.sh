#!/bin/bash
# Builds the Release app for a version tag and publishes it on the public download repository as a disk image (new
# installs) and a zip that installed copies update from with Sparkle (Settings > General > Updates), listed in the
# public repository's appcast.xml.
#
# Work happens in a private repository. Releases, the public README and the source at the release's tag (without this
# repository's history; see Scripts/export-source.sh) are published to the public one named by DIST_REPO.
#
# Usage: Scripts/publish-release.sh v1.0.0              (the tag must exist and be checked out)
#        BUILD_ONLY=1 Scripts/publish-release.sh v1.0.0  builds, signs and packages the current checkout into build/
#        and stops: no tag needed, and nothing is uploaded or pushed.
# Notes come from the tag's CHANGELOG.md entry ("## v1.0.0: Theme"); the heading's theme names the release, and the
# entry is both the GitHub release notes and the update window's notes.
# The zip is signed with the EdDSA key in your login keychain under the Sparkle account named by SPARKLE_ACCOUNT
# (ElBeeStats; see Scripts/SPARKLE-SETUP.md). ElBee Player's key is separate and never used here.
# Publishes with the GitHub CLI (gh), which must be signed in as ElBeeHQ.
set -euo pipefail

TAG="${1:?usage: publish-release.sh vX.Y.Z}"
VERSION="${TAG#v}"
DIST_REPO="${DIST_REPO:-ElBeeHQ/ElBeeStats}"
SPARKLE_ACCOUNT="${SPARKLE_ACCOUNT:-ElBeeStats}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
[ "$(git config user.name) <$(git config user.email)>" = "ElBeeHQ <hello@elbeehq.com>" ] || { echo "Git must be set to ElBeeHQ <hello@elbeehq.com> for this repository."; exit 1; }

if [ -z "${BUILD_ONLY:-}" ]; then
  [ "$(git rev-parse HEAD)" = "$(git rev-parse "$TAG^{commit}")" ] || { echo "Check out $TAG first (HEAD is not that tag)."; exit 1; }
  [ -z "$(git status --porcelain --untracked-files=no)" ] || { echo "Working tree has uncommitted changes."; exit 1; }
fi

# The CHANGELOG entry: "## vX.Y.Z: Theme" up to the next "## " heading.
ENTRY="$(awk -v tag="$TAG" '$0 ~ "^## "tag":" {on=1; print; next} on && /^## / {exit} on {print}' CHANGELOG.md)"
[ -n "$ENTRY" ] || { echo "Add a \"## $TAG: Theme\" entry to CHANGELOG.md first."; exit 1; }
THEME="$(printf '%s\n' "$ENTRY" | head -1 | sed "s/^## $TAG: *//")"
TITLE="ElBee Stats $VERSION: $THEME"
echo "Releasing: $TITLE"
# The public README: fill it from the project and check it now, so a stale README stops the release before anything is
# built or uploaded (Scripts/readme_publish.py; Scripts/test-readme.sh tries it without publishing).
README_CHECK_DIR="$(mktemp -d)"
python3 Scripts/readme_publish.py --kind mac --repo ElBeeHQ/ElBeeStats --version "$VERSION" --out "$README_CHECK_DIR"
rm -rf "$README_CHECK_DIR"

# The source: export and check it now too, so personal details stop the release before anything is built or uploaded.
SOURCE_DIR="$(mktemp -d)"
trap 'rm -rf "$SOURCE_DIR"' EXIT
Scripts/export-source.sh "$(git rev-parse HEAD)" "$SOURCE_DIR"

echo "Building $TAG (Release)…"
# Releases are signed ad-hoc ("Sign to Run Locally"), as ElBee Player's are: an ad-hoc signature has no certificate,
# so nothing can revoke it and stop the published app opening.
xcodebuild -project GitHubDownloadStats.xcodeproj -scheme GitHubDownloadStats -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath build/DerivedData build -quiet \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER=
APP="build/DerivedData/Build/Products/Release/ElBee Stats.app"
BUILT="$(defaults read "$ROOT/$APP/Contents/Info" CFBundleShortVersionString)"
[ "$BUILT" = "$VERSION" ] || { echo "App reports $BUILT but the tag is $VERSION: bump MARKETING_VERSION."; exit 1; }
BUILT_BUILD="$(defaults read "$ROOT/$APP/Contents/Info" CFBundleVersion)"
[ "$BUILT_BUILD" = "$VERSION" ] || { echo "CFBundleVersion is $BUILT_BUILD but the tag is $VERSION: bump CURRENT_PROJECT_VERSION too (Sparkle compares it)."; exit 1; }
# Demo mode and its made-up data are compiled only with the DEMO condition; a release must contain none of it.
Scripts/check-no-demo.sh "$APP"

# Remove the debugging symbols, which hold the path of every source file on this Mac. They stay in the .dSYM files in
# build/DerivedData, for reading crash reports. Done before signing, because it changes the files.
strip -S -no_code_signature_warning "$APP/Contents/MacOS/"* "$APP"/Contents/PlugIns/*.appex/Contents/MacOS/*
Scripts/check-private.sh "$APP"

# Re-sign everything ad-hoc, innermost first (never --deep, which signs nested code without its own entitlements):
# Sparkle's XPC services, Autoupdate and Updater.app, then the framework, then the app. Xcode re-signs only the top of
# each embedded framework, so Sparkle's helpers would otherwise keep the signature they were downloaded with.
sign_nested() { codesign --force --sign - --timestamp=none --preserve-metadata=identifier,entitlements,flags "$1"; }
for FW in "$APP"/Contents/Frameworks/*.framework; do
  [ -d "$FW" ] || continue
  VER="$(cd "$FW/Versions/Current" && pwd -P)"
  find "$VER" -depth \( -name '*.xpc' -o -name '*.app' \) -print0 | while IFS= read -r -d '' ITEM; do sign_nested "$ITEM"; done
  for ITEM in "$VER"/*; do
    [ -f "$ITEM" ] && [ ! -L "$ITEM" ] && [ "$(basename "$ITEM")" != "$(basename "$FW" .framework)" ] || continue
    file -b "$ITEM" | grep -q Mach-O && sign_nested "$ITEM"
  done
  sign_nested "$FW"
done

# The widget extension keeps its own entitlements (it must stay sandboxed for macOS to load it).
for EXT in "$APP"/Contents/PlugIns/*.appex; do
  [ -d "$EXT" ] || continue
  sign_nested "$EXT"
  codesign -d --entitlements - --xml "$EXT" 2>/dev/null | grep -q "com.apple.security.app-sandbox" \
    || { echo "$(basename "$EXT") has no sandbox entitlement; macOS wouldn't load it."; exit 1; }
done

# Then the app, with a designated requirement that names its bundle identifier. No hardened runtime (--options
# runtime), as in ElBee Player: its library validation only loads frameworks signed by the app's own team, and an
# ad-hoc signature has no team, so the app would refuse its own Sparkle.framework and quit at launch (1.1.0 did). An ad-hoc signature's default
# requirement is the hash of that one build, so every update would look like a different app to the Keychain (asking
# for the saved token again) and to macOS's app-data protection.
ENTITLEMENTS="$(mktemp)"
codesign -d --entitlements - --xml "$APP" > "$ENTITLEMENTS" 2>/dev/null
grep -q "com.apple.security.app-sandbox" "$ENTITLEMENTS" || { echo "The built app has no sandbox entitlement."; exit 1; }
! grep -q "com.apple.security.get-task-allow" "$ENTITLEMENTS" || { echo "The built app allows debugging (get-task-allow)."; exit 1; }
codesign --force --sign - --timestamp=none --entitlements "$ENTITLEMENTS" \
  --requirements "=designated => identifier \"$(defaults read "$ROOT/$APP/Contents/Info" CFBundleIdentifier)\"" "$APP"
rm -f "$ENTITLEMENTS"
codesign --verify --deep --strict "$APP"
# Updates only reach copies with the release's own bundle identifier (Debug builds use io.github.elbeehq.ElBeeStats.debug).
[ "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$APP/Contents/Info.plist")" = "io.github.elbeehq.ElBeeStats" ] \
  || { echo "The app's bundle identifier isn't io.github.elbeehq.ElBeeStats."; exit 1; }
case "$(codesign -dv "$APP" 2>&1)" in *$'\n'Signature=adhoc*) ;; *) echo "The app isn't signed ad-hoc."; exit 1;; esac
case "$(codesign -dv "$APP" 2>&1)" in *runtime\)*|*,runtime*) echo "The app has the hardened runtime on; it couldn't load Sparkle."; exit 1;; esac
echo "Signed ad-hoc."

# Launch the signed app for a few seconds, as the unit tests do (XCTestConfigurationFilePath set: an in-memory store,
# no Keychain, no network, no updater), to prove it starts and loads its frameworks before anything is published.
XCTestConfigurationFilePath=/dev/null "$APP/Contents/MacOS/ElBee Stats" >/dev/null 2>&1 &
SMOKE_PID=$!
sleep 5
if kill -0 "$SMOKE_PID" 2>/dev/null; then
  kill "$SMOKE_PID"; wait "$SMOKE_PID" 2>/dev/null || true
  echo "Launch check passed."
else
  wait "$SMOKE_PID" 2>/dev/null; echo "The app quit at launch; not publishing. See Console > Crash Reports."; exit 1
fi

ZIP="build/ElBeeStats-$VERSION.zip"
rm -f "$ZIP"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
echo "Zipped $(du -h "$ZIP" | cut -f1)"

# The disk image: the app and an Applications shortcut over the picture Scripts/dmg_background.swift draws, laid out
# by Scripts/dmg_settings.py. dmgbuild is installed into build/dmg-venv the first time.
DMG="build/ElBeeStats-$VERSION.dmg"
DMG_VENV="build/dmg-venv"
[ -x "$DMG_VENV/bin/dmgbuild" ] || { python3 -m venv "$DMG_VENV" && "$DMG_VENV/bin/pip" install -q dmgbuild; }
rm -f "$DMG"
"$DMG_VENV/bin/dmgbuild" -s Scripts/dmg_settings.py -D app="$APP" "ElBee Stats" "$DMG" 2>&1 | grep -v 'is deprecated' || true
[ -f "$DMG" ] || { echo "Couldn't build the disk image."; exit 1; }
hdiutil verify -quiet "$DMG"
MOUNT="$(mktemp -d)"
hdiutil attach -quiet -readonly -nobrowse -noautoopen -mountpoint "$MOUNT" "$DMG"
DMG_CLEAN=1; Scripts/check-private.sh "$MOUNT" || DMG_CLEAN=0
hdiutil detach -quiet "$MOUNT" || hdiutil detach -quiet -force "$MOUNT"
[ "$DMG_CLEAN" = 1 ] || exit 1
echo "Disk image $(du -h "$DMG" | cut -f1)"

# Sparkle: sign the zip with the EdDSA private key in your keychain (needs SUPublicEDKey in the Info.plist).
SIGN_UPDATE="build/DerivedData/SourcePackages/artifacts/sparkle/Sparkle/bin/sign_update"
ED_KEY="$(/usr/libexec/PlistBuddy -c 'Print :SUPublicEDKey' "$APP/Contents/Info.plist" 2>/dev/null || true)"
SIGNATURE=""; LENGTH=""
if [ -n "$ED_KEY" ] && [ -x "$SIGN_UPDATE" ]; then
  SIGN_OUT="$("$SIGN_UPDATE" --account "$SPARKLE_ACCOUNT" "$ZIP")"
  SIGNATURE="$(printf '%s' "$SIGN_OUT" | sed -n 's/.*sparkle:edSignature="\([^"]*\)".*/\1/p')"
  LENGTH="$(printf '%s' "$SIGN_OUT" | sed -n 's/.*length="\([^"]*\)".*/\1/p')"
  [ -n "$SIGNATURE" ] && [ -n "$LENGTH" ] || { echo "Couldn't sign the zip for Sparkle."; exit 1; }
  # The signing key must be the one whose public half is built into the app, or no installed copy would accept it.
  KEYCHAIN_KEY="$("${SIGN_UPDATE%/sign_update}/generate_keys" --account "$SPARKLE_ACCOUNT" -p)"
  [ "$KEYCHAIN_KEY" = "$ED_KEY" ] || { echo "The keychain's $SPARKLE_ACCOUNT key doesn't match SUPublicEDKey in the app."; exit 1; }
  echo "Signed for Sparkle."
elif [ -z "${BUILD_ONLY:-}" ]; then
  echo "SUPublicEDKey isn't set in GitHubDownloadStats-Info.plist; see Scripts/SPARKLE-SETUP.md."; exit 1
fi

if [ -n "${BUILD_ONLY:-}" ]; then
  echo "BUILD_ONLY: built $ZIP and $DMG; nothing was uploaded or pushed."
  [ -n "$SIGNATURE" ] && echo "Sparkle: length=$LENGTH edSignature=$SIGNATURE"
  exit 0
fi

[ "$(gh api user --jq .login)" = "ElBeeHQ" ] || { echo "gh is not signed in as ElBeeHQ; releases are published as ElBeeHQ only."; exit 1; }
# The source includes a GitHub Actions workflow, which GitHub accepts from gh's token only with the "workflow" scope.
SCOPES="$(gh api -i user | tr -d '\r' | grep -i '^x-oauth-scopes:' || true)"
case "$SCOPES" in ""|*workflow*) ;; *) echo "Run: gh auth refresh -h github.com -s workflow"; exit 1;; esac

# Public repository: replace its source, README, icon, licence and changelog with this release's. Done before the
# release, so the release's tag holds the source it was built from.
DIST_DIR="$(mktemp -d)"
trap 'rm -rf "$DIST_DIR" "$SOURCE_DIR"' EXIT
gh repo clone "$DIST_REPO" "$DIST_DIR" -- -q 2>/dev/null || git -C "$DIST_DIR" init -q -b main
git -C "$DIST_DIR" remote get-url origin >/dev/null 2>&1 || git -C "$DIST_DIR" remote add origin "https://github.com/$DIST_REPO.git"
git -C "$DIST_DIR" config user.name ElBeeHQ
git -C "$DIST_DIR" config user.email hello@elbeehq.com
# The source first, clearing out files it no longer has. The update feed is the public repository's own, so it stays.
git -C "$DIST_DIR" ls-files -z | (cd "$DIST_DIR" && while IFS= read -r -d '' F; do [ "$F" = appcast.xml ] || rm -f "$F"; done)
cp -R "$SOURCE_DIR/." "$DIST_DIR/"
# README.md and assets/ (icon, screenshots, the ElBeeHQ mark and the badge files), filled from the built app itself.
python3 Scripts/readme_publish.py --kind mac --repo ElBeeHQ/ElBeeStats --version "$VERSION" --out "$DIST_DIR" \
  --min-os "$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$ROOT/$APP/Contents/Info.plist" 2>/dev/null || true)" \
  --archs "$(lipo -archs "$ROOT/$APP/Contents/MacOS/$(defaults read "$ROOT/$APP/Contents/Info" CFBundleExecutable)" 2>/dev/null || true)"
git -C "$DIST_DIR" add -A
if ! git -C "$DIST_DIR" diff --cached --quiet; then
  git -C "$DIST_DIR" commit -q -m "ElBee Stats $TAG"
  git -C "$DIST_DIR" push -q origin HEAD:main
  echo "Public repository updated."
fi

NOTES="$(mktemp)"
printf '%s\n' "$ENTRY" | tail -n +2 > "$NOTES"
printf '\n**Install:** download `ElBeeStats-%s.dmg`, open it, and drag ElBee Stats onto Applications. Needs macOS 14 or later (Apple Silicon or Intel). The app is not notarised, so the first time macOS may say it cannot verify it: open System Settings > Privacy & Security, scroll to the message about ElBee Stats and click **Open Anyway**. After that, updates install from inside the app (Settings > General > Updates).\n' "$VERSION" >> "$NOTES"

if gh release view "$TAG" -R "$DIST_REPO" >/dev/null 2>&1; then
  echo "Release $TAG already exists; updating its title, notes and disk image"
  gh release edit "$TAG" -R "$DIST_REPO" --title "$TITLE" --notes-file "$NOTES" >/dev/null
  gh release upload "$TAG" "$DMG" "$ZIP" -R "$DIST_REPO" --clobber
else
  # Created as a draft and published once the disk image is attached, so the latest release always has it.
  gh release create "$TAG" "$DMG" "$ZIP" -R "$DIST_REPO" --title "$TITLE" --notes-file "$NOTES" --draft >/dev/null
  gh release edit "$TAG" -R "$DIST_REPO" --draft=false >/dev/null
  echo "Published release $TAG"
fi
rm -f "$NOTES"

# The update feed: added only now that the zip is uploaded, so it never points at a file that isn't there.
MIN_OS="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$APP/Contents/Info.plist" 2>/dev/null || echo 14.0)"
APPCAST_NOTES="$(mktemp)"
printf '%s\n' "$ENTRY" | tail -n +2 > "$APPCAST_NOTES"
python3 Scripts/update_appcast.py "$DIST_DIR/appcast.xml" "$VERSION" \
  "https://github.com/$DIST_REPO/releases/download/$TAG/ElBeeStats-$VERSION.zip" "$LENGTH" "$SIGNATURE" "$MIN_OS" "$APPCAST_NOTES"
rm -f "$APPCAST_NOTES"
git -C "$DIST_DIR" add appcast.xml
git -C "$DIST_DIR" commit -q -m "ElBee Stats $TAG update feed"
git -C "$DIST_DIR" push -q origin HEAD:main
echo "Update feed published."

gh release view -R "$DIST_REPO" --json tagName,assets --jq '"Latest release: \(.tagName) \([.assets[].name])"'
