#!/bin/sh
# Builds a universal (arm64 + x86_64) build/Hue.app and a zipped release artifact.
#
#   ./scripts/make-app.sh            # universal, ad-hoc signed
#   ARCHS=native ./scripts/make-app.sh   # current architecture only (faster)
#   SIGN_IDENTITY="Developer ID Application: …" ./scripts/make-app.sh   # hardened runtime + secure timestamp
#   SIGN_IDENTITY=… NOTARIZE=1 ./scripts/make-app.sh   # also notarize and staple (needs NOTARY_* , see docs/signing.md)
#   PRIVILEGED_HELPER=1 …   # bundle the optional SMAppService helper (signed builds only, docs/privileged-helper.md)
#
# Output: build/Hue.app, build/Hue-<version>-macOS.zip and its .sha256.
set -eu
cd "$(dirname "$0")/.."

VERSION="1.1.0"
BUILD_NUMBER="${BUILD_NUMBER:-1}"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
ARCHS="${ARCHS:-universal}"
NOTARIZE="${NOTARIZE:-0}"
PRIVILEGED_HELPER="${PRIVILEGED_HELPER:-0}"

if [ "$ARCHS" = "universal" ]; then
  swift build -c release --arch arm64 --arch x86_64 --product Hue
  swift build -c release --arch arm64 --arch x86_64 --product hue-helper
  BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)"
else
  swift build -c release --product Hue
  swift build -c release --product hue-helper
  BIN="$(swift build -c release --show-bin-path)"
fi

APP=build/Hue.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/Hue" "$APP/Contents/MacOS/Hue"
cp "$BIN/hue-helper" "$APP/Contents/MacOS/hue-helper"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# Translations (compiled from Sources/HueCore/Localizable.xcstrings by scripts/compile-strings.sh). Copied into the app itself so
# SwiftUI's Text("…"), which reads Bundle.main, finds them too.
cp -R Sources/HueCore/Resources/*.lproj "$APP/Contents/Resources/"
# The lock screen saver, installed by Hue › Desktop Widgets › Lock Screen.
ARCHS="$ARCHS" SIGN_IDENTITY="$SIGN_IDENTITY" ./scripts/make-saver.sh
cp -R build/Hue.saver "$APP/Contents/Resources/Hue.saver"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Hue</string>
  <key>CFBundleDisplayName</key><string>Hue</string>
  <key>CFBundleIdentifier</key><string>io.github.hina-kura49.hue</string>
  <key>CFBundleExecutable</key><string>Hue</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key><array>
    <string>en</string><string>ja</string><string>zh-Hans</string><string>zh-Hant</string><string>ko</string>
    <string>es</string><string>fr</string><string>de</string><string>pt-BR</string>
  </array>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>Hue uses the standard administrator prompt to change icons of apps owned by the system.</string>
  <key>NSHumanReadableCopyright</key><string>MIT License. Copyright (c) 2026 kura</string>
</dict></plist>
PLIST

# The optional privileged helper's launchd plist (off by default; see docs/privileged-helper.md).
if [ "$PRIVILEGED_HELPER" = 1 ]; then
  mkdir -p "$APP/Contents/Library/LaunchDaemons"
  cp Resources/signing/io.github.hina-kura49.hue.helper.plist "$APP/Contents/Library/LaunchDaemons/"
fi

# Sign nested code inside-out: the helper, then (already signed by make-saver.sh) Hue.saver, then the app.
# Ad-hoc unless SIGN_IDENTITY is set; a real identity also gets a secure timestamp, which notarization needs.
if [ "$SIGN_IDENTITY" = "-" ]; then TIMESTAMP=--timestamp=none; else TIMESTAMP=--timestamp; fi
codesign --force --options runtime "$TIMESTAMP" --identifier io.github.hina-kura49.hue.helper \
  --sign "$SIGN_IDENTITY" "$APP/Contents/MacOS/hue-helper"
codesign --force --options runtime "$TIMESTAMP" --entitlements Resources/signing/Hue.entitlements \
  --sign "$SIGN_IDENTITY" "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"

ZIP="build/Hue-$VERSION-macOS.zip"
rm -f "$ZIP" "$ZIP.sha256"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
if [ "$NOTARIZE" = 1 ]; then
  # Notarize the zip, staple the ticket to the app, then zip the stapled app again for the release.
  [ "$SIGN_IDENTITY" != "-" ] || { echo "NOTARIZE=1 needs SIGN_IDENTITY (a Developer ID Application identity)" >&2; exit 1; }
  ./scripts/signing/notarize.sh "$ZIP"
  xcrun stapler staple "$APP"
  xcrun stapler validate "$APP"
  spctl -a -vv -t exec "$APP" 2>&1 | tee /dev/stderr | grep -q "source=Notarized Developer ID"
  rm -f "$ZIP"
  ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
fi
(cd build && shasum -a 256 "$(basename "$ZIP")" > "$(basename "$ZIP").sha256")

lipo -info "$APP/Contents/MacOS/Hue"
echo "$APP"
echo "$ZIP"
