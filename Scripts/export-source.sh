#!/bin/bash
# Copies the source at a tag or commit into a folder, without git history, and stops if it finds personal details.
# publish-release.sh uses it to put each release's source on the public repository. It publishes nothing itself.
#
# Usage: Scripts/export-source.sh REF OUTPUT_FOLDER
#
# It looks for home folder paths, Apple team IDs and email addresses other than ElBeeHQ's
# (other projects' licences keep theirs), and for every word or phrase in
# Scripts/private-words.local.txt (one per line, any case): names, addresses, old project names. Git ignores that
# file, so the list itself is never published. Without it, the export stops.
set -euo pipefail
REF="${1:?usage: export-source.sh REF OUTPUT_FOLDER}"
OUT="${2:?usage: export-source.sh REF OUTPUT_FOLDER}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORDS="$ROOT/Scripts/private-words.local.txt"
[ -d "$OUT" ] || { echo "No folder at $OUT."; exit 1; }

LIST="$(mktemp -d)"; trap 'rm -rf "$LIST"' EXIT
# Blank lines would match everything.
[ -f "$WORDS" ] && tr -d '\r' < "$WORDS" | grep -v '^[[:space:]]*$' > "$LIST/words" || true
[ -s "$LIST/words" ] || { echo "List the names and words that must never be published, one per line, in Scripts/private-words.local.txt first."; exit 1; }

mkdir "$LIST/source"
git -C "$ROOT" archive "$REF" | tar -x -C "$LIST/source"
rm -f "$LIST/source/README.md"  # the working repository's own; the public one is Distribution/README.md

cd "$LIST/source"
FOUND="$LIST/found"; : > "$FOUND"
# File contents (images too), then file names.
grep -rnaiF -f "$LIST/words" . | cut -c1-200 >> "$FOUND" || true
find . | grep -iF -f "$LIST/words" >> "$FOUND" || true
grep -rnaoE '/Users/[A-Za-z0-9._-]+' . | grep -v '/Users/Shared$' >> "$FOUND" || true
grep -rnaoE 'DEVELOPMENT_TEAM = "?[A-Z0-9]{10}' . | grep -v '^\./Signing\.xcconfig:.*ABCDE12345$' >> "$FOUND" || true
grep -rnaoE '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.(com|org|net|me|io|co|uk|lan|local)' . \
  | grep -vE ':(hello@elbeehq\.com|git@github\.com)$' \
  | grep -v '^\./GitHubDownloadStats/Licences/' >> "$FOUND" || true
if [ -s "$FOUND" ]; then
  echo "Not exported: the source contains personal details."; cat "$FOUND"; exit 1
fi
cp -R "$LIST/source/." "$OUT/"
echo "Source at $REF exported: no personal details found."
