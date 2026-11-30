#!/bin/sh
# Packs Unibrow.app into a disk image for the browser download: the app next
# to a link to /Applications, so installing is one drag.
#
#   scripts/make-dmg.sh <path/to/Unibrow.app> <out.dmg>
#
# CODESIGN_IDENTITY signs the image (a Developer ID; "-" or unset: unsigned).
# The app inside is taken as it is: sign, notarize and staple it first.
set -eu

app="${1:?usage: make-dmg.sh <Unibrow.app> <out.dmg>}"
out="${2:?usage: make-dmg.sh <Unibrow.app> <out.dmg>}"
identity="${CODESIGN_IDENTITY:--}"

[ -d "$app" ] || { echo "✗ No app at $app" >&2; exit 1; }
name=$(basename "$app")
[ "$name" = "Unibrow.app" ] || { echo "✗ $app is not Unibrow.app" >&2; exit 1; }

stage=$(mktemp -d "${TMPDIR:-/tmp}/unibrow-dmg.XXXXXX")
trap 'rm -rf "$stage"' EXIT
# ditto keeps the signature, the stapled ticket and extended attributes.
ditto "$app" "$stage/$name"
ln -s /Applications "$stage/Applications"

rm -f "$out"
# UDZO: compressed, read-only, opens on every macOS the app supports.
hdiutil create -quiet -volname Unibrow -srcfolder "$stage" -fs HFS+ -format UDZO -ov "$out"

if [ "$identity" != "-" ]; then
    codesign --force --sign "$identity" --timestamp "$out"
    codesign --verify --strict "$out"
fi
echo "✓ $out"
