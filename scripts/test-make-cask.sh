#!/bin/sh
# Checks scripts/make-cask.sh: a valid cask for good input, a refusal for bad.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
sha=0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef

out=$("$here/make-cask.sh" 0.3.3 "$sha")
echo "$out" | grep -q 'version "0.3.3"' || { echo "FAIL: version line"; exit 1; }
echo "$out" | grep -q "sha256 \"$sha\"" || { echo "FAIL: sha256 line"; exit 1; }
echo "$out" | grep -q 'releases/download/v#{version}/Unibrow.zip' || { echo "FAIL: url"; exit 1; }
echo "$out" | ruby -c >/dev/null || { echo "FAIL: not valid Ruby"; exit 1; }
# The command in PATH is the launcher, never the binary (a link to the binary loses its bundle).
echo "$out" | grep -q 'binary "#{appdir}/Unibrow.app/Contents/Resources/bin/unibrow"' || { echo "FAIL: binary"; exit 1; }
# Homebrew runs the uninstall script on every upgrade and reinstall: it may only disconnect, never uninstall.
echo "$out" | grep -q 'args:         \["disconnect"\]' || { echo "FAIL: early_script must disconnect"; exit 1; }
if echo "$out" | grep -q '"uninstall"'; then echo "FAIL: the cask must never run unibrow uninstall"; exit 1; fi

for bad in "0.3.3;rm" "v0.3.3" "" "1..2"; do
    if "$here/make-cask.sh" "$bad" "$sha" >/dev/null 2>&1; then echo "FAIL: accepted version '$bad'"; exit 1; fi
done
for bad in "abc" "${sha}0" "$(echo "$sha" | tr a-f A-F)" "\"; system('x'); \""; do
    if "$here/make-cask.sh" 0.3.3 "$bad" >/dev/null 2>&1; then echo "FAIL: accepted sha '$bad'"; exit 1; fi
done
echo "ok: make-cask"
