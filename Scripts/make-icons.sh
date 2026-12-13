#!/bin/bash
# Writes the app icon to dist/AppIcon.icns.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p dist/AppIcon.iconset
swiftc Scripts/draw-icon.swift -o dist/draw-icon
dist/draw-icon dist/AppIcon.iconset
iconutil -c icns dist/AppIcon.iconset -o dist/AppIcon.icns
