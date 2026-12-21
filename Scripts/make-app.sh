#!/bin/bash
# Builds dist/PixelCap.app. Usage: make-app.sh <version>
set -euo pipefail
cd "$(dirname "$0")/.."
version="${1-0.0.0}"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "invalid version: $version" >&2; exit 1; }
app="dist/PixelCap.app"

swift build -c release --product PixelCap
swift build -c release --product PixelCapHelper
bin_path="$(swift build -c release --show-bin-path)"
binary="$bin_path/PixelCap"
helper="$bin_path/PixelCapHelper"
Scripts/make-icons.sh

# Or files removed since the last build would stay in the app.
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Helpers" "$app/Contents/Resources/Fonts" "$app/Contents/Resources/Art"
cp "$binary" "$app/Contents/MacOS/PixelCap"
cp "$helper" "$app/Contents/Helpers/PixelCapHelper"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/Fonts/*.ttf "$app/Contents/Resources/Fonts/"
cp Resources/Art/*.png "$app/Contents/Resources/Art/"
cp Resources/OFL.txt LICENSE dist/AppIcon.icns "$app/Contents/Resources/"
plutil -replace CFBundleShortVersionString -string "$version" "$app/Contents/Info.plist"
plutil -replace CFBundleVersion -string "$version" "$app/Contents/Info.plist"
codesign --force --sign - "$app/Contents/Helpers/PixelCapHelper"
helper_hash="$(shasum -a 256 < "$app/Contents/Helpers/PixelCapHelper" | cut -d" " -f1)"
plutil -insert PixelCapHelperSHA256 -string "$helper_hash" "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict --deep "$app"
echo "Built $app ($version)"
