#!/usr/bin/env bash
# Tries the public README step without publishing: fills Distribution/README.md into a temporary folder for the latest
# release tag (or the version given), shows what it filled, then checks that each kind of stale README stops a release.
#   Scripts/test-readme.sh [X.Y.Z]
set -euo pipefail
KIND=mac; REPO=ElBeeHQ/ElBeeStats
ROOT="$(cd "$(dirname "$0")/.." && pwd)"; cd "$ROOT"
HELPER=Scripts/readme_publish.py
VERSION="${1:-$(git describe --tags --abbrev=0 --match 'v*' | sed 's/^v//')}"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
pass=0; failed=0
ok()  { echo "PASS  $1"; pass=$((pass + 1)); }
bad() { echo "FAIL  $1"; failed=$((failed + 1)); }

echo "== The README as $VERSION would publish it"
python3 "$HELPER" --kind $KIND --repo $REPO --version "$VERSION" --out "$T/out" && ok "fills and checks" || bad "fills and checks"
grep -q '{{' "$T/out/README.md" && bad "no placeholder left" || ok "no placeholder left"
grep -n 'or later' "$T/out/README.md" | grep -v LGPL | sed 's/^/      /'
for f in "$T"/out/assets/badges/*.json; do echo "      $(basename "$f"): $(cat "$f")"; done
python3 -c 'import json,sys; [json.load(open(f)) for f in sys.argv[1:]]' "$T"/out/assets/badges/*.json && ok "badge files are valid JSON" || bad "badge files are valid JSON"
diff -rq Distribution/assets "$T/out/assets" | grep -v 'Only in .*/out/assets: badges' && bad "assets copied as they are" || ok "assets copied as they are"

# Each case is a broken copy of Distribution/; the helper must refuse it with the given message.
expect_fail() {  # name, message, edit (run in the copy)
  rm -rf "$T/src" "$T/o"; cp -R Distribution "$T/src"; (cd "$T/src" && eval "$3")
  if out="$(python3 "$HELPER" --kind $KIND --repo $REPO --version "$VERSION" --out "$T/o" --source "$T/src" 2>&1)"; then
    bad "$1 (it passed)"
  elif grep -q "$2" <<<"$out"; then ok "$1: $(tail -1 <<<"$out" | cut -c1-110)"
  else bad "$1 (wrong message: $out)"; fi
}
echo "== Stale READMEs stop the release"
expect_fail "an unfilled placeholder" "placeholders left unfilled" 'printf "\nNeeds {{MIN_SCREEN}}.\n" >> README.md'
expect_fail "an older version named" "older than" 'printf "\nNew in 0.0.1.\n" >> README.md'
expect_fail "a hand-written minimum" "by hand" 'printf "\nNeeds macOS 12 or later.\n" >> README.md'
expect_fail "a missing image" "images the README shows are missing" 'rm assets/screenshot-dark.jpg'
expect_fail "a missing badge file path" "images the README shows are missing" \
  "sed -i '' 's/badges%2Fminimum.json/badges%2Fminimum-old.json/' README.md"

if grep -q '{{WINDOWS_BADGE}}' Distribution/README.md; then
  echo "== Windows: Distribution/windows.json decides the badge"
  grep -o '<a href="[^"]*"><img src="[^"]*Windows[^"]*" alt="[^"]*"></a>' "$T/out/README.md" | sed 's/^/      now: /'
  grep -q 'Windows-coming%20soon' "$T/out/README.md" && ok "coming-soon flag gives the grey badge" || bad "coming-soon flag gives the grey badge"
  rm -rf "$T/src" "$T/w"; cp -R Distribution "$T/src"
  echo '{"status": "released", "download": "https://elbeehq.com/windows"}' > "$T/src/windows.json"
  if python3 "$HELPER" --kind $KIND --repo $REPO --version "$VERSION" --out "$T/w" --source "$T/src" >/dev/null \
     && grep -q 'href="https://elbeehq.com/windows"><img src="https://img.shields.io/badge/Download%20for-Windows-FFB020"' "$T/w/README.md"
  then ok "released flag gives the download badge"; else bad "released flag gives the download badge"; fi
  expect_fail "no Windows flag" "no src/windows.json" 'rm windows.json'
  expect_fail "an unknown Windows status" "use \"coming-soon\"" "echo '{\"status\": \"soon\"}' > windows.json"
  expect_fail "released without an https link" "isn't an https link" "echo '{\"status\": \"released\"}' > windows.json"
fi

echo "== A screenshot older than the limit gives a reminder, not a failure"
if out="$(README_SCREENSHOT_MAX_RELEASES=0 python3 "$HELPER" --kind $KIND --repo $REPO --version "$VERSION" --out "$T/r" 2>&1)" \
   && grep -q "README reminder" <<<"$out"; then ok "reminder: $(grep -m1 'README reminder' <<<"$out" | cut -c1-110)"
else bad "screenshot reminder"; fi

echo "$pass passed, $failed failed"
[ "$failed" -eq 0 ]
