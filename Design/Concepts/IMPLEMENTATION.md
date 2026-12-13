# PixelCap · Sunrise and Moonrise

Implement the selected design in the native SwiftUI/AppKit app. Read CLAUDE.md for existing behavior. This brief supersedes the old visual design only. Paths below are relative to the repository root.

## Visual target

Open Design/Concepts/day-night.png first. Compare against 01-sunrise.png and 01-moonrise.png in that folder at 2×. Use day-night.html for spacing and typography. Its readings are samples. Build real controls with live data.

- Keep the 320 pt content width and aim for 516 pt height in the pictured state. Allow space for real messages. Use #121833 navy, Silkscreen, crisp pixel digits and symbols, cyan for Holding.
- Use a 44 pt header with the existing secondary actions accessible via the ellipsis. Below it place a 320 × 152 pt full-width rooftop scene, center-cropped. Center VOLT in a 149 pt square 5 pt above the bottom edge, preserving transparency.
- Show the live percentage beside status and limit, then a 20-segment meter with a white line at the actual active limit and stripes beyond it. Keep charge and limit distinct. Show health, cycles, temperature, Auto / Manual / Off and the top-up action. Preserve manual adjustments, Auto explanations, cancellation, login, quit, restoration, errors and missing-data states. Keep the simple menu bar icon.

## Scene and state

- Use Design/Concepts/sunrise.png from 07:00 until 19:00 local time and Design/Concepts/arena.png otherwise. These are the two approved scenes. Afternoon and sunset are future ideas. Refresh on display, while open at boundaries, after wake and on clock or time zone changes. Crossfade the background over two seconds unless Reduce Motion is enabled. No location access or network.
- Independently select Design/Mascots/Volt/{charging,holding,hot,low}.png using existing battery signals. Use holding as the neutral fallback. Keep actual status explicit. Do not invent temperature thresholds without documenting the choice.
- Bundle the six production PNGs in Resources and update Scripts/make-app.sh before signing. Verify resource loading in tests and the packaged app. Keep mockup screenshots out of the bundle.

## Verification

Preserve charging policy and system settings. Test both sides of 07:00 and 19:00 with injected times. Run make test and build the app. Render native screenshots for both scenes with the same sample data as the reference, plus Manual, Off, low, hot, charging and 100%. Check for clipping, contrast and missing assets. Show the screenshots and report tests and any differences before replacing the installed app. Do not install, publish or push yet.
