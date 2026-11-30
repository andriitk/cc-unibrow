# Releasing

Merging a pull request that changes `VERSION` releases that version
(`.github/workflows/release.yml`). Three more things happen when their secrets
are set in the repository (Settings → Secrets and variables → Actions).

## Developer ID signature and notarization

Needed for any download that macOS quarantines (Homebrew, a browser), and
for the app's own updater, which accepts only a notarized Developer ID build.

| Secret | What it is |
|---|---|
| `DEVELOPER_ID_CERTIFICATE_P12` | The "Developer ID Application" certificate with its private key, exported from Keychain Access as `.p12`, then `base64 -i cert.p12`. |
| `DEVELOPER_ID_CERTIFICATE_PASSWORD` | The password chosen at export. |
| `DEVELOPER_ID_IDENTITY` | The certificate's name, e.g. `Developer ID Application: Jane Doe (ABCDE12345)`. |
| `NOTARY_KEY_P8` | The text of an App Store Connect API key file (Users and Access → Integrations → App Store Connect API, role Developer). |
| `NOTARY_KEY_ID` | That key's ID. |
| `NOTARY_ISSUER_ID` | The issuer ID shown above the keys list. |

Without the first three the build is ad-hoc signed and nothing below runs.
With them but without the notary secrets the release fails: a Developer ID
build that is not notarized should not ship.

## Homebrew cask

The tap is the repository `andriitk/homebrew-unibrow` (`Casks/unibrow.rb`,
written by `scripts/make-cask.sh`). After a notarized release the workflow
commits the new version and checksum there.

| Secret | What it is |
|---|---|
| `HOMEBREW_TAP_TOKEN` | A fine-grained token with Contents read/write on `andriitk/homebrew-unibrow` only. |

Install: `brew install --cask andriitk/unibrow/unibrow`. The cask sets
`auto_updates true`: the app updates itself (**Install Update**, offered after the
daily check or **Check for Updates…**), so Homebrew must not treat a newer app as a mismatch.

## Checking a release by hand

```sh
spctl --assess --type execute --verbose /Applications/Unibrow.app   # "accepted, source=Notarized Developer ID"
xcrun stapler validate /Applications/Unibrow.app
```
