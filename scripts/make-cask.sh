#!/bin/sh
# Prints the Homebrew cask for one released Unibrow.zip.
#
#   scripts/make-cask.sh <version> <sha256>  > Casks/unibrow.rb
#
# The release workflow runs it and commits the result to the tap
# (andriitk/homebrew-unibrow), but only for a notarized build: a cask download
# is quarantined, and Gatekeeper refuses an app that is not notarized.
set -eu

version="${1:?usage: make-cask.sh <version> <sha256>}"
sha256="${2:?usage: make-cask.sh <version> <sha256>}"

case "$version" in
    "" | .* | *. | *..* | *[!0-9.]*) echo "not a version: $version" >&2; exit 1 ;;
esac
case "$sha256" in
    *[!0-9a-f]*) echo "not a sha256: $sha256" >&2; exit 1 ;;
esac
[ "${#sha256}" = 64 ] || { echo "not a sha256: $sha256" >&2; exit 1; }

cat <<EOF_CASK
cask "unibrow" do
  version "$version"
  sha256 "$sha256"

  url "https://github.com/andriitk/unibrow/releases/download/v#{version}/Unibrow.zip"
  name "Unibrow"
  desc "Approve Claude Code permission prompts from the MacBook notch"
  homepage "https://github.com/andriitk/unibrow"

  livecheck do
    url :url
    strategy :github_latest
  end

  auto_updates true
  depends_on macos: :sonoma

  app "Unibrow.app"

  # Takes Unibrow's hooks out of Claude Code's settings before the app goes.
  uninstall early_script: {
              executable:   "#{appdir}/Unibrow.app/Contents/MacOS/Unibrow",
              args:         ["disconnect"],
              must_succeed: false,
            },
            quit:         "dev.andriitk.unibrow"

  zap trash: [
    "~/Library/Application Support/Unibrow",
    "~/Library/Application Support/cc-unibrow",
    "~/Library/Logs/unibrow-bootstrap.log",
    "~/Library/Logs/cc-unibrow-bootstrap.log",
    "~/Library/Preferences/dev.andriitk.unibrow.plist",
  ]

  caveats <<~EOS
    Open Unibrow once. It offers to connect Claude Code (it adds its hooks to
    ~/.claude/settings.json and keeps a copy of the file); after that,
    permission prompts show in the notch. Uninstalling with Homebrew removes
    the hooks again.
  EOS
end
EOF_CASK
