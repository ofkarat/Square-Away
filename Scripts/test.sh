#!/bin/bash
# Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.
# Builds and runs the automatic tests. No program is closed, no window is moved, Finder stays open.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$(pwd)"
OUT="$ROOT/build/tests"
rm -rf "$OUT"
mkdir -p "$OUT/Contents"
"$ROOT/Scripts/resources.sh" "$OUT/Contents"
SOURCES=()
while IFS= read -r -d '' f; do SOURCES+=("$f"); done < <(find "$ROOT/Sources/SquareAway" "$ROOT/Tests" -name '*.swift' -print0 | sort -z)
echo "==> Building the tests"
xcrun swiftc -Onone -swift-version 5 -D SQUAREAWAY_TESTS -target "$(uname -m)-apple-macos14.2" \
  -sdk "$(xcrun --sdk macosx --show-sdk-path)" -module-name SquareAwayTests "${SOURCES[@]}" -o "$OUT/tests"
echo "==> Running"
STATUS=0
"$OUT/tests" "$OUT/Contents/Resources" "$ROOT" || STATUS=$?
# macOS leaves empty settings files behind, a moment later.
sleep 2
rm -f "$HOME/Library/Preferences/com.ofkarat.squareaway.tests."*.plist
rm -rf "$OUT"
rmdir "$ROOT/build" 2>/dev/null || true
exit $STATUS
