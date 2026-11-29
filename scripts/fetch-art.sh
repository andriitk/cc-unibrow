#!/bin/sh
# Puts the licensed drawings into Sources/Unibrow/Art/Private for a release
# build. They may be shown in the app but not redistributed, so they live in a
# private repository; without access to it, skip this script: the app then
# draws the Claude Code glyph.
#
#   scripts/fetch-art.sh
#
# Access: your own SSH key, or a deploy key file named in ART_DEPLOY_KEY_FILE
# (the release workflow). The folder is git-ignored; never commit it.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
dest="$root/Sources/Unibrow/Art/Private"
repo="${ART_REPOSITORY:-git@github.com:andriitk/unibrow-art.git}"

if [ -n "${ART_DEPLOY_KEY_FILE:-}" ]; then
    GIT_SSH_COMMAND="ssh -i $ART_DEPLOY_KEY_FILE -o IdentitiesOnly=yes -o StrictHostKeyChecking=accept-new"
    export GIT_SSH_COMMAND
fi

work=$(mktemp -d "${TMPDIR:-/tmp}/unibrow-art.XXXXXX")
trap 'rm -rf "$work"' EXIT
git clone --quiet --depth 1 "$repo" "$work/art"

mkdir -p "$dest"
# Replace, never merge: a file removed upstream must not stay in a build.
find "$dest" -name '*.swift' -type f -delete
# Each file compiles only in a build that asks for the drawings (UNIBROW_ART,
# set by build-app.sh), so a plain `swift build` behaves as without them.
for file in "$work"/art/Sources/*.swift; do
    { echo "#if UNIBROW_ART"; cat "$file"; echo "#endif"; } > "$dest/$(basename "$file")"
done
[ -f "$dest/Artwork.swift" ] || { echo "✗ The drawings have no Artwork.swift" >&2; exit 1; }
echo "✓ Drawings: $(ls "$dest" | wc -l | tr -d ' ') files in Sources/Unibrow/Art/Private"
