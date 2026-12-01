# Releasing

## What happens in this repository

Merging a pull request that changes `VERSION` tags that version
(`.github/workflows/release.yml`): the workflow checks that `CHANGELOG.md` has
a section for it, runs the tests, builds the universal app as a check and tags
the merge commit `v<VERSION>`. Nobody pushes release tags by hand.

Nothing is signed or published here, and this repository holds no signing
secrets. A tag alone changes nothing for users: Homebrew and the app's own
updater read published releases.

## Where the released app comes from

The app on the [Releases page](https://github.com/andriitk/unibrow/releases)
is built by the maintainer from the tagged commit, in a private release
pipeline. That build adds parts that are not open source and not in this
repository (the licensed drawings among them), signs the app with the
maintainer's Developer ID and has Apple notarize it. It is uploaded as a draft
first, tried on a Mac, and only then published; the Homebrew cask in
`andriitk/homebrew-unibrow` (`Casks/unibrow.rb`, printed by
`scripts/make-cask.sh`) follows it.

So the released app is not byte for byte what this repository builds. To run
exactly this source, build it yourself (README, "Build from source"): that
build is ad-hoc signed, draws the Claude Code glyph in the notch, and is told
about newer releases without replacing itself.

Install: `brew install --cask andriitk/unibrow/unibrow`. The cask sets
`auto_updates true`: the app updates itself (**Install Update**, offered after
the daily check or **Check for Updates…**), so Homebrew must not treat a newer
app as a mismatch.

## Checking a release by hand

```sh
spctl --assess --type execute --verbose /Applications/Unibrow.app   # "accepted, source=Notarized Developer ID"
xcrun stapler validate /Applications/Unibrow.app
shasum -a 256 Unibrow.dmg                                           # compare with Unibrow.dmg.sha256 of the release
```

## Forks

A fork's merge of a `VERSION` change tags the commit in the fork and publishes
nothing. To ship your own build, run `UNIVERSAL=1 scripts/build-app.sh` with
`CODESIGN_IDENTITY` set to your Developer ID, notarize the result
(`xcrun notarytool`), and package it with `scripts/make-dmg.sh`.
