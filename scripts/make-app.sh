#!/bin/sh
# Builds a universal (arm64 + x86_64) build/Hue.app and a zipped release artifact.
#
#   ./scripts/make-app.sh            # universal, ad-hoc signed
#   ARCHS=native ./scripts/make-app.sh   # current architecture only (faster)
#   SIGN_IDENTITY="Developer ID Application: …" ./scripts/make-app.sh
#
# Output: build/Hue.app, build/Hue-<version>-macOS.zip and its .sha256.
set -eu
cd "$(dirname "$0")/.."

VERSION="1.1.0"
BUILD_NUMBER="${BUILD_NUMBER:-1}"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
ARCHS="${ARCHS:-universal}"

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

# Sign the helper first, then the app (ad-hoc unless SIGN_IDENTITY is set).
codesign --force --options runtime --timestamp=none --sign "$SIGN_IDENTITY" "$APP/Contents/MacOS/hue-helper"
codesign --force --options runtime --timestamp=none --sign "$SIGN_IDENTITY" "$APP"

ZIP="build/Hue-$VERSION-macOS.zip"
rm -f "$ZIP" "$ZIP.sha256"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
(cd build && shasum -a 256 "$(basename "$ZIP")" > "$(basename "$ZIP").sha256")

lipo -info "$APP/Contents/MacOS/Hue"
echo "$APP"
echo "$ZIP"
