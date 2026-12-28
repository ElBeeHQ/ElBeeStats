#!/bin/bash
# Fails if any file in a folder or app contains a home folder path or a word from Scripts/private-words.local.txt (see
# export-source.sh). publish-release.sh runs it on the finished app and disk image: Xcode writes the path of every
# source file into what it builds, and that path can include your Mac username.
#
# Usage: Scripts/check-private.sh PATH
set -euo pipefail
TARGET="${1:?usage: check-private.sh PATH}"
[ -e "$TARGET" ] || { echo "Nothing at $TARGET."; exit 1; }
WORDS="$(cd "$(dirname "$0")" && pwd)/private-words.local.txt"
export LC_ALL=C  # the files are binary

LIST="$(mktemp -d)"; trap 'rm -rf "$LIST"' EXIT
[ -f "$WORDS" ] && tr -d '\r' < "$WORDS" | grep -v '^[[:space:]]*$' > "$LIST/words" || true
[ -s "$LIST/words" ] || { echo "List the names and words that must never be published, one per line, in Scripts/private-words.local.txt first."; exit 1; }
echo "/Users/" >> "$LIST/words"

: > "$LIST/found"
find "$TARGET" -type f -print0 | while IFS= read -r -d '' F; do
  # Without the zero bytes, UTF-16 text (as in .DS_Store) reads as plain text.
  tr -d '\000' < "$F" > "$LIST/file"
  if grep -aqiF -f "$LIST/words" "$LIST/file"; then echo "  $F" >> "$LIST/found"; fi
done
if [ -s "$LIST/found" ]; then echo "Personal details or home folder paths found in:"; cat "$LIST/found"; exit 1; fi
echo "No personal details in $(basename "$TARGET")."
