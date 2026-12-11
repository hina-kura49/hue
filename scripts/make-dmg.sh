#!/bin/sh
# Wraps build/Hue.app (from scripts/make-app.sh) in build/Hue-<version>-macOS.dmg: opening the DMG shows Hue
# on the left, an Applications link on the right and an arrow with "drag to Applications" in between.
#
#   ./scripts/make-dmg.sh                                   # unsigned DMG (fine for local tests)
#   SIGN_IDENTITY="Developer ID Application: …" ./scripts/make-dmg.sh   # also sign the DMG
#   SIGN_IDENTITY=… NOTARIZE=1 ./scripts/make-dmg.sh        # also notarize and staple it (NOTARY_*, docs/signing.md)
#
# The layout comes from scripts/dmg/settings.py and Resources/dmg/background{,@2x}.png. It is built with
# dmgbuild, which writes Finder's .DS_Store directly (no Finder or AppleScript), so it also works on CI.
# dmgbuild is taken from PATH, or installed (pinned) into build/.dmgbuild-venv on first use.
#
# Output: build/Hue-<version>-macOS.dmg and its .sha256.
set -eu
cd "$(dirname "$0")/.."

DMGBUILD_VERSION="2.0.0"
VERSION="$(sed -n 's/^VERSION="\(.*\)"/\1/p' scripts/make-app.sh)"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
NOTARIZE="${NOTARIZE:-0}"
APP=build/Hue.app
DMG="build/Hue-$VERSION-macOS.dmg"

[ -d "$APP" ] || { echo "$APP not found: run ./scripts/make-app.sh first" >&2; exit 1; }

if command -v dmgbuild >/dev/null 2>&1; then
  DMGBUILD=dmgbuild
else
  VENV=build/.dmgbuild-venv
  if [ ! -x "$VENV/bin/dmgbuild" ]; then
    python3 -m venv "$VENV"
    "$VENV/bin/pip" install --quiet --disable-pip-version-check "dmgbuild==$DMGBUILD_VERSION"
  fi
  DMGBUILD="$VENV/bin/dmgbuild"
fi

rm -f "$DMG" "$DMG.sha256"
"$DMGBUILD" -s scripts/dmg/settings.py -D app="$APP" -D root="$PWD" "Hue" "$DMG"

if [ "$SIGN_IDENTITY" != "-" ]; then
  codesign --force --timestamp --sign "$SIGN_IDENTITY" "$DMG"
  codesign --verify --verbose=2 "$DMG"
fi
if [ "$NOTARIZE" = 1 ]; then
  # The app inside is already stapled by make-app.sh; this staples the DMG itself, so it opens offline too.
  [ "$SIGN_IDENTITY" != "-" ] || { echo "NOTARIZE=1 needs SIGN_IDENTITY (a Developer ID Application identity)" >&2; exit 1; }
  ./scripts/signing/notarize.sh "$DMG"
  xcrun stapler staple "$DMG"
  xcrun stapler validate "$DMG"
  spctl -a -vv -t open --context context:primary-signature "$DMG" 2>&1 | tee /dev/stderr | grep -q "source=Notarized Developer ID"
fi
(cd build && shasum -a 256 "$(basename "$DMG")" > "$(basename "$DMG").sha256")

echo "$DMG"
