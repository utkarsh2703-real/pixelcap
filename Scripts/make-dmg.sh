#!/bin/bash
# Packs dist/PixelCap.app into a disk image. Usage: make-dmg.sh <version>
set -euo pipefail
cd "$(dirname "$0")/.."
version="${1-0.0.0}"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "invalid version: $version" >&2; exit 1; }
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
cp -R dist/PixelCap.app "$stage/"
ln -s /Applications "$stage/Applications"
hdiutil create -quiet -volname PixelCap -srcfolder "$stage" -format UDZO -ov "dist/PixelCap-$version.dmg"
echo "Built dist/PixelCap-$version.dmg"
