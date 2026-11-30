#!/bin/sh
# The plugin's hook finds the relay under the folder's new name (Unibrow) and,
# until an app of 0.4.7 or later has moved it, under the old one (cc-unibrow).
# Runs on a temporary home; nothing real is touched.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
fail() { echo "FAIL: $*" >&2; exit 1; }

relay_in() {
    home=$(mktemp -d "${TMPDIR:-/tmp}/unibrow-folder.XXXXXX")
    mkdir -p "$home/Library/Application Support/$1/bin"
    printf '#!/bin/sh\ncat >/dev/null; echo "relayed from %s $*"\n' "$1" >"$home/Library/Application Support/$1/bin/unibrow-hook"
    chmod +x "$home/Library/Application Support/$1/bin/unibrow-hook"
    printf '%s' "$home"
}

home=$(relay_in cc-unibrow)
out=$(echo '{}' | HOME="$home" sh "$root/plugin/scripts/unibrow-hook" Stop)
[ "$out" = "relayed from cc-unibrow Stop" ] || fail "old folder: got '$out'"
echo "ok: before the move the relay is found under the old name"

home=$(relay_in Unibrow)
out=$(echo '{}' | HOME="$home" sh "$root/plugin/scripts/unibrow-hook" Stop)
[ "$out" = "relayed from Unibrow Stop" ] || fail "new folder: got '$out'"
# After the move the old name is a link to the new folder.
ln -s Unibrow "$home/Library/Application Support/cc-unibrow"
out=$(echo '{}' | HOME="$home" sh "$root/plugin/scripts/unibrow-hook" Stop)
[ "$out" = "relayed from Unibrow Stop" ] || fail "moved folder: got '$out'"
echo "ok: after the move the relay is found under the new name"
