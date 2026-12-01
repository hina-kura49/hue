#!/bin/sh
# Builds build/Hue.saver, the lock screen saver (a ScreenSaverView bundle).
#
#   ./scripts/make-saver.sh                # universal, ad-hoc signed
#   ARCHS=native ./scripts/make-saver.sh   # current architecture only (faster)
#   SIGN_IDENTITY="Developer ID Application: …" ./scripts/make-saver.sh
#
# SwiftPM can't build .saver bundles, so it builds the HueSaver dynamic library and this script wraps it in a
# bundle. The bundle loader only needs a Mach-O it can dlopen and an NSPrincipalClass.
set -eu
cd "$(dirname "$0")/.."

VERSION="1.2.0"
BUILD_NUMBER="${BUILD_NUMBER:-1}"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
ARCHS="${ARCHS:-universal}"

if [ "$ARCHS" = "universal" ]; then
  swift build -c release --arch arm64 --arch x86_64 --product HueSaver
  BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)"
else
  swift build -c release --product HueSaver
  BIN="$(swift build -c release --show-bin-path)"
fi

SAVER=build/Hue.saver
rm -rf "$SAVER"
mkdir -p "$SAVER/Contents/MacOS" "$SAVER/Contents/Resources"
cp "$BIN/libHueSaver.dylib" "$SAVER/Contents/MacOS/Hue"
install_name_tool -id "@loader_path/Hue" "$SAVER/Contents/MacOS/Hue" 2>/dev/null || true
# Translations: the saver reads them from its own bundle (HueL10n.bundle).
cp -R Sources/HueCore/Resources/*.lproj "$SAVER/Contents/Resources/"
for f in Resources/saver/thumbnail.png Resources/saver/thumbnail@2x.png; do
  [ -f "$f" ] && cp "$f" "$SAVER/Contents/Resources/"
done
cat > "$SAVER/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Hue</string>
  <key>CFBundleDisplayName</key><string>Hue</string>
  <key>CFBundleIdentifier</key><string>io.github.hina-kura49.hue.saver</string>
  <key>CFBundleExecutable</key><string>Hue</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key><array>
    <string>en</string><string>ja</string><string>zh-Hans</string><string>zh-Hant</string><string>ko</string>
    <string>es</string><string>fr</string><string>de</string><string>pt-BR</string>
  </array>
  <key>CFBundlePackageType</key><string>BNDL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>NSPrincipalClass</key><string>HueSaverView</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHumanReadableCopyright</key><string>MIT License. Copyright (c) 2026 kura</string>
</dict></plist>
PLIST

# Hardened runtime; a real identity also gets a secure timestamp (needed for notarization of Hue.app).
if [ "$SIGN_IDENTITY" = "-" ]; then TIMESTAMP=--timestamp=none; else TIMESTAMP=--timestamp; fi
codesign --force --options runtime "$TIMESTAMP" --sign "$SIGN_IDENTITY" "$SAVER"
codesign --verify --strict "$SAVER"
echo "$SAVER"
