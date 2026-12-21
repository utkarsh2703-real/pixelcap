#!/bin/bash
# Stops PixelCap and restores normal charging. Deletes nothing itself.
set -euo pipefail
status=0
pkill -u "$(id -u)" -x PixelCap || true
sleep 1
if [[ -x "/Applications/PixelCap.app/Contents/MacOS/PixelCap" ]]; then
  app="/Applications/PixelCap.app"
elif [[ -x "$HOME/Applications/PixelCap.app/Contents/MacOS/PixelCap" ]]; then
  app="$HOME/Applications/PixelCap.app"
else
  app=""
fi
if [[ -n "$app" ]]; then
  "$app/Contents/MacOS/PixelCap" --restore || status=$?
  echo "Now drag these to the Trash:"
  echo "  $app"
else
  echo "PixelCap.app not found in /Applications or $HOME/Applications."
  echo "Turn the limit off in System Settings > Battery > (i) next to Charging."
  echo "PixelCap may have turned off Optimized Battery Charging: check it there too."
  if [[ -e "/Library/PrivilegedHelperTools/com.pixelcap.helper" || -L "/Library/PrivilegedHelperTools/com.pixelcap.helper" || -e "/Library/LaunchDaemons/com.pixelcap.helper.plist" || -L "/Library/LaunchDaemons/com.pixelcap.helper.plist" ]]; then
    echo "The helper is still installed. Remove it with:"
    echo "  sudo launchctl bootout system/com.pixelcap.helper; sudo rm -f /Library/LaunchDaemons/com.pixelcap.helper.plist /Library/PrivilegedHelperTools/com.pixelcap.helper"
  fi
  echo "Now drag this to the Trash:"
fi
echo "  $HOME/Library/Application Support/PixelCap"
echo "If PixelCap is still in System Settings > General > Login Items, remove it there."
exit "$status"
