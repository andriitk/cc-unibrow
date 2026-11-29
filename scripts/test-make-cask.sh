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

for bad in "0.3.3;rm" "v0.3.3" "" "1..2"; do
    if "$here/make-cask.sh" "$bad" "$sha" >/dev/null 2>&1; then echo "FAIL: accepted version '$bad'"; exit 1; fi
done
for bad in "abc" "${sha}0" "$(echo "$sha" | tr a-f A-F)" "\"; system('x'); \""; do
    if "$here/make-cask.sh" 0.3.3 "$bad" >/dev/null 2>&1; then echo "FAIL: accepted sha '$bad'"; exit 1; fi
done
echo "ok: make-cask"
