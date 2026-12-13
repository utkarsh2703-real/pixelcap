#!/bin/bash
# Stops PixelCap and restores normal charging. Deletes nothing itself.
set -euo pipefail
pkill -x PixelCap || true
sleep 1
/Applications/PixelCap.app/Contents/MacOS/PixelCap --restore
echo "Now drag these to the Trash:"
echo "  /Applications/PixelCap.app"
echo "  $HOME/Library/Application Support/PixelCap"
echo "If PixelCap is still in System Settings > General > Login Items, remove it there."
