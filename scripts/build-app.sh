#!/usr/bin/env bash
# Builds macRF.app from the Swift package. Requires macOS 14+ and Xcode
# command line tools. SoapySDR is optional at build time; install it at runtime
# for hardware support (brew install soapysdr soapyrtlsdr soapyhackrf ...).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

CONFIG="${1:-release}"
echo "Building macRF ($CONFIG)…"
swift build -c "$CONFIG" --product macRF

BIN_PATH="$(swift build -c "$CONFIG" --show-bin-path)/macRF"
APP="$ROOT/build/macRF.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_PATH" "$APP/Contents/MacOS/macRF"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"

# Ad-hoc signature so macOS is willing to launch a locally built bundle.
# Verify it: an unverifiable signature makes dyld hang before main() on macOS.
if command -v codesign >/dev/null 2>&1; then
    codesign --force --sign - "$APP"
    codesign --verify --strict "$APP"
fi

echo "Built $APP"
echo "Open it with: open \"$APP\""
