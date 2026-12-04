#!/bin/sh
# Checks Resources/bin/unibrow: reached through links (Homebrew's, a dmg user's `ln -s`, a link to a link), it runs
# the bundle's own Contents/MacOS/Unibrow by its real path, with every argument intact.
#
#   sh scripts/test-launcher.sh [Unibrow.app]
#
# With a built Unibrow.app it also checks that `unibrow version` through a link prints the bundle's version (a link
# to the binary itself prints "unknown").
set -eu
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/unibrow-launcher.XXXXXX")
trap 'rm -rf "$work"' EXIT

app="$work/Some Folder/Unibrow.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/bin" "$work/bin" "$work/other"
cat >"$app/Contents/MacOS/Unibrow" <<'STUB'
#!/bin/sh
printf '%s\n' "$0" "$@"
STUB
chmod 755 "$app/Contents/MacOS/Unibrow"
cp "$here/../Resources/bin/unibrow" "$app/Contents/Resources/bin/unibrow"
ln -s "$app/Contents/Resources/bin/unibrow" "$work/bin/unibrow"
ln -s "$work/bin/unibrow" "$work/other/unibrow"

for link in "$work/bin/unibrow" "$work/other/unibrow" "$app/Contents/Resources/bin/unibrow"; do
    out=$("$link" status "two words" --yes)
    expected=$(printf '%s\n' "$(/bin/realpath "$app")/Contents/MacOS/Unibrow" status "two words" --yes)
    [ "$out" = "$expected" ] || { echo "FAIL: through $link got:"; echo "$out"; exit 1; }
done

out=$("$work/bin/unibrow")
[ "$out" = "$(/bin/realpath "$app")/Contents/MacOS/Unibrow
help" ] || { echo "FAIL: with no command the launcher must run help, got:"; echo "$out"; exit 1; }

if [ $# -gt 0 ]; then
    built=$(cd "$1" && pwd)   # absolute: the link below lives in another folder
    want=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$built/Contents/Info.plist")
    ln -s "$built/Contents/Resources/bin/unibrow" "$work/bin/real-unibrow"
    got=$("$work/bin/real-unibrow" version)
    [ "$got" = "$want" ] || { echo "FAIL: version through a link: $got, the bundle says $want"; exit 1; }
fi
echo "ok: launcher"
