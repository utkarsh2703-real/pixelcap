#!/bin/bash
# Builds dist/PixelCap.app. Usage: make-app.sh <version>
set -euo pipefail
cd "$(dirname "$0")/.."
version="${1-0.0.0}"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "invalid version: $version" >&2; exit 1; }
app="dist/PixelCap.app"

swift build -c release --product PixelCap
binary="$(swift build -c release --show-bin-path)/PixelCap"
Scripts/make-icons.sh

# Or files removed since the last build would stay in the app.
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/Fonts" "$app/Contents/Resources/Art"
cp "$binary" "$app/Contents/MacOS/PixelCap"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/Fonts/*.ttf "$app/Contents/Resources/Fonts/"
cp Resources/Art/*.png "$app/Contents/Resources/Art/"
cp Resources/OFL.txt LICENSE dist/AppIcon.icns "$app/Contents/Resources/"
plutil -replace CFBundleShortVersionString -string "$version" "$app/Contents/Info.plist"
plutil -replace CFBundleVersion -string "$version" "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
echo "Built $app ($version)"
