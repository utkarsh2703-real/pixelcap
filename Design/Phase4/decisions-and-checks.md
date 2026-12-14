# Phase 4 review

The approved morning and evening sky artwork was composited with the existing city. Afternoon retains the high sun from the day source with selected windows dimmed. Night is the original file. The panel studies use fictional Phase 3 examples and the unmodified sprite assets. The hot example shows a high temperature while holding at the limit. These are design composites.

## File checks

All four PNGs decoded at 640 × 320, RGB 8-bit, no alpha, sRGB IEC61966-2.1. Each is below 250,000 bytes.

| Scene | Bytes |
|---|---:|
| Morning | 130,313 |
| Afternoon | 225,753 |
| Evening | 129,382 |
| Night | 209,476 |

A binary comparison confirmed that night is identical to the repository original. Verified 16 full panels at 640 × 1032 and four 640 × 1520 strips of five visible scenes each.

## Alignment and legibility

Reviewed red/cyan channel overlays against the day source. No visible displacement of the foreground buildings, spires, rail posts or floor line. Differences appear in the sky, distant haze, edge lighting and window fills. The original night scene has cooler, thinner rail highlights. This was a visual registration check, not a claim that every edge pixel has the same value.

Reviewed all four poses against each sky at panel scale. The silhouette and visor stay distinct. The fine orange flame edges blend most with evening and the lime sparks have less separation from the afternoon sun. Keep the original dark contours. The main colour cues stay visible above the banner zone.

Phase 3 draws opaque fills against a constant dark outline. Calculated sRGB relative luminance contrast against #091633 for each fill, so these ratios apply across all four skies.

| Fill | Contrast |
|---|---:|
| App cyan #46F4FF | 13.32:1 |
| Brief cyan #45F3FF | 13.22:1 |
| Lime #A6F21A | 13.06:1 |
| Orange #FFB01F | 9.78:1 |
| Red #FF4655 | 5.33:1 |

Keep the app cyan. These measurements cover fill against outline, not every sprite pixel against the sky.

## Halfway frames

- Morning to afternoon shows a pale left disc and a second high disc. The towers stay fixed.
- Afternoon to evening has the strongest colour shift. Blue mixed with yellow briefly makes the right disc look greenish.
- Evening to night shows the dim right sun alongside the central moon. The rails cool in place.
- Night to morning shows a subdued left sun as the central moon disappears.

The recommended 600 ms fade shortens the overlap without eliminating it. The boards show sRGB channel blends. The live compositor may blend differently. Real-time motion, wake behaviour, Reduce Motion, CPU usage and every animated reaction frame were not tested in the app. No app code is included.
