#!/usr/bin/env bash
# Packages build/macRF.app as the release zip and prints its SHA-256.
#
# Why this script exists: `ditto -c -k` embeds each file's modification time
# and an AppleDouble (`__MACOSX`) copy of extended attributes in the archive,
# so two builds of the same binary produce two different zip files and two
# different SHA-256 values. This script fixes every timestamp, strips extended
# attributes, and stores no extra attributes or directory entries, so the same
# app bundle always produces the same archive bytes. The README and CHANGELOG
# hashes can then be checked against a fresh local build.
#
# Usage: ./scripts/package-app.sh [output.zip]
#   default output: dist/macRF-1.0-macOS.zip
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="$ROOT/build/macRF.app"
OUT="${1:-$ROOT/dist/macRF-1.0-macOS.zip}"

if [ ! -d "$APP" ]; then
    echo "No app bundle at $APP. Run ./scripts/build-app.sh first." >&2
    exit 1
fi

# One fixed timestamp for every entry. 2026-01-01 00:00:00 UTC, written so it
# does not depend on the machine's time zone.
find "$APP" -exec touch -h -t 202601010000 {} +

# Extended attributes (Finder info, quarantine, provenance) are not part of
# the code signature and would leak into the archive as __MACOSX metadata.
xattr -cr "$APP"
find "$APP" -name ".DS_Store" -delete

mkdir -p "$(dirname "$OUT")"
rm -f "$OUT"

# -X: no extra attributes, uid/gid or timestamps beyond the fixed mtime
# -D: no directory entries
# -y: keep symlinks as symlinks (the bundle currently has none, but the
#     signature and future frameworks must survive)
(
    cd "$ROOT/build"
    zip -q -r -X -D -y "$OUT" "macRF.app"
)

echo "Packaged $OUT"
shasum -a 256 "$OUT"
