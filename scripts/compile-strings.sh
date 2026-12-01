#!/bin/sh
# Compiles the String Catalog into the .lproj folders that SwiftPM bundles with HueCore.
#
#   ./scripts/compile-strings.sh
#
# Run it after editing Sources/HueCore/Localizable.xcstrings and commit the result. The compiled files are
# checked in because not every SwiftPM build system compiles .xcstrings (the native one copies it as is);
# LocalizationTests fails when they are out of date.
set -eu
cd "$(dirname "$0")/.."
OUT=Sources/HueCore/Resources
rm -rf "$OUT"/*.lproj
xcrun xcstringstool compile Sources/HueCore/Localizable.xcstrings --output-directory "$OUT"
ls -d "$OUT"/*.lproj
