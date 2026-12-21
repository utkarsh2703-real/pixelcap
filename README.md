# PixelCap

A pixel-art menu bar app that looks after your MacBook's battery. It keeps the charge limit at 80%, learns when you spend long stretches away from the charger, and raises the limit ahead of them.

- **AUTO** picks a limit from 80% to 100% and tells you why. It stays at 80% until it has seen 10 weekdays (or 4 weekend days).
- **MANUAL** uses the limit you choose: 10% to 100% in steps of 5. Limits below 80% work on macOS 27 only and use a small root helper, installed once after macOS asks for your admin password (because macOS's own setting stops at 80%).
- **OFF** hands charging back to macOS.
- **TOP UP TO 100%** charges fully once, then goes back to your limit.

Turn on **REMINDERS** in the **···** menu and PixelCap tells you to plug in when a heavy stretch is coming and your battery won't cover it, when the battery drops to 20%, and when a top up is done.

The panel stars VOLT, who reacts to your battery on a rooftop that changes from morning to afternoon, evening and night with your clock. While the panel is open, clouds drift by and VOLT's cape flies in the wind.

Curious how AUTO decides? Open the **···** menu and choose **FOR THE NERDS** to see what it has recorded and the sums behind its pick, with graphs of your last four weeks.

Your usage history stays on your Mac. PixelCap goes online only to check GitHub for a new version once a day.

## Requirements

An Apple silicon MacBook on macOS 26.4 or later. Tested only on macOS 27.2.1 (MacBook Air M4).

## Install

1. Download the latest `PixelCap-<version>.dmg` from [Releases](https://github.com/utkarsh2703-real/pixelcap/releases/latest), open it and drag PixelCap to Applications.
2. Open PixelCap. macOS blocks it the first time because the app isn't notarized.
3. Go to System Settings > Privacy & Security, scroll down and click **Open Anyway**.

## Update

When there's a new version, an **UPDATE** button appears at the top of the panel. Click it and PixelCap installs the update and reopens. It only accepts updates signed with the developer's key.

## Uninstall

Choose **OFF** in PixelCap first. Dragging the app to the Trash while a limit is on leaves that limit in place. Then quit PixelCap.

If you ever set a limit below 80%, remove the helper before trashing the app. In Terminal, run this (with your own path if PixelCap isn't in Applications) and check it says `Helper removed.`:

```
/Applications/PixelCap.app/Contents/MacOS/PixelCap --restore
```

Then trash PixelCap.

From the source folder, `Scripts/uninstall.sh` restores charging, removes the helper if it was installed, and lists what to trash.

If PixelCap is already gone, turn the limit off in System Settings > Battery > (i) next to Charging; `Scripts/uninstall.sh` also prints the command to remove the helper if it's still there.

## Good to know

- macOS enforces the limit, so it holds while PixelCap is closed. Quitting leaves it at 80% (AUTO) or your chosen value (MANUAL).
- PixelCap turns off Apple's Optimized Battery Charging while it's in control, because the two would compete. OFF restores it.
- macOS may charge to 100% now and then to recalibrate. While plugged in, it drains down to a lower limit and may take a few minutes to apply a new limit below 80%.
- PixelCap uses a private macOS interface. If an update changes it, PixelCap shows `UNSUPPORTED MACOS VERSION` and changes nothing.

## Build

Needs only the Command Line Tools (`xcode-select --install`).

```
make test
make dmg VERSION=1.0.0
```

To render screenshots of the panel: `PIXELCAP_SNAPSHOTS=/some/folder swift test`.

## Credits

- [charlie0129/batt](https://github.com/charlie0129/batt) (GPL-2.0), for documenting how charge limits work on macOS 27. No code from it is used.
- Silkscreen font by Jason Kottke (SIL OFL 1.1, see `Resources/OFL.txt`).

PixelCap is released under the MIT License.
