# PixelCap · Phase 2 · VOLT’s Findings and Learning

Implementation handoff • macOS • native 2× • no scrolling. The coordinate tables and motion records below are generated from the screen and storyboard definitions. The JSON governs timing. See [copy.md](copy.md) for conditions and source fields.

## Reading the tables

All rectangles use panel-local points from the top left, increasing right and down. Multiply by two for pixels. Use half-point edges, no antialiasing on shapes, no scaling of the lab or lettering. No scroll, gradients, soft shadows, or corner radius. All text uses the bundled Silkscreen Regular or Bold with zero tracking. Centre ink vertically inside the stated box. At 12 pt the uppercase ink is 7.5 pt tall. Snap the baseline at the vertical midpoint plus 3.75 pt to the closest half point, ties up numerically. Keep % in regular or custom pixel glyphs only. Labels are stationary. Duplicate locations in the tables are mutually exclusive content states.

## Shell and placement

| Layer | x | y | w | h | Treatment |
|---|---:|---:|---:|---:|---|
| Panel | 0 | 0 | 320 | 516 | #121833 |
| Existing header | 0 | 0 | 320 | 38 | #121833 |
| Back target | 0 | 0 | 39 | 38 | Existing 5 × 7 cyan chevron, 2.5 pt cells at x 18, vertically centred |
| FOR THE NERDS | 39 | 0 | 263 | 38 | 16 bold #F4F6FF left, vertically centred |
| Existing lab | 0 | 38 | 320 | 78 | Original 640 × 156 px, unaltered |
| Tab well | 18 | 125 | 284 | 32 | #0B1128 |
| Selected tab | selected left edge | 125 | cell width | 32 | #46F4FF at 22% over well |
| Selection rule | selected left edge | 154 | cell width | 3 | #46F4FF |
| Findings viewport | 18 | 157 | 284 | 316 | Clip moving body here |
| Footer | 18 | 478 | 284 | 32 | #121833, Findings only |

Open For the Nerds on FINDINGS / ROUTINE. Preserve the last Findings subpage across sibling tab changes until leaving For the Nerds. NUMBERS and GRAPHS keep their existing content and geometry below y 157, including their existing interactions. The selected label uses cyan, the others muted. No footer on those tabs.

Use the existing Back arrow pattern for the previous page, mirrored horizontally for next. Centre the 10 × 14 pt glyph (2 pt cells) at (34,494) and (286,494). On Routine the previous arrow is disabled. On Habits the next arrow is disabled. Use #334265 for disabled and #46F4FF for enabled. Exclude disabled actions from keyboard activation. Keep the targets 32 × 32 pt. The accessible names are Previous page and Next page.

## Body variants

- AUTO limit uses the existing main-panel digit masks, 3 pt cells, 3 pt inter-digit spacing, 6 pt before the short % glyph. Bottom-align at y 217. The widest possible value 100% occupies exactly 78 × 27 pt. The two-line learning reason is right aligned. Other reasons use the single Reason row.
- Each rank occupies a noninteractive #0B1128 rectangle, 92 × 32 pt at x 18, 114 or 210, y 413. Omit unused rectangles. The empty alternative MOSTLY PLUGGED IN uses the same frame and colour as NEED A FEW MORE DAYS.
- A zero median replaces both data cells with the day status when the start is also absent. For a known start and zero median, preserve the time. In that case use the first 59 pt of the 203 pt right-hand area for time, then a 3 pt gap, then 141 pt for MOSTLY PLUGGED IN. Both boxes have the original y and height, regular 12 pt. Time left white, status right muted. NO USUAL TIME uses the usual start cell, centred muted. A missing day type replaces both cells. A missing week uses muted #ABB9DC for all three dashes in that column.
- All units for change are points. If a number and suffix exceed 92 pt, keep the number and use a shared unit label by replacing the heading with AVERAGE A DAY (POINTS) in the same box. Never abbreviate or reduce the user's value.
- Progress shows the actual count, including 0/10 and 0/4. When ready the count label is replaced by READY. Fill never exceeds its row length.

## Milestone layer

Only the strip below changes on the main panel. All surrounding controls, art and readouts retain the reference layout.

| Layer | x | y | w | h | Treatment |
|---|---:|---:|---:|---:|---|
| Shared error slot and clipping mask | 0 | 164 | 320 | 32 | No input interception by milestone |
| Banner exterior | 0 | 164 | 320 | 32 | Solid #46F4FF |
| Interior | 1 | 165 | 318 | 30 | #0B1128 |
| Star | 54 | 171 | 18 | 18 | #46F4FF, 2 pt cells, transparent holes |
| Milestone message | 78 | 164 | 192 | 32 | 12 bold #F4F6FF centred |

Star mask, drawn from rectangles, no asset required.

    ....#....
    ...###...
    ...###...
    #########
    .#######.
    ..#####..
    ..#####..
    .###.###.
    .##...##.

Use one central event consumer. Do not poll, inspect milestones for celebrations, or dequeue while closed. On opening completion and on event changes, the existing dispatcher routes unrelated events to their owners. If an error is present, wait. When the slot clears, or each banner finishes, request the next event while open. Preserve milestone order. An arriving error removes the visible banner immediately, with no replay. Leave unseen events in the run's queue for the next eligible opening. A quit can discard unseen events under the contract.

## Measured fit

Font advances at native 2×, converted to pt. Normal labels use regular weight.

| Sample | Advance | Available |
|---|---:|---:|
| FINDINGS bold | 76.5 | 94.5 |
| NUMBERS bold | 75 | 95 |
| GRAPHS bold | 63 | 94.5 |
| WEDNESDAY | 82.5 | 92 |
| WEDNESDAY 12PM | 124.5 | 137 |
| NEEDS ABOUT 100% | 135 | 143 |
| 12:30PM | 58.5 | 110 |
| NO USUAL TIME | 105 | 110 |
| 999 POINTS | 82.5 | 92 |
| 168H 59M | 69 | 89 |
| WEEKDAYS HALFWAY bold | 163.5 | 192 |
| 1 POINT = 1% OF A FULL CHARGE. | 229.5 | 284 |

The heavy-period pair leaves 24.5 pt between its actual advances. All screen exports use the same 640 × 1032 px canvas. The screen pairs are Routine and Habits in filename order. Screen 01's Habits page is not kept here; it is screen 02's with both day types STILL LEARNING and -- for last week. All screens are illustrative fixtures, never application defaults. Screen 05 uses the supplied day panel.


## Shared

| Element | x | y | w | h | Style | Colour | Align |
|---|---:|---:|---:|---:|---|---|---|
| FINDINGS | 18 | 125 | 94.5 | 32 | 12 bold | #46F4FF | center |
| NUMBERS | 112.5 | 125 | 95 | 32 | 12 bold | #ABB9DC | center |
| GRAPHS | 207.5 | 125 | 94.5 | 32 | 12 bold | #ABB9DC | center |
| Divider | 18 | 473 | 284 | 1.5 | solid | #334265 | — |
| Previous target | 18 | 478 | 32 | 32 | chevron | #334265 | center |
| Next target | 270 | 478 | 32 | 32 | chevron | #46F4FF | center |
| ROUTINE  1/2 | 50 | 478 | 220 | 32 | 12 regular | #ABB9DC | center |
| Previous target | 18 | 478 | 32 | 32 | chevron | #46F4FF | center |
| Next target | 270 | 478 | 32 | 32 | chevron | #334265 | center |
| HABITS  2/2 | 50 | 478 | 220 | 32 | 12 regular | #ABB9DC | center |

## Routine

| Element | x | y | w | h | Style | Colour | Align |
|---|---:|---:|---:|---:|---|---|---|
| Section mark | 18 | 168 | 3 | 10 | solid | #46F4FF | — |
| AUTO'S PICK TODAY | 27 | 165 | 275 | 16 | 12 bold | #46F4FF | left |
| AUTO limit | 18 | 190 | 78 | 27 | PixelNumber 3 pt cell | #F4F6FF | left / bottom |
| Learning line 1 | 102 | 187 | 200 | 16 | 12 regular | #F4F6FF | right |
| Learning line 2 | 102 | 203 | 200 | 16 | 12 regular | #F4F6FF | right |
| Divider | 18 | 228 | 284 | 1.5 | solid | #334265 | — |
| Section mark | 18 | 240 | 3 | 10 | solid | #46F4FF | — |
| LEARNING PROGRESS | 27 | 237 | 275 | 16 | 12 bold | #46F4FF | left |
| WEEKDAYS | 18 | 261 | 84 | 16 | 12 regular | #ABB9DC | left |
| Blocks × 10 | 111 | 263 | 108 | 12 | 9 wide / 2 gap | #46F4FF or #334265 | left |
| Progress | 225 | 261 | 77 | 16 | 12 regular | #F4F6FF | right |
| WEEKENDS | 18 | 285 | 84 | 16 | 12 regular | #ABB9DC | left |
| Blocks × 4 | 111 | 287 | 42 | 12 | 9 wide / 2 gap | #46F4FF or #334265 | left |
| Progress | 225 | 285 | 77 | 16 | 12 regular | #F4F6FF | right |
| Divider | 18 | 311 | 284 | 1.5 | solid | #334265 | — |
| Section mark | 18 | 324 | 3 | 10 | solid | #46F4FF | — |
| NEXT HEAVY PERIOD | 27 | 321 | 275 | 16 | 12 bold | #46F4FF | left |
| LEARNING YOUR PATTERNS | 18 | 346 | 284 | 18 | 12 regular | #ABB9DC | left |
| Divider | 18 | 377 | 284 | 1.5 | solid | #334265 | — |
| Section mark | 18 | 391 | 3 | 10 | solid | #46F4FF | — |
| BUSIEST DAYS | 27 | 388 | 275 | 16 | 12 bold | #46F4FF | left |
| NEED A FEW MORE DAYS | 18 | 413 | 284 | 32 | 12 regular | #ABB9DC | left |
| Progress | 225 | 285 | 77 | 16 | 12 regular | #46F4FF | right |
| Day 1 | 18 | 413 | 92 | 32 | 12 regular | #F4F6FF | center |
| Day 2 | 114 | 413 | 92 | 32 | 12 regular | #F4F6FF | center |
| Reason | 102 | 195 | 200 | 16 | 12 regular | #F4F6FF | right |
| Progress | 225 | 261 | 77 | 16 | 12 regular | #46F4FF | right |
| Day and hour | 18 | 346 | 137 | 18 | 12 regular | #F4F6FF | left |
| Estimated need | 159 | 346 | 143 | 18 | 12 regular | #F4F6FF | right |
| Day 3 | 210 | 413 | 92 | 32 | 12 regular | #F4F6FF | center |
| 80% COVERS YOU | 18 | 346 | 284 | 18 | 12 regular | #46F4FF | left |

## Habits

| Element | x | y | w | h | Style | Colour | Align |
|---|---:|---:|---:|---:|---|---|---|
| Section mark | 18 | 166 | 3 | 10 | solid | #46F4FF | — |
| TYPICAL USE | 27 | 163 | 275 | 16 | 12 bold | #46F4FF | left |
| UNPLUG | 99 | 181 | 110 | 16 | 12 regular | #ABB9DC | center |
| POINTS USED | 211 | 181 | 91 | 16 | 12 regular | #ABB9DC | right |
| WEEKDAYS | 18 | 200 | 80 | 16 | 12 regular | #F4F6FF | left |
| Day status | 99 | 200 | 203 | 16 | 12 regular | #ABB9DC | right |
| WEEKENDS | 18 | 220 | 80 | 16 | 12 regular | #F4F6FF | left |
| Day status | 99 | 220 | 203 | 16 | 12 regular | #ABB9DC | right |
| Divider | 18 | 241 | 284 | 1.5 | solid | #334265 | — |
| Section mark | 18 | 250 | 3 | 10 | solid | #46F4FF | — |
| AVERAGE A DAY | 27 | 247 | 275 | 16 | 12 bold | #46F4FF | left |
| PREVIOUS 3 WEEKS VS LAST 3 | 18 | 264 | 284 | 16 | 12 regular | #ABB9DC | left |
| NEED ABOUT 5 WEEKS OF DATA | 18 | 284 | 284 | 28 | 12 regular | #ABB9DC | left |
| Divider | 18 | 320 | 284 | 1.5 | solid | #334265 | — |
| Section mark | 18 | 329 | 3 | 10 | solid | #46F4FF | — |
| WEEKLY SUMMARY | 27 | 326 | 275 | 16 | 12 bold | #46F4FF | left |
| THIS WEEK | 119 | 343 | 89 | 15 | 12 regular | #ABB9DC | right |
| SO FAR | 119 | 358 | 89 | 15 | 12 regular | #ABB9DC | right |
| LAST WEEK | 213 | 343 | 89 | 15 | 12 regular | #ABB9DC | right |
| POINTS USED | 18 | 376 | 100 | 16 | 12 regular | #F4F6FF | left |
| POINTS USED this | 119 | 376 | 89 | 16 | 12 regular | #46F4FF | right |
| POINTS USED last | 213 | 376 | 89 | 16 | 12 regular | #ABB9DC | right |
| STRETCHES | 18 | 396 | 100 | 16 | 12 regular | #F4F6FF | left |
| STRETCHES this | 119 | 396 | 89 | 16 | 12 regular | #46F4FF | right |
| STRETCHES last | 213 | 396 | 89 | 16 | 12 regular | #ABB9DC | right |
| UNPLUGGED | 18 | 416 | 100 | 16 | 12 regular | #F4F6FF | left |
| UNPLUGGED this | 119 | 416 | 89 | 16 | 12 regular | #46F4FF | right |
| UNPLUGGED last | 213 | 416 | 89 | 16 | 12 regular | #ABB9DC | right |
| 1 POINT = 1% OF A FULL CHARGE. | 18 | 444 | 284 | 20 | 12 regular | #ABB9DC | center |
| Usual start | 99 | 220 | 110 | 16 | 12 regular | #F4F6FF | center |
| Median points | 211 | 220 | 91 | 16 | 12 regular | #46F4FF | right |
| POINTS USED last | 213 | 376 | 89 | 16 | 12 regular | #F4F6FF | right |
| STRETCHES last | 213 | 396 | 89 | 16 | 12 regular | #F4F6FF | right |
| UNPLUGGED last | 213 | 416 | 89 | 16 | 12 regular | #F4F6FF | right |
| Usual start | 99 | 200 | 110 | 16 | 12 regular | #F4F6FF | center |
| Median points | 211 | 200 | 91 | 16 | 12 regular | #46F4FF | right |
| BEFORE | 18 | 282 | 92 | 16 | 12 regular | #ABB9DC | left |
| Change BEFORE | 18 | 299 | 92 | 16 | 12 regular | #F4F6FF | left |
| NOW | 114 | 282 | 92 | 16 | 12 regular | #ABB9DC | center |
| Change NOW | 114 | 299 | 92 | 16 | 12 regular | #F4F6FF | center |
| TREND | 210 | 282 | 92 | 16 | 12 regular | #ABB9DC | right |
| Change TREND | 210 | 299 | 92 | 16 | 12 regular | #46F4FF | right |

## Playback

Top-left origin. Snap edges to 0.5 pt, ties toward positive infinity. No easing overshoot, resampling, new shadows or blur.

Elapsed milliseconds. Curves use CSS cubic-bezier. Delays 0. Static dwell is not animation. Nothing repeats or runs while hidden. All unlisted opacity is 1.

Commit selection, focus and destination hit targets immediately. Visual layers ignore input. Hide cancels all playback. Reduce Motion takes precedence. Low Power Mode keeps tab and page feedback, resolves progress immediately and shows the stationary banner.

### 01 · Three tabs

Choose a different tab.

slide 160 ms · blend 160 ms · delay 0 ms. cubic-bezier(0.2, 0, 0.2, 1)

Header and lab remain fixed. From the old index to the new index interpolate the fractional index over 160 ms. For each interval linearly interpolate the two edges between adjacent pairs of [18,112.5,207.5,302] pt. Selected block y 125 h 32, #46F4FF at 0.22 on #0B1128, opaque underline y 154 h 3. At 0 ms swap label colours between #ABB9DC and #46F4FF. Clip below y 157 to the panel. Blend old and new bodies 1 → 0 and 0 → 1 with complementary weights. A direct jump never activates the middle tab. Keep Phase 1 Graphs growth at 220 ms concurrent with selection.

**Interruption**  
Retarget from current index and visible blend over 160 ms. Keep the selected Findings page during this panel opening. Repeated selection is a no-op.

**Reduce Motion**  
Instant destination.

[Storyboard](storyboards/01-tabs.png) · 0 / 40 / 80 / 120 / 160 ms. Selection detail, Findings to Graphs.

### 02 · Findings pages

Press enabled next or previous arrow.

travel 180 ms · blend 180 ms · delay 0 ms. cubic-bezier(0.2, 0, 0.2, 1)

Routine → Habits moves the outgoing body x 0 → −16 pt and the incoming body +16 → 0 pt. For Back invert both signs. Clip bodies to x 18–302, y 157–473. Mix over #121833 with complementary weights 1 → 0 and 0 → 1. Keep the header, lab, tabs, divider and footer still. Switch footer text, colours and enabled arrow at 0 ms. No wrap.

**Interruption**  
Reverse at the current sample by retracing elapsed time. Ignore disabled arrow clicks. On a tab change freeze the outgoing composite for the tab blend.

**Reduce Motion**  
Instant destination.

[Storyboard](storyboards/02-pages.png) · 0 / 45 / 90 / 135 / 180 ms. Heavy example, Routine to Habits.

### 03 · First progress reveal

First Findings appearance per panel opening, concurrent with For the Nerds entry. Mark played at start. Reset only on panel close.

fill 240 ms · delay 0 ms. Discrete holds. For each row of N earned blocks switch block k at 240 × k / N ms, k = 1…N. With N = 0 skip the row.

Both rows begin at 0 ms. At t ms show floor(N × t / 240) lit blocks, bounded to N. N = min(recorded, needed). Change #334265 to #46F4FF left to right without moving geometry. Counts and READY are final from 0 ms. For 6 and 4 earned blocks the times are [40,80,120,160,200,240] and [60,120,180,240] ms.

**Interruption**  
If hidden, interrupted by a new count, or leaving Findings, resolve immediately to latest counts. Do not replay on Back, tab or page changes.

**Reduce Motion**  
All earned blocks visible immediately.

[Storyboard](storyboards/03-progress.png) · 0 / 60 / 120 / 180 / 240 ms. Halfway, isolated progress layer at full opacity.

### 04 · Milestone banner

After main lands, when the shared event handler receives .learned and no error or menu is visible.

enter 160 ms · hold 3000 ms · exit 120 ms · delay 0 ms. cubic-bezier(0.2, 0, 0.2, 1)

Clip to x 0–320, y 164–196. From 0 to 160 ms move y 172 → 164 pt and opacity 0 → 1. Hold still until 3160 ms. From 3160 to 3280 ms move y 164 → 172 and opacity 1 → 0. The next eligible milestone starts after removal. Use a single cancellable deadline for the hold.

**Interruption**  
Errors take the slot immediately. Unshown milestones wait. Remove a visible one at once and treat it as seen. Never resume it. A menu or navigation away ends the visible banner. Leave pending milestones for main. Closing ends the visible banner and its deadline. No animation behind a hidden panel.

**Reduce Motion**  
Instant y 164 and opacity 1 for 3000 ms, then remove immediately. Identical in Low Power Mode.

[Storyboard](storyboards/04-banner.png) · 0 / 80 / 160 / 3160 / 3220 / 3280 ms. Day panel, WEEKDAYS LEARNED. The middle frames bracket the stationary hold.
