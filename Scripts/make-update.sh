#!/bin/bash
# Zips and signs dist/PixelCap.app for the in-app updater. Usage: make-update.sh <version>
# The key comes from PIXELCAP_UPDATE_KEY, or from the login Keychain.
set -euo pipefail
cd "$(dirname "$0")/.."
zip="dist/PixelCap-${1:-0.0.0}.zip"
export PIXELCAP_UPDATE_KEY="${PIXELCAP_UPDATE_KEY:-$(security find-generic-password -s "PixelCap update key" -w)}"
ditto -c -k --keepParent dist/PixelCap.app "$zip"
swift Scripts/sign-update.swift "$zip" dist/PixelCap.app/Contents/Info.plist
