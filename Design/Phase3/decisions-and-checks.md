# Decisions and validation

## Design decisions

- Keep all four existing VOLT images byte-for-byte unchanged. The art folder is deliberately empty. The small rectangle grids in the spec and JSON are the only additional drawing primitives. No extra sprite memory, timeline bitmap cache or animated canvas is required.
- Reserve the side lanes for effects. Only the glint touches VOLT. A 1.5 pt navy keyline separates accents from the sun. The compact helmet mark gets a 1 pt keyline. No decorative colour implies a different battery state.
- Five families cover seven triggers. The full and tiny Victory share a paired star gesture. Power surge and its tiny version use a common bolt mask. Paired chevrons and their third neighbour move as a single stack. Shapes appear once and disappear once, without repeated flashing. Tremble is positional only.
- Treat the first opening backlog separately from later event deliveries. A waiting banner is never sacrificed to preserve the one-reaction allowance. A banner without a simultaneous reaction remains useful. Follow the existing queue's equal-rank pairs.
- The 120 ms connection swap is an illustrative handoff time. Use the actual pose-change time in production. The stable hot and low registration samples demonstrate layout. A transition into a warning pose uses the cancellation rule.
- The only opening delay is measured from landing. There is no fixed icon-click deadline. Use the app's actual presentation completion and its existing Phase 2 banner clock.

## Boundaries of verification

The shipped PNGs contain scattered alpha values below 5/255 outside the visible sprite. Visible bounds use alpha at least 5/255 to match the supplied clearances. No original pixels were cleaned, redrawn or shifted relative to their own artboard. The normal scene clip still applies to that near-transparent fringe. The tested helmet rectangles are inside the metal face, including their outlines.

This is a static handoff. Runtime queue delivery, onset latency, perceptual timing on different displays, power use and memory in the eventual SwiftUI implementation have not been measured. No future backdrop artwork was supplied or simulated. The current two backdrops and the independent fill-to-outline contrast were checked.


## Geometry and colour results

Checked 18,348 integer-millisecond samples, including endpoints, across every motion and all four pose tracks. Minimum top inset 1 pt, minimum floor clearance 8.5 pt. Side effects retain at least 1 pt to the entire sprite rectangle. Lowest Eureka effect edge y 114.5 pt. The complete helmet test boxes have minimum alpha 252/255.

| Pose | Glow | Fill versus ink contrast |
|---|---|---|
| holding | #46F4FF | 13.32:1 |
| charging | #A6F21A | 13.06:1 |
| low | #FF4655 | 5.33:1 |
| hot | #FFB01F | 9.78:1 |

Sampled the day sun at source pixel (330,90), #FDF69C. Contrast to #091633 is 16.04:1. [Both backdrops and all four helmet registrations](glow-check.png). The colour check isolates the scene. It does not present battery data.

## Synthetic fixtures

| Variant | Pose | Charge | Cap | Mode |
|---|---|---|---|---|
| 01 | low | 17% | OFF | OFF |
| 02 | holding | 85% | 85% | MANUAL |
| 03 | holding | 80% | 80% | AUTO |
| 04 | holding | 91% | 80% | AUTO |
| 05 | holding | 85% | 85% | MANUAL |
| 06 | charging | 67% | 100% | TOP UP |
| 07 | charging | 62% | 95% | AUTO |

All examples use fictional 96% health and 127 cycles. Temperatures are 29.5°C holding, 32.5°C charging, 28.5°C low and 41.5°C hot. The second Victory row, glow check and extra storyboards are scene-only studies. The 91% victory example deliberately shows a later reading after a completed top-up. No usage history or settings were used.

## Export audit

Checked all 70 scene crops across nine boards against the serialized frame records, including both Victory rows. All seven night peak crops match their 640 × 1032 px panels byte for byte after PNG decoding. Re-rendered both peak backdrops for every variant. Compared key times, offsets, masks and sampled positions with the Markdown tables. Longest trigger-to-rest timeline is 960 ms. No new VOLT files or sprites were produced.
