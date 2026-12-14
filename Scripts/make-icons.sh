#!/bin/bash
# Writes the app icon to dist/AppIcon.icns.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p dist
iconutil -c icns Design/Icons/AppIcon.iconset -o dist/AppIcon.icns
