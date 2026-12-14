# PixelCap · Four times on the rooftop

Read comparison.png from left to right. Each scene uses the holding pose so the light and skyline can be compared directly. Only the four files in art/ are runtime artwork.

## Local clock and palette

Start times are inclusive. The Mac’s local clock selects the scene, with night continuing through midnight. No location, solar calculations or network access. The swatches below are samples from the supplied sRGB artwork, in order from upper sky through the disc, horizon, near tower and roof.

| Period | Local hours | Representative colours | Visual cue |
|---|---|---|---|
| Morning | 07:00–12:00 | #3AEAD4 · #FCF5A2 · #FCB890 · #1D2C70 · #06143D | Pale sun behind the left rooftops, mint sky and peach haze |
| Afternoon | 12:00–17:00 | #0687FD · #FDF69C · #FDB778 · #1D2C70 · #06143D | High central sun, blue sky and fewer lit windows |
| Evening | 17:00–21:00 | #70197D · #FED733 · #FB6E0C · #391D59 · #150D30 | Gold sun behind the right towers, plum shadows and warm windows |
| Night | 21:00–07:00 | #101644 · #A1F6FC · #225FD0 · #0C113A · #06153D | Cyan moon and rails against deep blue |

## Placement

Use the entire 640 × 320 source at 320 × 160 pt. Centre crop 8 source pixels from each horizontal edge at top and bottom. The visible rectangle starts at panel (0,44) pt and ends before y 196. Keep the camera, tower positions, rooftop and railings fixed. Preserve hard edges at native scale. Do not tint the panel, sprite or effects with the sky.

Draw one 298 × 298 VOLT artboard at panel (85.5,42) pt at 2×, then Phase 3 effects, then banners. Keep the scene clip. The banner may hide the lowest 32 pt. The side skies carry the time cue above that strip. Keep the existing #091633 effect outline at 1.5 pt, or 1 pt for the helmet glint.

## Change of light

At a normal boundary with the panel visible, keep the outgoing scene opaque and fade the incoming scene over it for 600 ms using ease-in-out (0.42, 0, 0.58, 1). Release the outgoing layer at completion. VOLT stays on one independent layer. Never fade two copies of the whole panel.

A two-second fade holds the two discs together too long. The shorter curve moves quickly through the middle while easing at both ends. Each storyboard reads top to bottom at 0%, 25%, 50%, 75% and 100% incoming opacity. These are blend fractions, not equal time intervals.

With Reduce Motion, switch instantly. If enabled during a fade, finish immediately. On wake, initial display, reopening, time-zone change or clock correction, cancel any stale transition and show the current period directly. Skip missed periods. If hidden, do no animation work. Recompute the next local boundary when needed. No periodic frame updates or idle animation.
