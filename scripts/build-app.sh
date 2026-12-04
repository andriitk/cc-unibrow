#!/bin/sh
# Builds Unibrow.app from the SwiftPM products. No Xcode project needed;
# the Command Line Tools are enough.
#
#   scripts/build-app.sh [output-dir]     (default: ./build.noindex)
#
# Every folder that holds a built app ends in `.noindex`: Spotlight skips such
# folders, so build and staging copies never show up as extra "Unibrow" apps
# in Spotlight, Launchpad or "Open With".
#
# UNIVERSAL=1 builds for both Apple silicon and Intel (needs full Xcode, as on
# CI); by default only for this Mac's architecture.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
out=${1:-"$root/build.noindex"}
version=$(cat "$root/VERSION")
build=$(git -C "$root" rev-list --count HEAD 2>/dev/null || echo 1)

arch_flags=""
if [ "${UNIVERSAL:-0}" = 1 ]; then
    arch_flags="--arch arm64 --arch x86_64"
fi

# The licensed drawings, when scripts/fetch-art.sh put them there; otherwise
# the app draws the Claude Code glyph (Sources/Unibrow/Art/AppArtwork.swift).
art_flags=""
if [ -f "$root/Sources/Unibrow/Art/Private/Artwork.swift" ]; then
    art_flags="-Xswiftc -DUNIBROW_ART"
    echo "› With the licensed drawings"
fi

echo "› Building release binaries"
# shellcheck disable=SC2086 # arch_flags and art_flags are intentionally split into words
swift build --package-path "$root" -c release $arch_flags $art_flags --product Unibrow
# shellcheck disable=SC2086
swift build --package-path "$root" -c release $arch_flags $art_flags --product unibrow-hook
# shellcheck disable=SC2086
bin=$(swift build --package-path "$root" -c release $arch_flags $art_flags --show-bin-path)

# Assemble and sign outside the source tree: folders synced by iCloud Drive
# (e.g. ~/Documents) get extended attributes that make codesign reject the
# bundle. The signed result is then copied out without any attributes.
staging=$(mktemp -d "${TMPDIR:-/tmp}/unibrow-build.XXXXXX")
trap 'rm -rf "$staging"' EXIT
mkdir -p "$staging/stage.noindex"
app="$staging/stage.noindex/Unibrow.app"
echo "› Assembling Unibrow.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/Unibrow" "$bin/unibrow-hook" "$app/Contents/MacOS/"
sed -e "s/__VERSION__/$version/" -e "s/__BUILD__/$build/" "$root/Resources/Info.plist" > "$app/Contents/Info.plist"
[ -f "$root/Resources/AppIcon.icns" ] && cp "$root/Resources/AppIcon.icns" "$app/Contents/Resources/"
# The notch sounds (scripts/make_sounds.py): looked up by name in the bundle.
cp "$root"/Resources/Sounds/*.caf "$app/Contents/Resources/"
# The menu bar glyphs (template PDFs), looked up by name too.
cp "$root"/Resources/MenuBar/*.pdf "$app/Contents/Resources/"
# The unibrow command: a launcher that runs Contents/MacOS/Unibrow by its real path, so a link to it in PATH
# works (a link to the binary itself would lose the bundle). Signed as a resource of the bundle.
mkdir -p "$app/Contents/Resources/bin"
cp "$root/Resources/bin/unibrow" "$app/Contents/Resources/bin/unibrow"
chmod 755 "$app/Contents/Resources/bin/unibrow"

# Ad-hoc signature by default: enough to run locally. A release sets
# CODESIGN_IDENTITY to a Developer ID certificate and notarizes the result
# (.github/workflows/release.yml, docs/RELEASING.md).
identity="${CODESIGN_IDENTITY:--}"
# A Developer ID signature needs a secure timestamp to be notarized; an ad-hoc
# one cannot have it.
timestamp="--timestamp=none"
[ "$identity" = "-" ] || timestamp="--timestamp"
# Apple's timestamp server now and then refuses a request ("A timestamp was
# expected but was not found"); a release must not fail on that.
sign() {
    attempt=1
    until codesign --force --sign "$identity" --options runtime "$timestamp" "$1"; do
        [ "$attempt" -lt 4 ] || { echo "✗ Cannot sign $1" >&2; exit 1; }
        attempt=$((attempt + 1))
        sleep 5
    done
}
sign "$app/Contents/MacOS/unibrow-hook"
sign "$app"

codesign --verify --deep --strict "$app"

mkdir -p "$out"
rm -rf "$out/Unibrow.app"
ditto --norsrc --noextattr "$app" "$out/Unibrow.app"
echo "✓ $out/Unibrow.app ($version, build $build)"
