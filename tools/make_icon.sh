#!/bin/sh
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/assets"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

mkdir -p "$OUT/AppIcon.iconset"

clang -fobjc-arc -O2 -Wall -Wextra -Wno-unused-parameter \
    -framework AppKit -framework Foundation \
    "$ROOT/tools/make_icon.m" -o "$TMP/make_icon"

"$TMP/make_icon" "$OUT"
iconutil -c icns "$OUT/AppIcon.iconset" -o "$OUT/AppIcon.icns"

echo "Generated $OUT/AppIcon.icns"
