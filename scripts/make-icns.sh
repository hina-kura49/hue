#!/bin/sh
# Rebuilds Resources/AppIcon.icns and Resources/AppIcon.png from the Icon Composer document
# Resources/AppIcon.icon. Needs Icon Composer (Xcode 26+ or the standalone app) for `ictool`.
# The build itself (scripts/make-app.sh) only copies the committed .icns, so Xcode is not needed to build Hue.
#
#   ./scripts/make-icns.sh [OUT_DIR]     # default OUT_DIR: Resources
set -eu
cd "$(dirname "$0")/.."
OUT="${1:-Resources}"
ICTOOL="${ICTOOL:-}"
if [ -z "$ICTOOL" ]; then
  for app in "/Applications/Icon Composer.app" /Applications/Xcode*.app/Contents/Applications/"Icon Composer.app"; do
    [ -x "$app/Contents/Executables/ictool" ] && ICTOOL="$app/Contents/Executables/ictool" && break
  done
fi
[ -n "$ICTOOL" ] || { echo "ictool not found: install Icon Composer or set ICTOOL" >&2; exit 1; }
SET="$(mktemp -d)/AppIcon.iconset"
mkdir -p "$SET"
for s in 16 32 128 256 512; do
  "$ICTOOL" Resources/AppIcon.icon --export-image --output-file "$SET/icon_${s}x${s}.png" --platform macOS \
    --rendition Default --width "$s" --height "$s" --scale 1
  "$ICTOOL" Resources/AppIcon.icon --export-image --output-file "$SET/icon_${s}x${s}@2x.png" --platform macOS \
    --rendition Default --width "$s" --height "$s" --scale 2
done
iconutil -c icns "$SET" -o "$OUT/AppIcon.icns"
cp "$SET/icon_512x512@2x.png" "$OUT/AppIcon.png"
echo "$OUT/AppIcon.icns"
