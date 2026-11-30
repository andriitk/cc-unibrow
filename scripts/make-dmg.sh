#!/bin/sh
# Packs Unibrow.app into a disk image for the browser download: the app next
# to a link to /Applications, so installing is one drag.
#
#   scripts/make-dmg.sh <path/to/Unibrow.app> <out.dmg>
#
# With dmgbuild (scripts/dmg/requirements.txt; DMGBUILD names the command) the
# window is laid out: the app, an arrow, Applications. Without it the image is
# plain, unless REQUIRE_DMGBUILD is set (the release), which then fails.
# CODESIGN_IDENTITY signs the image (a Developer ID; "-" or unset: unsigned).
# The app inside is taken as it is: sign, notarize and staple it first.
set -eu

app="${1:?usage: make-dmg.sh <Unibrow.app> <out.dmg>}"
out="${2:?usage: make-dmg.sh <Unibrow.app> <out.dmg>}"
identity="${CODESIGN_IDENTITY:--}"

[ -d "$app" ] || { echo "✗ No app at $app" >&2; exit 1; }
name=$(basename "$app")
[ "$name" = "Unibrow.app" ] || { echo "✗ $app is not Unibrow.app" >&2; exit 1; }

here=$(cd "$(dirname "$0")" && pwd)
rm -f "$out"
if command -v "${DMGBUILD:-dmgbuild}" >/dev/null 2>&1; then
    # The window Mac users expect: the app, an arrow, the Applications folder
    # (scripts/dmg/settings.py).
    "${DMGBUILD:-dmgbuild}" -s "$here/dmg/settings.py" -D app="$app" -D here="$here/dmg" Unibrow "$out" >/dev/null
elif [ -n "${REQUIRE_DMGBUILD:-}" ]; then
    echo "✗ dmgbuild is not installed (a release needs it: pip install -r scripts/dmg/requirements.txt)" >&2
    exit 1
else
    # Without dmgbuild: the same two items in Finder's default window.
    echo "! dmgbuild not found: plain window, no background" >&2
    stage=$(mktemp -d "${TMPDIR:-/tmp}/unibrow-dmg.XXXXXX")
    trap 'rm -rf "$stage"' EXIT
    # ditto keeps the signature, the stapled ticket and extended attributes.
    ditto "$app" "$stage/$name"
    ln -s /Applications "$stage/Applications"
    # UDZO: compressed, read-only, opens on every macOS the app supports.
    hdiutil create -quiet -volname Unibrow -srcfolder "$stage" -fs HFS+ -format UDZO -ov "$out"
fi

if [ "$identity" != "-" ]; then
    codesign --force --sign "$identity" --timestamp "$out"
    codesign --verify --strict "$out"
fi
echo "✓ $out"
