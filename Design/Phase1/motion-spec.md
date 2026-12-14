# PixelCap  /  Phase 1 motion

Implementation handoff · macOS · 320 × 516 pt · Retina 2×

All ten records share one source. The JSON is authoritative for numeric values if a later revision diverges. All artwork is existing reference material. No sprite strips or new assets.

## Shared rules

Origin top left. Right and down positive. Units pt unless marked. Snap absolute edges to nearest 0.5 pt, ties toward positive infinity. Use nearest-neighbour sampling, integer pixel masks and square corners. Keep Silkscreen and existing artwork, labels and layout. No blur, gradients, extra shadows, springs or idle playback.

All clocks use elapsed ms since the trigger. Delay 0 unless specified. Cubic curves are CSS cubic-bezier x1,y1,x2,y2. Interpolate properties from their visible values. Frames marked hold change only at the listed times. Opacity is 0–1. All constant opacities are 1 unless specified. Main and shade are the first and second hex values of each pair.

Commit actions on their normal input event at 0 ms. Visual layers never intercept events. Keep destination hit rectangles and keyboard focus live during motion. Never queue clicks or fire twice. Cancel work on hide. Skip identical targets. If Reduce Motion turns on, resolve all tracks immediately to the current destination.

For a live combined update, commit data first. Start 06 fill edge, 07 cap edge and 08 palette together at 0 ms. Colour ends at 120 ms, charge at 140 ms, cap at 160 ms. Total 160 ms. Draw track, clipped stripes, filled segments with shade, then marker. Sample 08 once per frame for all accents. During the 240 ms opening fill, retarget charge to finish at its original deadline. Limit and colour keep their own clocks. A simultaneous change at landing finishes in 240 ms.

01 open 0–260 ms, 06 opening fill 260–500 ms. The two sequential actions total 500 ms by design. Neither action exceeds 350 ms. Never add a second fill delay. With Reduce Motion show the actual charge at 0 ms.

Time labels are local to each illustrated sequence unless marked from icon click. Frames are samples, not the playback rate. Control montages are independent examples. All panel frames are 640 × 1032 px, control details are native 2×. Captions and the dark surround are outside the app. No new assets.

| Token | Colour | Shade |
|---|---|---|
| background | #121833 | — |
| well | #0B1128 | — |
| track | #283455 | — |
| stripe | #415179 | — |
| line | #334265 | — |
| ink | #091633 | — |
| text | #F4F6FF | — |
| muted | #ABB9DC | — |
| cyan | #46F4FF | #13B7D2 |
| lime | #A6F21A | #6CB300 |
| orange | #FFB01F | #D97A00 |
| red | #FF4655 | #B81E33 |

## 01 · Genie

**Trigger**  
Menu bar activation, dismissal, Escape or outside click.

**Duration**  
open 260 ms · close 200 ms

**Start delay**  
0 ms

**Curve**  
cubic-bezier(0, 0, 1, 1)

**Motion**  
Use the existing strip funnel. Opening progress p runs 0 → 1, closing 1 → 0. Snapshot the destination with the charge fill and its shade suppressed BEFORE the first visible frame. Keep the numeric charge, track, stripes and applicable limit marker in the image. Closing captures the visible panel as it is. Panel image opacity 1, outside alpha 0. At landing swap to identical live pixels in one presentation, then start 06. Do not tint the status icon.

**Interruption**  
Reverse p in place on the same picture. Remaining ms = distance in p × new direction duration. A cancelled opening never starts 06. Reopening during a close preserves the captured fill and resumes from that width on landing, never clearing a visible fill. Keep the icon active. Map clicks on exposed strips through their inverse transform to live controls, use the live destination immediately if a control is activated.

**Reduce Motion**  
Instant show or hide, no snapshot. Actual fill from the first frame.

Use 258 horizontal strips of height 2 pt. In panel coordinates the example icon lower edge is y = −4 and its x interval is [148,172]. In production measure the actual icon left/right in panel coordinates and the gap g to the panel top. Preserve edge clamping.

For strip edge s = 0,2,…,516, c = 1 − p. S(v) = u²(3 − 2u), u = clamp(v,0,1). Pull r = clamp((c − 0.2)/0.8,0,1). Distance below icon d = g + s − r²(g + 516). Output y = d − g. Clip above the icon lower edge. Hide all at p = 0.

For each side with panel edge P = 0 or 320 and matching icon edge I, x = P + (I − P) S(c/0.5) (1 − S(d/(g + 516))). Snap both x edges and adjacent y edges. Use the strip top for x. The storyboard crops the 4 pt gap above the panel.

[Storyboard](storyboards/01-genie.png) · 0 / 52 / 104 / 156 / 208 / 260 ms. Opening, centred 24 pt example anchor. The landing matches 06 at 260 ms.

## 02 · Main ↔ For the Nerds

**Trigger**  
Select FOR THE NERDS or Back. Remove settings and its dimmer at 0 ms on navigation.

**Duration**  
either 200 ms

**Start delay**  
0 ms

**Curve**  
Linear between the listed keyframes.

**Motion**  
Translate the complete outgoing and incoming pages together with their headers, art and controls. Clip both to x [0,320), y [0,516). No vertical displacement. Forward clips the outgoing left and incoming right. Back clips the outgoing right and incoming left. Each loses abs(x) pt at that edge. Treat outside samples as background. Mix the two opaque page rasters by the listed weights over #121833, without sequential alpha darkening.

**Interruption**  
Clicks and focus go to the page being entered at 0 ms. Use destination coordinates. Reverse by tracing the same timeline backwards from the current sample at 1 ms per ms. Never restore the settings overlay.

**Reduce Motion**  
Instant destination.

### forward

| ms | out x pt | out opacity | in x pt | in opacity |
|---|---|---|---|---|
| 0 | 0 | 1 | 24 | 0 |
| 50 | -6 | 0.75 | 18 | 0.25 |
| 100 | -12 | 0.5 | 12 | 0.5 |
| 150 | -18 | 0.25 | 6 | 0.75 |
| 200 | -24 | 0 | 0 | 1 |

### back

| ms | out x pt | out opacity | in x pt | in opacity |
|---|---|---|---|---|
| 0 | 0 | 1 | -24 | 0 |
| 50 | 6 | 0.75 | -18 | 0.25 |
| 100 | 12 | 0.5 | -12 | 0.5 |
| 150 | 18 | 0.25 | -6 | 0.75 |
| 200 | 24 | 0 | 0 | 1 |

[Storyboard](storyboards/02-navigation.png) · 0 / 50 / 100 / 150 / 200 ms. Forward from the day panel to recorded Numbers.

## 03 · Numbers ↔ Graphs

**Trigger**  
Choose the other lab tab.

**Duration**  
travel and blend 160 ms

**Start delay**  
0 ms

**Curve**  
cubic-bezier(0.2, 0, 0.2, 1)

**Motion**  
Keep the header and lab at rest. Within x 18–302, y 125–157 move the 142 × 32 pt selection from x 18 to 160 or back. Tint #46F4FF at 0.22 over the well, with a 3 pt opaque cyan underline at y 154. Keep labels stationary. At 0 ms change selected text to cyan and deselected to muted. Below y 157 blend old content 1 → 0, new 0 → 1 by complementary weights. Start 10 at the same 0 ms when entering Graphs. Tab travel ends at 160 ms, bars at 220 ms.

**Interruption**  
Reverse from the current tint position and blend weights. Scale 160 ms by remaining travel fraction. Freeze outgoing bar heights during their fade. If reversed before hidden, resume growth from those heights.

**Reduce Motion**  
Instant selection and final bars.

[Storyboard](storyboards/03-tabs.png) · 0 / 40 / 80 / 120 / 160 / 220 ms. Numbers to Graphs, including the last 60 ms of bar growth.

## 04 · Control feedback

**Trigger**  
Pointer enters or exits, primary down, up inside, drag out, cancellation or keyboard activation.

**Duration**  
hover in 60 ms · hover out 60 ms · press 40 ms · release 80 ms · toggle travel 80 ms

**Start delay**  
0 ms

**Curve**  
cubic-bezier(0.2, 0, 0.2, 1)

**Motion**  
Hover treatment opacity 0 → 1, exit 1 → 0. Press translates only the drawn control or row contents y 0 → 2 pt, release 2 → 0 pt. Press treatment weight 0 → 1 on down and 1 → 0 on release. Do not move hit boxes, row backgrounds or neighbouring items. Hover remains while inside. On release commit at once and animate the resulting state. Disabled controls keep existing colours and have no feedback.

**Interruption**  
Retarget from current offset and treatment weights. Drag out cancels the press, re-entry while held restores it. On up outside do not activate. If removed, cancel immediately. Each new phase uses its own duration.

**Reduce Motion**  
Instant colour and toggle changes, no vertical travel.

| Control | Treatment |
|---|---|
| Top up and UPDATE | Move entire slab or chip. Hover adds a 1 pt inside #F4F6FF keyline following the existing silhouette. Press changes main fill to shade, ink remains #091633. For outlined Cancel, keep background and change outline and lettering from main to shade. |
| Minus and plus | Move the 36 × 28 pt tile. Hover well → track. Press track → line and main glyph → text. |
| Menu rows | Hover background → well, text → main. Press well → track, text → #F4F6FF. Translate label only. |
| Toggles | Use menu row treatments. Translate label and switch together. Track stays #283455, 32 × 14 pt. At accepted change move 14 × 14 pt thumb x 0 ↔ 18 within the track and mix muted ↔ main over 80 ms concurrent with release. |
| Back arrow | Keep 39 × 38 pt target fixed. Hover cyan → text, press text → cyan shade. Move arrow only. |

[Storyboard](storyboards/04-controls.png) · 0 / 60 / 100 / 140 / 180 ms. Independent control examples. Enter at 0, down at 60, release inside at 100. The toggle switches on. Other examples isolate feedback before any navigation or replacement.

## 05 · Mode selector

**Trigger**  
Accepted AUTO, MANUAL or OFF selection.

**Duration**  
slide 150 ms

**Start delay**  
0 ms

**Curve**  
cubic-bezier(0.2, 0, 0.2, 1)

**Motion**  
In the well x 20–300, y 391–427, interpolate left and right edges together. Tint main at 0.22 and draw the opaque 3 pt main underline at y 424. Keep all labels stationary. Switch selected text muted → main and old text main → muted at 0 ms. Skip intermediate selections when crossing two cells. Mode-dependent controls update immediately.

**Interruption**  
From both current edges, target the newly selected bounds over 150 ms. Do not wait for earlier mode changes.

**Reduce Motion**  
Instant final selection.

| Mode | Left pt | Right pt |
|---|---|---|
| AUTO | 20 | 113.5 |
| MANUAL | 113.5 | 206.5 |
| OFF | 206.5 | 300 |

[Storyboard](storyboards/05-selector.png) · 0 / 30 / 60 / 90 / 120 / 150 ms. AUTO to MANUAL with cyan held constant.

## 06 · Battery fill

**Trigger**  
Genie lands on main, or a visible battery reading changes.

**Duration**  
opening 240 ms · live 140 ms

**Start delay**  
0 ms

**Curve**  
cubic-bezier(0.2, 0, 0.2, 1)

**Motion**  
Before 01 capture set fill width and shade width to 0 pt. Keep both at 0 through landing. At landing start the 240 ms reveal from 0 to W. For a live change move the existing edge from W(old) to W(new) in 140 ms in either direction. W(q) = snap(280 × clamp(q,0,100)/100). Preserve gaps and the partial last segment. The charge number always shows the actual reading, never a tween. Keep the marker visible for limits below 100. No fade or translation of the meter.

**Interruption**  
During entry use the latest reading at landing. During fill retarget from the drawn edge, preserving the opening deadline. During live changes retarget from the drawn edge over 140 ms. Missing charge immediately clears fill, preserving the existing unknown label. On hide freeze the closing picture and cancel playback.

**Reduce Motion**  
Actual W from first display, instant updates.

Meter x 20, y 273, width 280, height 28. Track y 278–296, shade y 293–296. For i = 0…19, pitch = 282/20 pt. Segment spans 20 + snap(i × pitch) to 20 + snap((i + 1) × pitch − 2). Clip main and shade to segments. Empty areas show track or 07 stripes.

[Storyboard](storyboards/06-battery.png) · 260 / 308 / 356 / 404 / 452 / 500 ms. From icon click. 80% reading and 80% limit. First sample is also the final frame of 01, cropped to the readout and track.

## 07 · Limit marker and stripes

**Trigger**  
Effective limit changes, including top up, OFF and restoration.

**Duration**  
travel 160 ms

**Start delay**  
0 ms

**Curve**  
cubic-bezier(0.2, 0, 0.2, 1)

**Motion**  
Move marker centre and stripe clip together from X(old) to X(new). X(limit) = 20 + snap(280 × limit/100). Treat absent limit or 100 as x 300 with marker hidden. Clip stripes to [X,300) inside unfilled segments. Maintain one pattern phase anchored at x 20. Marker is 4 × 28 pt #F4F6FF at y 273 with 2 pt background gutters on both sides, drawn above fill. Keep the printed limit current from 0 ms.

**Interruption**  
Use the displayed X for the next 160 ms move. At the right edge clip the marker assembly to the meter. Hide it exactly at X = 300 and restore it immediately below 300. Do not slide the hatch texture.

**Reduce Motion**  
Instant marker and mask.

#415179 on #283455, 7 pt horizontal pitch. At local track coordinates u = x − 20, v = y − 278, paint where positive modulo (u + v + 2, 7) is below 3 pt. This is a stepped rising diagonal. Charge covers stripes.

[Storyboard](storyboards/07-limit.png) · 0 / 40 / 80 / 120 / 160 ms. 80 → 95% cap at 62% charge. Centre x 244 → 286 pt.

## 08 · Glow palette

**Trigger**  
Main panel changes between cyan, lime, orange or red.

**Duration**  
transition 120 ms

**Start delay**  
0 ms

**Curve**  
Hold each listed pair until the next time. Columns are ms, main hex, shade hex.

**Motion**  
Switch main and shade as one pair. Apply to the panel bolt, active status, meter fill and shade, selected mode tint, underline, enabled controls and other existing glow consumers. Preserve their normal alpha and disabled states. Keep the menu bar battery icon unchanged. Leave lab cyan, error colours, text neutrals, scene and sprite pixels untouched. No global panel tint.

**Interruption**  
At a new target use the visible pair as the source. At 0, 30, 60, 90, 120 ms mix 0, 25, 50, 75, 100% of the destination in encoded sRGB per channel, rounding halves up. A repeated target does not restart.

**Reduce Motion**  
Instant endpoint pair.

| Direction | 0 ms | 30 ms | 60 ms | 90 ms | 120 ms |
|---|---|---|---|---|---|
| cyan to lime | #46F4FF / #13B7D2 | #5EF4C6 / #29B69E | #76F38D / #40B569 | #8EF353 / #56B435 | #A6F21A / #6CB300 |
| cyan to orange | #46F4FF / #13B7D2 | #74E3C7 / #45A89E | #A3D28F / #769969 | #D1C157 / #A88935 | #FFB01F / #D97A00 |
| cyan to red | #46F4FF / #13B7D2 | #74C9D5 / #3C91AA | #A39DAA / #666B83 | #D17280 / #8F445B | #FF4655 / #B81E33 |
| lime to cyan | #A6F21A / #6CB300 | #8EF353 / #56B435 | #76F38D / #40B569 | #5EF4C6 / #29B69E | #46F4FF / #13B7D2 |
| lime to orange | #A6F21A / #6CB300 | #BCE21B / #87A500 | #D3D11D / #A39700 | #E9C11E / #BE8800 | #FFB01F / #D97A00 |
| lime to red | #A6F21A / #6CB300 | #BCC729 / #7F8E0D | #D39C38 / #92691A | #E97146 / #A54326 | #FF4655 / #B81E33 |
| orange to cyan | #FFB01F / #D97A00 | #D1C157 / #A88935 | #A3D28F / #769969 | #74E3C7 / #45A89E | #46F4FF / #13B7D2 |
| orange to lime | #FFB01F / #D97A00 | #E9C11E / #BE8800 | #D3D11D / #A39700 | #BCE21B / #87A500 | #A6F21A / #6CB300 |
| orange to red | #FFB01F / #D97A00 | #FF962D / #D1630D | #FF7B3A / #C94C1A | #FF6148 / #C03526 | #FF4655 / #B81E33 |
| red to cyan | #FF4655 / #B81E33 | #D17280 / #8F445B | #A39DAA / #666B83 | #74C9D5 / #3C91AA | #46F4FF / #13B7D2 |
| red to lime | #FF4655 / #B81E33 | #E97146 / #A54326 | #D39C38 / #92691A | #BCC729 / #7F8E0D | #A6F21A / #6CB300 |
| red to orange | #FF4655 / #B81E33 | #FF6148 / #C03526 | #FF7B3A / #C94C1A | #FF962D / #D1630D | #FFB01F / #D97A00 |

[Storyboard](storyboards/08-glow.png) · 0 / 30 / 60 / 90 / 120 ms. Four independent meter details show the four transitions listed in the left margin. All 12 directions are specified.

## 09 · Settings reveal

**Trigger**  
Open the three-dot menu, dismiss it, or click outside.

**Duration**  
open 140 ms · close 100 ms

**Start delay**  
0 ms

**Curve**  
cubic-bezier(0.2, 0, 0.2, 1)

**Motion**  
Keep the menu fixed at x 94, y 44, width 214, height 154 pt including the 2 pt border. Reveal with a top-anchored rectangular clip height 0 → 154. Black dimmer below header, x 0–320, y 44–516, opacity 0 → 0.35. Dots muted → main at 0 ms. Close reverses clip and opacity, restoring muted dots at 0 ms. Menu artwork remains opaque. No scaling.

**Interruption**  
Retarget from visible height and opacity. Multiply the new duration by remaining fraction. The open menu accepts clicks at final locations immediately. Outside dismissal consumes that click. On focus loss or navigation remove overlay instantly.

**Reduce Motion**  
Instant final clip and dimmer.

[Storyboard](storyboards/09-settings.png) · 0 / 35 / 70 / 105 / 140 ms. Opening over the day panel.

## 10 · Graph bars and pointer

**Trigger**  
Graphs enters, pointer enters a plot, moves between slots or exits.

**Duration**  
entry 220 ms · highlight in 60 ms · highlight out 60 ms

**Start delay**  
0 ms

**Curve**  
cubic-bezier(0.2, 0, 0.2, 1)

**Motion**  
All bars grow together from height 0 to final height H, with fixed x, width and baseline. Keep axes, dashed lines, headings and values stationary. Use the 03 content opacity if switching tabs. Inside the hovered slot behind its bar, track opacity 0 → 1 on entry and 1 → 0 on exit. Change readout at 0 ms. When crossing slots move the highlight immediately without a trail, preserving current opacity. Keep the existing bar colour.

**Interruption**  
Hit-test full plot even during growth. Re-enter from current opacity. On data refresh retarget heights from displayed values for the remaining entry time, then use direct updates. On tab exit follow 03. On hide cancel and clear hover.

**Reduce Motion**  
Instant final heights, readout and highlight.

Plot width 280 pt, height 55 pt, baseline thickness 1.5 pt. Baseline y = 244, 346.5, 449. Daily, weekday and hourly counts N = 28, 7, 24. Local slot width w = 280/N. Left edge of plot x 20. Bar width b = min(snap(w − 2),26). Bar x = 20 + snap((i + 0.5)w − b/2) for zero-based i. H = max(2,snap(55 × clamp(value,0,100)/100)). Missing is blank, zero ends as a line-coloured 2 pt stub. Highlight x = 20 + snap(iw), width snap(w), height 55. Hit index = clamp(floor(localX/w),0,N − 1). Draw threshold dashes above bars.

[Storyboard](storyboards/10-graphs.png) · 0 / 55 / 110 / 220 / 250 / 280 ms. Daily Drop detail at full layer opacity. Pointer enters slot 10 (one-based) at 220 ms. Last two samples show the highlight with the reference readout.

