#!/usr/bin/env bash
# Copies the SoapySDR runtime macRF needs into the app's own support folder.
#
# Why: the Homebrew prefix on this Mac lives on a removable volume, so every
# dlopen of libSoapySDR asks macOS for permission to read that volume. A rebuilt
# (ad-hoc signed) app gets asked again after every change. A private copy under
# ~/Library/Application Support means the app loads its runtime without touching
# the volume at all.
#
# The copies are the same Homebrew libraries, rewritten to find each other by
# @rpath, and ad-hoc signed because arm64 refuses to load modified, unsigned
# binaries. Run it again after `brew upgrade soapysdr librtlsdr hackrf`.
set -euo pipefail

PREFIX="${1:-/opt/homebrew}"
DEST="${2:-$HOME/Library/Application Support/dev.macrf.receiver/soapy}"
MODULES="$DEST/lib/SoapySDR/modules0.9"

echo "Bundling SoapySDR runtime from $PREFIX into $DEST"
mkdir -p "$DEST/lib" "$MODULES"
rm -f "$DEST/lib"/*.dylib "$MODULES"/*.so

SOAPY_VERSION="$(ls "$PREFIX/lib" | grep -E '^libSoapySDR\.[0-9.]+\.dylib$' | sort -V | tail -1)"
if [ -z "$SOAPY_VERSION" ]; then
    echo "No libSoapySDR found under $PREFIX/lib. Install it first:" >&2
    echo "  brew install soapysdr soapyrtlsdr" >&2
    exit 1
fi

cp -L "$PREFIX/lib/$SOAPY_VERSION" "$DEST/lib/$SOAPY_VERSION"
ln -sf "$SOAPY_VERSION" "$DEST/lib/libSoapySDR.dylib"
ln -sf "$SOAPY_VERSION" "$DEST/lib/${SOAPY_VERSION%.0.dylib}.dylib" 2>/dev/null || true

shopt -s nullglob
modules=("$PREFIX"/lib/SoapySDR/modules*/librtlsdrSupport.so "$PREFIX"/lib/SoapySDR/modules*/libHackRFSupport.so)
if [ ${#modules[@]} -eq 0 ]; then
    echo "No device modules found. Install soapyrtlsdr and/or soapyhackrf." >&2
    exit 1
fi
cp -L "${modules[@]}" "$MODULES/"

# Runtime dependencies of the modules and of librtlsdr. System paths are left
# alone; anything under the Homebrew prefix is copied and rewritten.
deps=(librtlsdr.0.dylib libusb-1.0.0.dylib libhackrf.0.dylib)
for dep in "${deps[@]}"; do
    if [ -e "$PREFIX/lib/$dep" ]; then
        cp -L "$PREFIX/lib/$dep" "$DEST/lib/$dep"
    fi
done

# Rewrite every Homebrew absolute path to @rpath, then make the copies find each
# other: modules look one directory up, libraries look beside themselves.
rewrite() {
    local file="$1"
    local depth="$2"
    while IFS= read -r linked; do
        case "$linked" in
            /opt/homebrew/*|/usr/local/*)
                install_name_tool -change "$linked" "@rpath/$(basename "$linked")" "$file" 2>/dev/null || true
                ;;
        esac
    done < <(otool -L "$file" | tail -n +2 | awk '{print $1}')
    if [ "$depth" = "module" ]; then
        install_name_tool -add_rpath "@loader_path/.." "$file" 2>/dev/null || true
    else
        install_name_tool -add_rpath "@loader_path" "$file" 2>/dev/null || true
        install_name_tool -id "@rpath/$(basename "$file")" "$file" 2>/dev/null || true
    fi
    # A stale absolute rpath is worse than useless here: dyld tries it while
    # resolving dependencies, and a path on the Homebrew volume makes the load
    # stop at the macOS permission prompt. Keep only @loader_path entries.
    while IFS= read -r rpath; do
        case "$rpath" in
            @*) ;;
            *) install_name_tool -delete_rpath "$rpath" "$file" 2>/dev/null || true ;;
        esac
    done < <(otool -l "$file" | grep -A2 'LC_RPATH' | sed -n 's/^ *path \(.*\) (offset.*/\1/p')
    codesign --force --sign - "$file" >/dev/null 2>&1 || true
}

for file in "$DEST/lib"/*.dylib; do
    [ -L "$file" ] && continue
    rewrite "$file" lib
done
for file in "$MODULES"/*.so; do
    rewrite "$file" module
done

echo "Bundled:"
ls -l "$DEST/lib"/*.dylib "$MODULES"/*.so | awk '{print "  " $5 "  " $9}'
echo
echo "Check it with:"
echo "  MACRF_SOAPY_RUNTIME=\"$DEST\" \"$PWD/build/macRF.app/Contents/MacOS/macRF\" --probe"
