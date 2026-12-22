<div align="center">

<img src="docs/images/icon.png" width="112" alt="">

# PixelCap

**A pixel-art menu bar app that learns when you're away from the charger<br>and sets your MacBook's charge limit for you.**

[![Latest release](https://img.shields.io/github/v/release/utkarsh2703-real/pixelcap?label=release&color=46f4ff&labelColor=121833)](https://github.com/utkarsh2703-real/pixelcap/releases/latest)
[![CI](https://github.com/utkarsh2703-real/pixelcap/actions/workflows/ci.yml/badge.svg)](https://github.com/utkarsh2703-real/pixelcap/actions/workflows/ci.yml)
[![MIT License](https://img.shields.io/badge/license-MIT-a6f41e?labelColor=121833)](LICENSE)

### [Download for Mac](https://github.com/utkarsh2703-real/pixelcap/releases/latest)

Free and open source. Apple silicon, macOS 26.4 or later.

<img src="docs/images/panel.gif" width="320" alt="The PixelCap panel through a day: holding at 80% in the morning, on battery in the afternoon, charging to 95% in the evening before a busy day, and low at night">

</div>

Lithium-ion batteries wear faster when they sit full. PixelCap keeps yours at 80%, learns when you spend long stretches unplugged, and raises the limit ahead of them. The panel always says why the limit is what it is.

## Modes

| | |
|---|---|
| **AUTO** | Picks a limit from 80% to 100% from your routine. It stays at 80% until it has seen 10 weekdays (or 4 weekend days). |
| **MANUAL** | Holds the limit you choose, from 10% to 100% in steps of 5. |
| **OFF** | Hands charging back to macOS. |
| **TOP UP TO 100%** | Charges fully once, then goes back to your limit. |

Limits below 80% suit a MacBook that stays plugged in, such as a home server. They need macOS 27 and a [small helper](#limits-below-80).

## A look around

| Your own limit | What it learned | Your last four weeks |
|:---:|:---:|:---:|
| <img src="docs/images/manual.png" width="250" alt="MANUAL mode holding the battery at 40%"> | <img src="docs/images/findings.png" width="250" alt="For the Nerds findings: AUTO's pick, learning progress, next heavy period and busiest days"> | <img src="docs/images/graphs.png" width="250" alt="For the Nerds graphs: daily drop, average drop by weekday and hours unplugged"> |

<sub>Screenshots use made-up data.</sub>

- **VOLT**, the robot on the rooftop, reacts to your battery. The city changes from morning to afternoon, evening and night with your clock.
- **FOR THE NERDS**, in the **···** menu, shows what AUTO has recorded and the sums behind its pick.
- **REMINDERS**, also in the menu and off by default, tell you to plug in before a heavy stretch your battery won't cover, when the battery drops to 20%, and when a top up is done.

## Install

1. Download `PixelCap-<version>.dmg` from the [latest release](https://github.com/utkarsh2703-real/pixelcap/releases/latest), open it and drag PixelCap to Applications.
2. Open PixelCap. macOS blocks it the first time because the app isn't notarized.
3. Go to **System Settings > Privacy & Security**, scroll down and click **Open Anyway**.

PixelCap has been tested only on macOS 27.2.1 (MacBook Air M4).

**Updates:** when there's a new version, an **UPDATE** button appears at the top of the panel. Click it and PixelCap installs the update and reopens.

## Uninstall

1. Choose **OFF** in PixelCap. Trashing the app while a limit is on leaves that limit in place.
2. Quit PixelCap.
3. If you ever set a limit below 80%, remove the helper. Run this in Terminal (with your own path if PixelCap isn't in Applications) and check it says `Helper removed.`:

   ```
   /Applications/PixelCap.app/Contents/MacOS/PixelCap --restore
   ```

4. Drag PixelCap to the Trash.

From the source folder, `Scripts/uninstall.sh` restores charging, removes the helper if it was installed, and lists what to trash.

If PixelCap is already gone, turn the limit off in System Settings > Battery > (i) next to Charging. `Scripts/uninstall.sh` also prints the command to remove the helper if it's still there.

## Good to know

- macOS enforces the limit, so it holds while PixelCap is closed. Quitting leaves it at 80% (AUTO) or your chosen value (MANUAL).
- PixelCap turns off Apple's Optimized Battery Charging while it's in control, because the two would compete. OFF restores it.
- macOS may charge to 100% now and then to recalibrate. While plugged in, it drains down to a lower limit and may take a few minutes to apply a new limit below 80%.
- PixelCap uses a private macOS interface. If a macOS update changes it, PixelCap shows `UNSUPPORTED MACOS VERSION` and changes nothing.

## Privacy and security

- Your usage history stays on your Mac. PixelCap goes online only to check GitHub for a new version and download the updates you ask for.
- It installs only updates signed with the developer's key.
- It needs no admin password unless you choose a limit below 80%.

### Limits below 80%

macOS's own setting stops at 80%, so going lower uses a small helper that runs as root. PixelCap explains this first, then macOS asks for your password once to install it.

The helper can do three things: report its version, set a limit from 10% to 79%, and remove itself. It doesn't check which app is asking, so any program running under your login could also change the low limit or remove the helper. It accepts no files or commands.

## Build

Needs only the Command Line Tools (`xcode-select --install`).

```
make test
make dmg VERSION=1.0.0
```

To render screenshots of the panel: `PIXELCAP_SNAPSHOTS=/some/folder swift test`.

Found a bug or have an idea? [Open an issue](https://github.com/utkarsh2703-real/pixelcap/issues).

## Credits

- [charlie0129/batt](https://github.com/charlie0129/batt) (GPL-2.0), for documenting how charge limits work on macOS 27. No code from it is used.
- Silkscreen font by Jason Kottke (SIL OFL 1.1, see `Resources/OFL.txt`).

PixelCap is released under the [MIT License](LICENSE).
