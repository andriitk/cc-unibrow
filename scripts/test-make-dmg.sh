#!/bin/sh
# Checks scripts/make-dmg.sh on a stand-in app: the image mounts, holds
# Unibrow.app as it was and a link to /Applications, and nothing else.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/unibrow-dmg-test.XXXXXX")
mount="$work/mount"
cleanup() {
    hdiutil detach -quiet "$mount" 2>/dev/null || true
    rm -rf "$work"
}
trap cleanup EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }

mkdir -p "$work/Unibrow.app/Contents/MacOS"
printf 'stand-in\n' >"$work/Unibrow.app/Contents/MacOS/Unibrow"

sh "$root/scripts/make-dmg.sh" "$work/Unibrow.app" "$work/Unibrow.dmg" >/dev/null
[ -s "$work/Unibrow.dmg" ] || fail "no image was written"

mkdir "$mount"
hdiutil attach -quiet -nobrowse -readonly -mountpoint "$mount" "$work/Unibrow.dmg"
cmp -s "$work/Unibrow.app/Contents/MacOS/Unibrow" "$mount/Unibrow.app/Contents/MacOS/Unibrow" \
    || fail "the app in the image differs"
[ "$(readlink "$mount/Applications")" = "/Applications" ] || fail "no link to /Applications"
# Finder's own files (dot files) aside, the image holds exactly these two.
listed=$(find "$mount" -mindepth 1 -maxdepth 1 ! -name '.*' -exec basename {} \; | sort | tr '\n' ' ')
[ "$listed" = "Applications Unibrow.app " ] || fail "unexpected contents: $listed"
echo "ok: the image holds Unibrow.app and a link to /Applications"

# With dmgbuild the window is laid out: Finder reads it from these two files.
if command -v "${DMGBUILD:-dmgbuild}" >/dev/null 2>&1; then
    [ -s "$mount/.DS_Store" ] || fail "no window layout (.DS_Store)"
    [ -s "$mount/.background.tiff" ] || fail "no window background"
    echo "ok: the window layout and its background are in the image"
elif [ -n "${REQUIRE_DMGBUILD:-}" ]; then
    fail "dmgbuild is required here and was not found"
else
    echo "skipped: no dmgbuild, the plain image was checked"
fi

hdiutil detach -quiet "$mount"

# Anything that is not Unibrow.app is refused.
mkdir -p "$work/Other.app"
if sh "$root/scripts/make-dmg.sh" "$work/Other.app" "$work/other.dmg" >/dev/null 2>&1; then
    fail "packed an app that is not Unibrow.app"
fi
echo "ok: another app is refused"
