# PixelCap · Phase 3 · VOLT reactions

Design handoff • seven variants • five families • zero sprite replacements

| ID | Trigger | Gesture | Total ms | Peak ms |
|---|---|---|---|---|
| 01 | batteryLow | Power struggle | 720 | 220 |
| 02 | updated | System upgrade | 900 | 560 |
| 03 | learned | Eureka | 800 | 320 |
| 04 | topUpCompleted | Victory | 960 | 360 |
| 05 | limitReached | Tiny victory | 480 | 240 |
| 06 | topUpStarted | Power surge | 420 | 200 |
| 07 | chargerConnected | Tiny power surge | 300 | 160 |

## Coordinates and drawing order

The 320 × 516 pt panel has origin at top left. Right and down are positive. All positions below are panel points unless explicitly marked px. Clip to the existing scene [0,320) × [44,196). Keep the 149 × 149 pt transparent sprite at (85.5,42) plus the current offset. This places its artboard bottom at y 191. Preserve 298 × 298 source pixels and original alpha. Never centre on the alpha bounds. No stretching, rotation, scale change, or substitute pose.

Draw backdrop, live pose, effects, then the existing banner layer. Keep all Phase 3 decoration out of input and accessibility routing. Keep numbers, labels, controls and menu bar untouched. All effects are opaque during the specified half-open interval and absent otherwise. Use the current pose's one solid accent at each frame, including on the exact swap frame. No additional white highlights, fades, blur, audio or flashing cycles.

Use straight-line interpolation between adjacent elapsed-time keys, cubic-bezier(0,0,1,1). Snap final edges to the nearest 0.5 pt, ties toward positive infinity. Keys with identical values are holds. Use elapsed time and skip missed samples. Do not advance a frame counter, loop, or wake the app while idle. Sprite rows list absolute offsets from rest, never cumulative deltas. Draw the grid at the specified point before adding its outside outline. Effects other than the glint stay in panel coordinates.

## Dispatch and visibility

1. Use the existing single destructive takeEvent consumer. Never read the queue while hidden. On an animated opening, start the one-shot gate from the actual Genie landing, when the live panel replaces the snapshot. Wait 240 ms for the meter reveal. Do not use a timer from the icon click. A reversed or cancelled opening invalidates the gate. A panel already open and settled has 0 ms additional delay. If motion is suppressed, the functional banner can display as soon as the main panel is ready.
2. Require the visible main page, closed menu and no error. At the first eligible gate drain to nil synchronously, with one consumer and a reentrancy guard. Skip silent events without spending the opening allowance. Select only the first eligible reaction. Discard all other pending reactions. Preserve every learned banner in delivery order. Never treat notifications caused by the drain itself as new events.
3. For genuinely new arrivals while settled, use the same ranked drain per delivery batch. If idle, the first eligible new event starts immediately. Do not replay old items. While a reaction runs, ignore equal or lower priority. A higher-priority eligible event cuts directly to its own 0 ms frame and cancels all old tracks. Silent events never interrupt. No wait for a closing animation. Do not cap fresh events to one per opening.
4. Every learned item still goes through Phase 2's banner queue. An opening-backlog milestone gets Eureka only if it won that opening's reaction. A fresh learned event while idle can earn its own Eureka. If it outranks an active reaction, it replaces it when its banner can start. A learned item ignored during a higher or equal rank reaction keeps its banner only. If a previous banner occupies the slot, serialize banners and drop any blocked extra Eureka. Never start a star late on a banner already showing. Preserve waiting banners until the slot is available. Only one visible banner at a time. Keep pending banners across panel closes within the run. Do not replay a banner that was visible.
5. On Eureka, start both clocks in the same presentation. The existing Phase 2 layer occupies x 0, y 164, w 320, h 32. It enters over 160 ms, holds 3000 ms and leaves over 120 ms independently of the 800 ms reaction. Do not extend the reaction or change the established banner animation. An error immediately wins the slot. Other control and status behaviour remains unchanged.
6. On panel close, menu open, leaving main or error, clear all reaction shapes and translations synchronously. Cancel any pending visual start for the interrupted reaction. Snap to the live pose. Never resume interrupted playback. Preserve unseen milestones. If events arrive during a temporarily blocked page, defer taking until eligible and let the backend expire stale events.
7. Reduce Motion or Low Power Mode removes all decorative playback immediately, including still effects. Keep Phase 2's message static for its existing 3000 ms. Consume the reaction opportunity and never catch up on mode exit. No new timers beyond one-shot presentation scheduling.

### Priority, highest first

| Rank | Events | Result |
|---|---|---|
| 0 | batteryLow | 01 |
| 1 | updated | 02 |
| 2 | learned | 03 plus existing banner |
| 3 | topUpCompleted | 04 |
| 4 | limitReached | 05 |
| 5 | topUpStarted / topUpCancelled | 06 / silent |
| 6 | chargerConnected / chargerDisconnected | 07 / silent |
| 7 | limitApplied including OFF | silent |

Cancellation already changes the button and meter. Disconnection has a live status and pose. Confirming a limit is routine feedback. Those three events add no visual track. Use backend eligibility and expiry exactly as delivered. Do not infer a time of occurrence from the panel's current reading.

## Pose changes and footing

First update the live sprite. Entering hot immediately ends any running decoration. Entering low ends it unless the current track is 01. Otherwise evaluate the new pose's row at the same elapsed millisecond, recolour every effect and relocate the helmet glint in the same presentation. Never restart or crossfade sprites. If a new higher-priority event also arrives, apply the pose change to the old reaction first, then evaluate the new event. These cancellation rules apply to changes into a warning pose. All four registrations are defined for reactions starting in an already stable pose.

Charging never translates up. Its raised bolt has 1.5 pt of visible headroom at rest. Victory uses a 3 pt downward beat on charging at 360 ms in place of the 6 pt hop. Eureka uses 2.5 pt down at 320 ms instead of 3 pt up. Keep the feet and body on the same rigid layer. A dip is a small grounded stance accent, without limb distortion or a moving rooftop. Power struggle travels only 1 pt either side of centre. The lowest point is sampled in every storyboard. The banner intentionally masks the feet during Eureka only where Phase 2 already does so.

## Reading the boards

Each image contains the full 640 × 304 px scene at 2×, with timestamps and displacement labels outside the crop. Day and night peak panels are 640 × 1032 px. All demo values are synthetic. E1, E2 and later labels are local effect indices, ordered as in the JSON. Numeric tables below and storyboard frames share the same evaluated timeline.


## Pose registration

| Pose | Fill | Local visible bounds px, exclusive maxima | Helmet centre local px | Glint x, y, w, h pt |
|---|---|---|---|---|
| holding | #46F4FF | 15, 53, 253, 285 | 155, 94 | 160.5, 86.5, 5, 5 |
| charging | #A6F21A | 9, 7, 282, 285 | 142, 101 | 154, 90, 5, 5 |
| low | #FF4655 | 8, 77, 268, 285 | 149, 134 | 157.5, 106.5, 5, 5 |
| hot | #FFB01F | 4, 18, 270, 285 | 154, 93 | 160, 86, 5, 5 |

Helmet centres use sprite-local pixels. Glint boxes use absolute panel points before sprite translation. Add the current dx and dy. The 5 × 5 pt plus sits on the dark metal forehead above the visor. Its 1 pt outside outline gives a 7 × 7 pt total box. All other grids use a 1.5 pt outside outline.

## Rectangle library

Each # is one filled square. Each dot is empty. For the outline, draw every filled cell expanded on all four sides by the outline width in #091633, then draw all original cells in the current glow. Keep square joins. Dimensions below exclude the outside stroke.

### star · 9 × 9 cells · 2 pt per cell

```text
....#....
....#....
...###...
..#####..
#########
..#####..
...###...
....#....
....#....
```

### twinkle · 5 × 5 cells · 1.5 or 2 pt per cell

```text
..#..
..#..
#####
..#..
..#..
```

### chevron · 8 × 4 cells · 2 pt per cell

```text
...##...
..####..
.##..##.
##....##
```

### bolt · 7 × 10 cells · 2 or 1.5 pt per cell

```text
....###
...###.
..###..
.###...
#######
...###.
..###..
.###...
.##....
.#.....
```

### spark · 7 × 6 cells · 2 or 1.5 pt per cell

```text
#.....#
.##..#.
..#....
....##.
.##..#.
.#....#
```

### glint · 5 × 5 cells · 1 pt per cell

```text
..#..
..#..
#####
..#..
..#..
```

## 01 · Power struggle

**batteryLow** · 720 ms · peak 220 ms · local delay 0 ms. A short loss of balance reads as low energy, even after a delayed opening. No percentage is asserted.

Linear between keys. Snap to 0.5 pt after interpolation. Visibility is a hard step. Sprite keys [ms, dx, dy] in panel points. Effect keys [ms, x, y] locate the grid top left in panel points before outline. Glint keys are offsets from the translated helmet box. Visible on [fromMs, untilMs). Hold the last key until removed.

| ms | holding dx,dy | charging dx,dy | low dx,dy | hot dx,dy |
|---|---|---|---|---|
| 0 | 0, 0 | 0, 0 | 0, 0 | 0, 0 |
| 120 | 0, 2 | 0, 1 | 0, 2 | 0, 2 |
| 220 | -1, 3 | -1, 2 | -1, 3 | -1, 3 |
| 300 | 1, 3 | 1, 2 | 1, 3 | 1, 3 |
| 380 | -1, 2.5 | -1, 1.5 | -1, 2.5 | -1, 2.5 |
| 460 | 1, 2 | 1, 1 | 1, 2 | 1, 2 |
| 580 | 0, 1 | 0, 0.5 | 0, 1 | 0, 1 |
| 720 | 0, 0 | 0, 0 | 0, 0 | 0, 0 |

| Effect | Grid | Cell pt | w × h pt | Visible ms | Path (ms, x, y) |
|---|---|---|---|---|---|
| E1 | spark | 2 | 14 × 12 | [120, 460) | (120, 69, 122) → (220, 64, 118) → (460, 57, 125) |
| E2 | spark | 1.5 | 10.5 × 9 | [200, 580) | (200, 240, 109) → (300, 244, 106) → (580, 251, 116) |

**Interruption**  
Apply shared priority, pose and visibility rules. Never replay the displaced timeline.

**Reduce Motion**  
No reaction. Preserve functional UI and the stationary milestone banner. Low Power Mode uses the same rule.

[Storyboard](storyboards/01-power-struggle.png) · [Day](screens/01-power-struggle-day.png) · [Night](screens/01-power-struggle-night.png)

| ms | Pose | dx, dy pt | Active effects · grid origin x,y pt |
|---|---|---|---|
| 0 | low | 0, 0 | — |
| 120 | low | 0, 2 | E1 (69, 122) |
| 220 | low | -1, 3 | E1 (64, 118) · E2 (241, 108.5) |
| 300 | low | 1, 3 | E1 (61.5, 120.5) · E2 (244, 106) |
| 380 | low | -1, 2.5 | E1 (59.5, 122.5) · E2 (246, 109) |
| 460 | low | 1, 2 | E2 (248, 111.5) |
| 580 | low | 0, 1 | — |
| 720 | low | 0, 0 | — |

## 02 · System upgrade

**updated** · 900 ms · peak 560 ms · local delay 0 ms. Three rising chevrons and a fixed helmet gleam mark an installed update without claiming a download is in progress.

Linear between keys. Snap to 0.5 pt after interpolation. Visibility is a hard step. Sprite keys [ms, dx, dy] in panel points. Effect keys [ms, x, y] locate the grid top left in panel points before outline. Glint keys are offsets from the translated helmet box. Visible on [fromMs, untilMs). Hold the last key until removed.

| ms | holding dx,dy | charging dx,dy | low dx,dy | hot dx,dy |
|---|---|---|---|---|
| 0 | 0, 0 | 0, 0 | 0, 0 | 0, 0 |
| 900 | 0, 0 | 0, 0 | 0, 0 | 0, 0 |

| Effect | Grid | Cell pt | w × h pt | Visible ms | Path (ms, x, y) |
|---|---|---|---|---|---|
| E1 | chevron | 2 | 16 × 8 | [140, 780) | (140, 63, 94) → (560, 63, 68) → (780, 63, 61) |
| E2 | chevron | 2 | 16 × 8 | [140, 780) | (140, 63, 107) → (560, 63, 81) → (780, 63, 74) |
| E3 | chevron | 2 | 16 × 8 | [140, 780) | (140, 63, 120) → (560, 63, 94) → (780, 63, 87) |
| E4 | glint | 1 | 5 × 5 | [480, 740) | (480, 0, 0) |

**Interruption**  
Apply shared priority, pose and visibility rules. Never replay the displaced timeline.

**Reduce Motion**  
No reaction. Preserve functional UI and the stationary milestone banner. Low Power Mode uses the same rule.

[Storyboard](storyboards/02-system-upgrade.png) · [Day](screens/02-system-upgrade-day.png) · [Night](screens/02-system-upgrade-night.png)

| ms | Pose | dx, dy pt | Active effects · grid origin x,y pt |
|---|---|---|---|
| 0 | holding | 0, 0 | — |
| 140 | holding | 0, 0 | E1 (63, 94) · E2 (63, 107) · E3 (63, 120) |
| 280 | holding | 0, 0 | E1 (63, 85.5) · E2 (63, 98.5) · E3 (63, 111.5) |
| 420 | holding | 0, 0 | E1 (63, 76.5) · E2 (63, 89.5) · E3 (63, 102.5) |
| 560 | holding | 0, 0 | E1 (63, 68) · E2 (63, 81) · E3 (63, 94) · E4 (160.5, 86.5) |
| 700 | holding | 0, 0 | E1 (63, 63.5) · E2 (63, 76.5) · E3 (63, 89.5) · E4 (160.5, 86.5) |
| 900 | holding | 0, 0 | — |

## 03 · Eureka

**learned** · 800 ms · peak 320 ms · local delay 0 ms. One large four-point star and a smaller trailing spark echo the existing milestone star. The banner carries the meaning.

Linear between keys. Snap to 0.5 pt after interpolation. Visibility is a hard step. Sprite keys [ms, dx, dy] in panel points. Effect keys [ms, x, y] locate the grid top left in panel points before outline. Glint keys are offsets from the translated helmet box. Visible on [fromMs, untilMs). Hold the last key until removed.

| ms | holding dx,dy | charging dx,dy | low dx,dy | hot dx,dy |
|---|---|---|---|---|
| 0 | 0, 0 | 0, 0 | 0, 0 | 0, 0 |
| 120 | 0, 1 | 0, 1 | 0, 1 | 0, 1 |
| 240 | 0, -2 | 0, 2 | 0, -2 | 0, -2 |
| 320 | 0, -3 | 0, 2.5 | 0, -3 | 0, -3 |
| 480 | 0, -3 | 0, 2 | 0, -3 | 0, -3 |
| 640 | 0, -1 | 0, 1 | 0, -1 | 0, -1 |
| 800 | 0, 0 | 0, 0 | 0, 0 | 0, 0 |

| Effect | Grid | Cell pt | w × h pt | Visible ms | Path (ms, x, y) |
|---|---|---|---|---|---|
| E1 | star | 2 | 18 × 18 | [120, 640) | (120, 238, 95) → (320, 241, 77) → (640, 244, 73) |
| E2 | twinkle | 1.5 | 7.5 × 7.5 | [240, 560) | (240, 260, 94) → (320, 263, 89) → (560, 266, 85) |

**Interruption**  
Apply shared priority, pose and visibility rules. Never replay the displaced timeline.

**Reduce Motion**  
No reaction. Preserve functional UI and the stationary milestone banner. Low Power Mode uses the same rule.

[Storyboard](storyboards/03-eureka.png) · [Day](screens/03-eureka-day.png) · [Night](screens/03-eureka-night.png)

| ms | Pose | dx, dy pt | Active effects · grid origin x,y pt |
|---|---|---|---|
| 0 | holding | 0, 0 | — |
| 120 | holding | 0, 1 | E1 (238, 95) |
| 240 | holding | 0, -2 | E1 (240, 84) · E2 (260, 94) |
| 320 | holding | 0, -3 | E1 (241, 77) · E2 (263, 89) |
| 480 | holding | 0, -3 | E1 (242.5, 75) · E2 (265, 86.5) |
| 640 | holding | 0, -1 | — |
| 800 | holding | 0, 0 | — |

## 04 · Victory

**topUpCompleted** · 960 ms · peak 360 ms · local delay 0 ms. A hop and two outward stars celebrate a completed top-up. They do not report the current charge.

Linear between keys. Snap to 0.5 pt after interpolation. Visibility is a hard step. Sprite keys [ms, dx, dy] in panel points. Effect keys [ms, x, y] locate the grid top left in panel points before outline. Glint keys are offsets from the translated helmet box. Visible on [fromMs, untilMs). Hold the last key until removed.

| ms | holding dx,dy | charging dx,dy | low dx,dy | hot dx,dy |
|---|---|---|---|---|
| 0 | 0, 0 | 0, 0 | 0, 0 | 0, 0 |
| 140 | 0, 2 | 0, 1 | 0, 2 | 0, 2 |
| 260 | 0, -3 | 0, 2 | 0, -3 | 0, -3 |
| 360 | 0, -6 | 0, 3 | 0, -6 | 0, -6 |
| 520 | 0, -4 | 0, 2 | 0, -4 | 0, -4 |
| 680 | 0, 1 | 0, 0.5 | 0, 1 | 0, 1 |
| 800 | 0, 0.5 | 0, 0.5 | 0, 0.5 | 0, 0.5 |
| 960 | 0, 0 | 0, 0 | 0, 0 | 0, 0 |

| Effect | Grid | Cell pt | w × h pt | Visible ms | Path (ms, x, y) |
|---|---|---|---|---|---|
| E1 | star | 2 | 18 × 18 | [140, 760) | (140, 65, 110) → (360, 50, 87) → (760, 41, 83) |
| E2 | star | 2 | 18 × 18 | [140, 760) | (140, 237, 110) → (360, 252, 87) → (760, 261, 83) |

**Interruption**  
Apply shared priority, pose and visibility rules. Never replay the displaced timeline.

**Reduce Motion**  
No reaction. Preserve functional UI and the stationary milestone banner. Low Power Mode uses the same rule.

[Storyboard](storyboards/04-victory.png) · [Day](screens/04-victory-day.png) · [Night](screens/04-victory-night.png)

| ms | Pose | dx, dy pt | Active effects · grid origin x,y pt |
|---|---|---|---|
| 0 | holding | 0, 0 | — |
| 140 | holding | 0, 2 | E1 (65, 110) · E2 (237, 110) |
| 260 | holding | 0, -3 | E1 (57, 97.5) · E2 (245, 97.5) |
| 360 | holding | 0, -6 | E1 (50, 87) · E2 (252, 87) |
| 520 | holding | 0, -4 | E1 (46.5, 85.5) · E2 (255.5, 85.5) |
| 680 | holding | 0, 1 | E1 (43, 84) · E2 (259, 84) |
| 800 | holding | 0, 0.5 | — |
| 960 | holding | 0, 0 | — |

**Second row · charging alternative**

| ms | Pose | dx, dy pt | Active effects · grid origin x,y pt |
|---|---|---|---|
| 0 | charging | 0, 0 | — |
| 140 | charging | 0, 1 | E1 (65, 110) · E2 (237, 110) |
| 260 | charging | 0, 2 | E1 (57, 97.5) · E2 (245, 97.5) |
| 360 | charging | 0, 3 | E1 (50, 87) · E2 (252, 87) |
| 520 | charging | 0, 2 | E1 (46.5, 85.5) · E2 (255.5, 85.5) |
| 680 | charging | 0, 0.5 | E1 (43, 84) · E2 (259, 84) |
| 800 | charging | 0, 0.5 | — |
| 960 | charging | 0, 0 | — |

## 05 · Tiny victory

**limitReached** · 480 ms · peak 240 ms · local delay 0 ms. Two small stars acknowledge a past stop without moving the feet or restating a limit.

Linear between keys. Snap to 0.5 pt after interpolation. Visibility is a hard step. Sprite keys [ms, dx, dy] in panel points. Effect keys [ms, x, y] locate the grid top left in panel points before outline. Glint keys are offsets from the translated helmet box. Visible on [fromMs, untilMs). Hold the last key until removed.

| ms | holding dx,dy | charging dx,dy | low dx,dy | hot dx,dy |
|---|---|---|---|---|
| 0 | 0, 0 | 0, 0 | 0, 0 | 0, 0 |
| 480 | 0, 0 | 0, 0 | 0, 0 | 0, 0 |

| Effect | Grid | Cell pt | w × h pt | Visible ms | Path (ms, x, y) |
|---|---|---|---|---|---|
| E1 | twinkle | 2 | 10 × 10 | [100, 380) | (100, 72, 121) → (240, 67, 114) → (380, 65, 113) |
| E2 | twinkle | 2 | 10 × 10 | [100, 380) | (100, 238, 121) → (240, 243, 114) → (380, 245, 113) |

**Interruption**  
Apply shared priority, pose and visibility rules. Never replay the displaced timeline.

**Reduce Motion**  
No reaction. Preserve functional UI and the stationary milestone banner. Low Power Mode uses the same rule.

[Storyboard](storyboards/05-tiny-victory.png) · [Day](screens/05-tiny-victory-day.png) · [Night](screens/05-tiny-victory-night.png)

| ms | Pose | dx, dy pt | Active effects · grid origin x,y pt |
|---|---|---|---|
| 0 | holding | 0, 0 | — |
| 100 | holding | 0, 0 | E1 (72, 121) · E2 (238, 121) |
| 160 | holding | 0, 0 | E1 (70, 118) · E2 (240, 118) |
| 240 | holding | 0, 0 | E1 (67, 114) · E2 (243, 114) |
| 360 | holding | 0, 0 | E1 (65.5, 113) · E2 (244.5, 113) |
| 480 | holding | 0, 0 | — |

## 06 · Power surge

**topUpStarted** · 420 ms · peak 200 ms · local delay 0 ms. Paired bolts acknowledge the one-time command. Keep the raised charging arm still.

Linear between keys. Snap to 0.5 pt after interpolation. Visibility is a hard step. Sprite keys [ms, dx, dy] in panel points. Effect keys [ms, x, y] locate the grid top left in panel points before outline. Glint keys are offsets from the translated helmet box. Visible on [fromMs, untilMs). Hold the last key until removed.

| ms | holding dx,dy | charging dx,dy | low dx,dy | hot dx,dy |
|---|---|---|---|---|
| 0 | 0, 0 | 0, 0 | 0, 0 | 0, 0 |
| 420 | 0, 0 | 0, 0 | 0, 0 | 0, 0 |

| Effect | Grid | Cell pt | w × h pt | Visible ms | Path (ms, x, y) |
|---|---|---|---|---|---|
| E1 | bolt | 2 | 14 × 20 | [60, 350) | (60, 66, 117) → (200, 66, 98) → (350, 66, 92) |
| E2 | bolt | 1.5 | 10.5 × 15 | [120, 390) | (120, 47, 125) → (200, 47, 113) → (390, 47, 103) |

**Interruption**  
Apply shared priority, pose and visibility rules. Never replay the displaced timeline.

**Reduce Motion**  
No reaction. Preserve functional UI and the stationary milestone banner. Low Power Mode uses the same rule.

[Storyboard](storyboards/06-power-surge.png) · [Day](screens/06-power-surge-day.png) · [Night](screens/06-power-surge-night.png)

| ms | Pose | dx, dy pt | Active effects · grid origin x,y pt |
|---|---|---|---|
| 0 | charging | 0, 0 | — |
| 60 | charging | 0, 0 | E1 (66, 117) |
| 140 | charging | 0, 0 | E1 (66, 106) · E2 (47, 122) |
| 200 | charging | 0, 0 | E1 (66, 98) · E2 (47, 113) |
| 300 | charging | 0, 0 | E1 (66, 94) · E2 (47, 107.5) |
| 420 | charging | 0, 0 | — |

## 07 · Tiny power surge

**chargerConnected** · 300 ms · peak 160 ms · local delay 0 ms. One bolt acknowledges connection. The live pose still determines whether the Mac is charging.

Linear between keys. Snap to 0.5 pt after interpolation. Visibility is a hard step. Sprite keys [ms, dx, dy] in panel points. Effect keys [ms, x, y] locate the grid top left in panel points before outline. Glint keys are offsets from the translated helmet box. Visible on [fromMs, untilMs). Hold the last key until removed.

| ms | holding dx,dy | charging dx,dy | low dx,dy | hot dx,dy |
|---|---|---|---|---|
| 0 | 0, 0 | 0, 0 | 0, 0 | 0, 0 |
| 300 | 0, 0 | 0, 0 | 0, 0 | 0, 0 |

| Effect | Grid | Cell pt | w × h pt | Visible ms | Path (ms, x, y) |
|---|---|---|---|---|---|
| E1 | bolt | 1.5 | 10.5 × 15 | [50, 260) | (50, 70, 116) → (160, 70, 104) → (260, 70, 99) |

**Interruption**  
Apply shared priority, pose and visibility rules. Never replay the displaced timeline.

**Reduce Motion**  
No reaction. Preserve functional UI and the stationary milestone banner. Low Power Mode uses the same rule.

[Storyboard](storyboards/07-tiny-surge.png) · [Day](screens/07-tiny-surge-day.png) · [Night](screens/07-tiny-surge-night.png)

| ms | Pose | dx, dy pt | Active effects · grid origin x,y pt |
|---|---|---|---|
| 0 | charging | 0, 0 | — |
| 50 | charging | 0, 0 | E1 (70, 116) |
| 100 | charging | 0, 0 | E1 (70, 110.5) |
| 160 | charging | 0, 0 | E1 (70, 104) |
| 230 | charging | 0, 0 | E1 (70, 100.5) |
| 300 | charging | 0, 0 | — |

## Pose-change studies

### [08 · Connection at 0 ms, charging at 120 ms](storyboards/08-connection-swap.png)

The 100 ms frame is cyan. At 120 ms the bolt turns lime and follows its existing trajectory. No second launch.

| ms | Pose | dx, dy pt | Active effects · grid origin x,y pt |
|---|---|---|---|
| 0 | holding | 0, 0 | — |
| 50 | holding | 0, 0 | E1 (70, 116) |
| 100 | holding | 0, 0 | E1 (70, 110.5) |
| 120 | charging | 0, 0 | E1 (70, 108.5) |
| 160 | charging | 0, 0 | E1 (70, 104) |
| 230 | charging | 0, 0 | E1 (70, 100.5) |
| 300 | charging | 0, 0 | — |

### [09 · Eureka with raised bolt](storyboards/09-eureka-charging.png)

The 320 ms frame is the lowest point. The Phase 2 banner is a separate layer.

| ms | Pose | dx, dy pt | Active effects · grid origin x,y pt |
|---|---|---|---|
| 0 | charging | 0, 0 | — |
| 120 | charging | 0, 1 | E1 (238, 95) |
| 240 | charging | 0, 2 | E1 (240, 84) · E2 (260, 94) |
| 320 | charging | 0, 2.5 | E1 (241, 77) · E2 (263, 89) |
| 480 | charging | 0, 2 | E1 (242.5, 75) · E2 (265, 86.5) |
| 640 | charging | 0, 1 | — |
| 800 | charging | 0, 0 | — |

