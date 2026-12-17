#!/bin/bash
# Zips and signs dist/PixelCap.app for the in-app updater. Usage: make-update.sh <version>
# The key comes from PIXELCAP_UPDATE_KEY, or from the login Keychain.
set -euo pipefail
cd "$(dirname "$0")/.."
version="${1-0.0.0}"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "invalid version: $version" >&2; exit 1; }
zip="dist/PixelCap-$version.zip"
key="${PIXELCAP_UPDATE_KEY:-$(security find-generic-password -s "PixelCap update key" -w)}"
unset PIXELCAP_UPDATE_KEY
ditto -c -k --keepParent dist/PixelCap.app "$zip"
PIXELCAP_UPDATE_KEY="$key" swift Scripts/sign-update.swift "$zip" dist/PixelCap.app/Contents/Info.plist
