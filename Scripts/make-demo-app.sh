#!/bin/zsh
# Builds a demo copy of ElBee Stats for website screenshots. Demo mode is compiled only with the DEMO condition, which
# releases never set, so this builds its own Release copy with DEMO added. The copy gets its own bundle identifier
# (io.github.elbeehq.ElBeeStats.demo), so a demo run's preferences, window positions and saved state never reach the
# real app's, and no widget extension, so it adds nothing to the widget gallery.
#
#   Scripts/make-demo-app.sh [output directory, default build/Demo]
#   ELBEE_STATS_DEMO=1 [ELBEE_STATS_DEMO_APPEARANCE=light|dark] "build/Demo/ElBee Stats.app/Contents/MacOS/ElBee Stats"
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="${1:-build/Demo}"
DD=build/DemoDD
SRC="$DD/Build/Products/Release/ElBee Stats.app"
rm -rf "$SRC"
xcodebuild -project GitHubDownloadStats.xcodeproj -scheme GitHubDownloadStats -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath "$DD" build -quiet \
  SWIFT_ACTIVE_COMPILATION_CONDITIONS=DEMO \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER= 2>&1 \
  | grep -v 'IDESchemeActionsInvocationRecord\|^$' || true
[ -d "$SRC" ] || { echo "The demo build failed."; exit 1; }
APP="$OUT/ElBee Stats.app"
rm -rf "$APP"; mkdir -p "$OUT"
ditto "$SRC" "$APP"
rm -rf "$APP/Contents/PlugIns"
ID=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$APP/Contents/Info.plist")
/usr/libexec/PlistBuddy -c "Set CFBundleIdentifier $ID.demo" "$APP/Contents/Info.plist"
codesign --force --deep --sign - "$APP" 2>/dev/null
echo "$APP"
