# One wind over the rooftops

All coordinates are native pixels, measured from the upper left. Use the integer clock at 8 Hz and hold each drawing until the next step. At rest use tick 0. Keep the two pages on separate elapsed ticks so returning to a page resumes its own picture. Freeze motion whenever the page is hidden or the panel is in transit. Respect Reduce Motion and Low Power Mode.

## Rooftop

Lay the opaque sky under a 640 × 320 window into the repeating 1,280 px cloud strip. Start at column (4 × tick) modulo 1,280. The clouds cross in front of the disc, moving left by 16 pt per second. The fixed city covers them. Discard the top and bottom eight rows. Put the current 298 × 298 VOLT artboard at (171, −4) in the visible 640 × 304 scene. Keep the original reaction translation, effects and banners above this composition.

Use each original pose for frame 0 and the corresponding five numbered PNGs for frames 1 through 5. Divide the tick by the hold time, round down and take the remainder modulo six. The shoulder stays anchored. A ripple travels toward the split ends with the underside lagging slightly. Each pose keeps its own weight.

| Pose | Ticks per drawing | Cycle | Intent |
|---|---:|---:|---|
| Holding | 2 | 1.5 s | Relaxed rhythm of the approved sample |
| Charging | 1 | 0.75 s | Fast snap beneath the raised bolt |
| Low | 3 | 2.25 s | Smaller, slower lift |
| Hot | 2 | 1.5 s | Short ripple clear of the flames |

The sun, moon, skyline, lights, roof, neck, armour, face, hands, bolt, sparks and flames have no animation of their own. The time-of-day transition can crossfade complete backdrops with the same cloud offset. VOLT remains a separate layer.

## Lab

Use all 640 × 156 pixels. Stack lab-sky, lab-clouds and lab-front. The strip starts at (2 × tick) modulo 1,280, an 80-second circuit. The shorter step keeps the view through the small windows calm. Add the three crops in the order below, without scaling. Coordinates and frame holds are also in wind-values.json.

| Detail | Origin | Size | Frames | Ticks per drawing | Cycle |
|---|---|---|---:|---:|---:|
| Cape | 198, 36 | 77 × 58 | 6 | 2 | 1.5 s |
| Bubbles | 383, 1 | 31 × 41 | 8 | 2 | 2 s |
| Wave | 22, 84 | 70 × 31 | 8 | 1 | 1 s |

The cape follows the holding rhythm. The flask releases a small square as the highest bubble shrinks away. The cyan trace moves left by about one peak spacing per second inside the monitor. The instrument case, buttons, flask, liquid, tubes, worktop and scientist stay still. No motion extends into the reading area below the illustration.

## Review

The four scene previews use holding to compare the skies. The four pose previews pair holding with morning, charging with afternoon, low with evening and hot with night. The morning and holding previews therefore show the same sequence. The lab preview shows all tracks together. Lossless WebP preserves the original colour samples at 125 ms per frame.

Read the cloud boards from top to bottom at ticks 0, 80, 160, 240 and 319. Read the six cape drawings left to right at 2× in their visible scene crop. The lab boards magnify each crop at 4× on its moving background. Only the art folder counts toward the runtime budget.
