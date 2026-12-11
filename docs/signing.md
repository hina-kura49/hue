# Signing and notarization

Release builds are **ad-hoc signed** unless the repository has signing secrets (the official releases have them). With them, the
release workflow signs Hue.app with a Developer ID, notarizes it with Apple and staples the ticket, so
users can open it without the right-click › Open step. Nothing changes for local builds.

## Secrets (Settings › Secrets and variables › Actions)

| Secret | What it is |
| --- | --- |
| `MACOS_CERT_P12_BASE64` | The *Developer ID Application* certificate and its private key, exported as .p12, base64-encoded |
| `MACOS_CERT_PASSWORD` | The password chosen when exporting the .p12 |
| `KEYCHAIN_PASSWORD` | Any random string; protects the temporary keychain on the runner |
| `NOTARY_KEY_ID` | App Store Connect API key ID |
| `NOTARY_ISSUER_ID` | App Store Connect issuer ID |
| `NOTARY_KEY_P8_BASE64` | The `AuthKey_<id>.p8` file, base64-encoded |

If the three signing secrets are missing, every signing step is skipped and the build is the same as before.
If only the `NOTARY_*` secrets are missing, the app is signed but not notarized (the workflow warns).

## What the workflow does

1. `scripts/signing/import-cert.sh` imports the .p12 into a temporary keychain and exports `SIGN_IDENTITY`.
2. `scripts/make-app.sh` signs inside-out with `codesign --options runtime --timestamp`:
   `hue-helper` (identifier `io.github.hina-kura49.hue.helper`), `Hue.saver` (in `make-saver.sh`), then
   `Hue.app` with `Resources/signing/Hue.entitlements`.
3. With `NOTARIZE=1`, `scripts/signing/notarize.sh` submits the zip with `xcrun notarytool submit --wait`,
   then `xcrun stapler staple` staples Hue.app, `spctl -a -vv -t exec` must report
   `source=Notarized Developer ID`, and the stapled app is zipped again.
4. `scripts/make-dmg.sh` wraps the stapled Hue.app in `Hue-<version>-macOS.dmg`, signs the DMG with
   `codesign --timestamp`, notarizes it with the same `notarize.sh`, staples it, and checks it with
   `spctl -a -vv -t open --context context:primary-signature` (`source=Notarized Developer ID`).

## Entitlements

Hue.app runs with the hardened runtime and one exception, `com.apple.security.automation.apple-events`,
for the administrator prompt (`NSAppleScript`'s `do shell script … with administrator privileges`).
`hue-helper` and `Hue.saver` have no entitlements.

## Signing locally

```sh
SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" ./scripts/make-app.sh
# and to notarize too (reads NOTARY_KEY_ID, NOTARY_ISSUER_ID, NOTARY_KEY_P8_BASE64):
SIGN_IDENTITY=… NOTARIZE=1 ./scripts/make-app.sh
SIGN_IDENTITY=… NOTARIZE=1 ./scripts/make-dmg.sh   # the DMG around it
```

## Checking a release

```sh
spctl -a -vv -t exec /Applications/Hue.app      # accepted, source=Notarized Developer ID
xcrun stapler validate /Applications/Hue.app     # The validate action worked!
codesign -dv --verbose=2 /Applications/Hue.app   # Authority=Developer ID Application: …, Runtime flag
xcrun stapler validate Hue-<version>-macOS.dmg   # the DMG is stapled too
```
