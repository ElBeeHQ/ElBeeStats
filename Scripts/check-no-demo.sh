#!/bin/bash
# Fails if a built ElBee Stats contains any of demo mode's code or made-up data. Releases are built without the DEMO
# compilation condition, so none of it should be there; publish-release.sh runs this on every release build.
#
#   Scripts/check-no-demo.sh "<path to ElBee Stats.app>"
set -euo pipefail
APP="${1:?path to ElBee Stats.app}"
PATTERNS=(example-org sample-user media-player menu-tool cli-kit MediaPlayer- MenuTool- "Example Org" example.com
  blog.example.net "Featured in a newsletter" ELBEE_STATS_DEMO "Demo mode" "demo mode" make-demo-app DemoCatalogue
  loadDemoData seedDemoStore io.github.elbeehq.ElBeeStats.demo)
FOUND=0
while IFS= read -r -d '' FILE; do
  file -b "$FILE" | grep -q Mach-O || continue
  TEXT="$(strings -a "$FILE")"
  for P in "${PATTERNS[@]}"; do
    if grep -qF -- "$P" <<<"$TEXT"; then echo "Demo text \"$P\" in ${FILE#"$APP"/}"; FOUND=1; fi
  done
done < <(find "$APP/Contents/MacOS" "$APP/Contents/PlugIns" -type f -print0 2>/dev/null)
[ "$FOUND" = 0 ] || { echo "The build contains demo mode; releases must be built without the DEMO condition."; exit 1; }
echo "No demo text in $(basename "$APP")."
