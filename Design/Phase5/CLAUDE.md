# Phase 5: security fixes, moving clouds, the flying cape and a living lab

The full plan for PixelCap's next two releases. The main `CLAUDE.md` still applies; where this file is more specific, it wins for this work.

**Status 2026-12-14:** security fixes and the 20% alert built, not released. The afternoon and holding sample is drawn and passed Claude's checks; it waits for the owner's approval. Start a step only when the owner says so.

---

## 1. What we're making

| Release | What the owner gets | Who |
|---|---|---|
| **v0.10.1** | Safer updates, cleaner builds, and a notification at 20% battery. Nothing looks different | Claude |
| **v0.11.0** | Clouds drift across all four skies and VOLT's cape flies in the wind, while the panel is open. The lab on For the Nerds comes alive too: clouds, cape, bubbles and the wave on the screen | ChatGPT draws, Antigravity builds, Claude reviews |

After these: the manual battery checklist (main `CLAUDE.md` §9.2), then v1.0.0.

### Who does what

| | Does | Never does |
|---|---|---|
| **Owner** | Says when to start, approves the look, passes files along, says "release it" | |
| **ChatGPT** | Artwork, motion values, design notes | App code |
| **Antigravity** | Builds the UI and its tests, in its own worktree | Push, merge, tag, release, or edit the specs |
| **Claude** | Security fixes, review, measuring, merging, specs, releases | Release without the owner's yes |

### Order

| Step | Who | Starts when | Done when |
|---|---|---|---|
| 1. Security fixes (§2) | Claude | owner says "do the security fixes" | tests and CI pass |
| 2. Release v0.10.1 | Claude | owner says "release it" | published files verified |
| 3. Sample art (§4, part 1) | ChatGPT | owner pastes the prompt | owner likes `preview-sample.gif` |
| 4. All the art (§4, part 2) | ChatGPT | owner approves the sample | zip attached to Claude's chat |
| 5. Check the art (§5) | Claude | zip arrives | every check passes |
| 6. Build (§6) | Antigravity | Claude sends the brief | tests pass three times |
| 7. Review (§7) | Claude | Antigravity reports | budgets met, merged, CI green |
| 8. Release v0.11.0 | Claude | owner says "release it" | published files verified |

Steps 1 and 3 can overlap: they touch different files.

---

## 2. Security fixes (Claude, v0.10.1)

From the read-only audit of 2026-12-14, which found nothing critical or high. One commit each.

### 2.1 Release setup
**Files:** `.github/workflows/ci.yml`, `release.yml`, `Makefile`
- Pin `actions/checkout` to the full commit of v4.4.0, `11d5960a326750d5838078e36cf38b85af677262`, with the version in a comment. Check it again before using it.
- `release.yml` stops before building unless the tag matches `^v[0-9]+\.[0-9]+\.[0-9]+$`.
- Quote `"$(VERSION)"` in the `Makefile`.

**Check:** good and bad tag names against the same pattern in a shell; CI passes.

### 2.2 Download limits
**Files:** `Sources/PixelCap/Updater.swift`, `Sources/PixelCapCore/Update.swift`

| Download | Limit |
|---|---|
| Release details | 1 MB |
| Signature | 4 KB |
| App archive | 50 MB (v0.10.0 is 3.4 MB) |

- Refuse early if the server announces more, and stop as soon as more arrives, because the announced size can be missing or wrong.
- `Release(github:)` accepts only `https` links on `github.com`. GitHub then redirects to its own file servers, which must keep working.
- `Updater.standard` accepts only an `https` feed. The plain initialiser stays open for tests, which use local files and a local server.

**Check:** exactly at the limit, one byte over, a wrong announced size, none announced, and a wrong host. The installed app is untouched after each refusal.

### 2.3 Swapping the app
**File:** `Sources/PixelCap/Updater.swift`
- Today the old app moves out and then the new one moves in. A crash between the two leaves no app in Applications.
- Swap both in one step with `renamex_np` and `RENAME_SWAP`. If the disk doesn't support it, fall back to today's two moves, which undo themselves on failure.
- Probe it first on a practice folder on this Mac.
- `reopenAfterQuit` uses `/bin/sleep` and `/usr/bin/open` by full path.

**Check:** a practice app is replaced and its signature is still valid; a failed swap leaves the old app working; the fallback works.

### 2.4 Clean builds
**Files:** `Scripts/make-app.sh`, `Scripts/make-dmg.sh`
- Delete `dist/PixelCap.app` before building it, so removed files can't linger.
- Delete the disk image's temporary folder on exit.

**Check:** put a stray file in the old bundle, build, and confirm it's gone.

### 2.5 History cap
**File:** `Sources/PixelCapCore/UsageHistory.swift`
- `UsageCharts` only walks the hours inside the 28 days it shows. Today a damaged file claiming 1,000 years takes 14 s; 10 years takes 0.15 s.

**Check:** graphs are identical for normal history; a 1,000-year stretch finishes at once; `PixelCapCore` coverage doesn't drop.

### 2.6 Looked at and left alone

| Suggestion | Why not |
|---|---|
| Approval step for the signing key | One person has access, so it would only add a click |
| Tighter permissions on `history.json` | macOS already keeps other accounts out of `~/Library` |
| Passing the signing key another way locally | Releases are signed on GitHub |
| Extra null checks in the C code | Every caller is ours and passes valid pointers |

### 2.7 The 20% alert
**Files:** `Reminder.swift`, `AppModel.swift`. With REMINDERS on, PixelCap sends "Time to charge" when the battery drops to 20%, once per run-down, in every mode. It uses the existing `batteryLow` event, so there's no new timer.

### 2.8 One thing to know about testing updates
Updating **to** v0.10.1 uses the updater inside v0.10.0. The new updater first runs for real when going from v0.10.1 to v0.11.0, so §2.2 and §2.3 need their automated tests to be thorough, and the DMG is the way back if that update fails.

---

## 3. How the moving scene works

### 3.1 The rules

1. **Standing still, it looks exactly like today.** Tick 0 is the approved Phase 4 scene and Phase 3 sprite.
2. **One wind.** The cape already flies to the left in every pose, so the clouds drift left.
3. **One clock, 8 ticks a second.** Clouds and cape share it. It suits pixel art and it's cheap.
4. **It moves only while the owner can see it.**
5. **Only clouds and cape move.** Not the sun, moon, buildings, windows, flames, sparks or VOLT's body.

### 3.2 When it moves

| Situation | Clouds and cape |
|---|---|
| Panel open on the main page | move |
| Menu open, banner showing, or VOLT reacting | keep moving |
| Panel opening or closing (genie) | frozen where they are |
| Panel closed | frozen, no timer at all |
| For the Nerds open | the rooftop is frozen; the lab moves instead (§3.6) |
| Display asleep, screen locked, or panel fully covered | frozen, no timer |
| Reduce Motion or Low Power Mode | still, showing tick 0 |

Reopening continues from where it stopped, so nothing jumps when the genie lands.

### 3.3 Layers, back to front

| # | Layer | Source size | Moves |
|---|---|---|---|
| 1 | `sky-<time>.png`: sky, sun or moon, no clouds | 640 × 320 px, opaque | no |
| 2 | `clouds-<time>.png`: clouds only | 1280 × 320 px, transparent | yes |
| 3 | `city-<time>.png`: haze, hills, buildings, railings, roof | 640 × 320 px, transparent sky | no |
| 4 | VOLT, current cape frame | 298 × 298 px | cape only |
| 5 | Reaction effects, then banners | as today | as today |

Clouds pass in front of the sun and behind the buildings, as painted now. The existing 320 × 160 pt size and 152 pt centre crop don't change.

### 3.4 Numbers

| | Value |
|---|---|
| Clock | 8 ticks a second (125 ms) |
| Clouds | 4 source px (2 pt) left each tick: 16 pt a second, faster at the owner's request (2026-12-14) |
| Cloud loop | 1280 px, 320 ticks, 40 s, with no visible seam |
| Cape | 6 frames per pose, frame 0 is today's sprite |
| Cape speed | ticks per frame, starting point: holding 2, charging 1, low 3, hot 2. ChatGPT may tune them |

`cloudOffsetPx = (tick * 4) % 1280`, and `capeFrame = (tick / ticksPerFrame) % 6`.

### 3.5 Budgets

Measured on this Mac in a release build, panel open for at least 10 s. A rough prototype on 2026-12-14 gave 1.3% at 8 ticks a second, about 0.01% closed, and 3 MB extra.

| | Must stay under |
|---|---|
| CPU, panel open and moving | 2% of one core |
| CPU, closed or still | 0.1% of one core |
| Extra memory | 10 MB over today's 32 MB |
| Extra art in the app | 4.5 MB |

If moving costs more than 2%, try 6 ticks a second, then 4, before adding complexity.

**Known trap:** `TimelineView` cost about 5% in the prototype at every speed, even with the panel closed. A simple sleeping task that ends when the scene stops cost almost nothing.

### 3.6 The lab

The picture above the tabs on For the Nerds, `scene-lab.png` (640 × 156 px, shown at 320 × 78 pt). It uses the same clock, rules and budgets, on all three tabs. Only one page ever moves at a time.

| Layer, back to front | Moves |
|---|---|
| `lab-sky.png`: window sky and moon, opaque | no |
| `lab-clouds.png`: 1280 × 156 px, transparent | left, 2 px each tick, as the view is smaller |
| `lab-front.png`: city, window frame, bench, VOLT without his cape tail, with no bubbles and a blank screen | no |
| `lab-cape-0` to `5.png` | 6 frames, flying left |
| `lab-bubbles-0` to `7.png` | 8 frames: they rise from the flask and vanish |
| `lab-wave-0` to `7.png` | 8 frames: the wave scrolls across the screen |

The last three are small crops whose positions are in `wind-values.json`. Frame 0 of everything, stacked, is today's `scene-lab.png`, except within 2 px of a cloud's edge. The test tubes, the liquid, the buttons and VOLT's body stay still. The text and graphs below never move because of this.

---

## 4. ChatGPT: design prompt

Paste everything in the box into the ChatGPT design chat.

````text
PixelCap Phase 5: moving clouds and VOLT's flying cape. You are the senior designer. Deliver artwork, motion values and notes only, no app code.

GOAL
Make the rooftop feel alive while the panel is open: clouds drift across the sky and VOLT's red cape flies in the wind. Everything else stays still. When motion is off, the scene must look exactly as it does today.

LOOK AT FIRST (repo: ~/Developer/pixelcap)
- Design/Phase5/CLAUDE.md, section 3 (how it works)
- Resources/Art/scene-morning.png, scene-afternoon.png, scene-evening.png, scene-night.png
- Resources/Art/volt-holding.png, volt-charging.png, volt-low.png, volt-hot.png
- Design/Phase4/design-spec.md and Design/Phase3/design-spec.md
If you can't open any of these, tell me which and stop. Don't redraw them from memory.

WORK IN TWO PARTS. STOP AFTER PART 1 AND WAIT FOR MY APPROVAL.
Part 1, the sample: afternoon sky with the holding pose only. Send preview-sample.gif, its layers and its six cape frames.
Part 2, after I approve: the other three skies, the other three poses and the lab, then the full zip.

MOTION
- One clock, 8 ticks a second.
- Wind blows to the LEFT. The cape already flies left in every pose, so clouds drift left.
- Clouds move 4 source pixels left each tick and loop after 1280 pixels (40 seconds). In the lab, 2 pixels each tick.
- The cape has 6 frames that loop. Choose how many ticks each frame lasts, per pose. Start from holding 2, charging 1, low 3, hot 2. Low should feel tired, charging lively.
- Calm, not busy. No flashing, blur, fades, rain, birds or new objects.

PART A: SKY LAYERS, for each time of day
1. sky-<time>.png, 640 x 320, fully opaque. Sky and sun or moon, with the clouds removed and the sky behind them painted in.
2. clouds-<time>.png, 1280 x 320, transparent. Clouds only. The left 640 px holds today's clouds in exactly today's positions. The right 640 px holds new clouds in the same style. Clouds that touch an edge must continue across it. The right edge must join the left edge with no visible seam.
3. city-<time>.png, 640 x 320. Haze, hills, buildings, windows, railings and roof. Transparent wherever the sky shows.

Rules for the layers:
- Stacked as sky, clouds at position 0, then city, they must reproduce scene-<time>.png, except within 2 px of a cloud's edge. There, clean art wins: a moving cloud may not carry the colour of what was behind it, and the sky may not keep a ghost of where a cloud was.
- Clouds go in front of the sun or moon and behind every building.
- Every pixel is either fully opaque or fully transparent. Hard edges, same pixel block size as now.
- The top 8 px and bottom 8 px of each image are hidden.
- VOLT covers much of the middle, so the movement must also read at the left and right.

PART B: CAPE FRAMES, for each pose
- volt-<pose>-1.png to volt-<pose>-5.png, 298 x 298, transparent. Frame 0 is the existing volt-<pose>.png, unchanged. Don't send a new one.
- Only the loose cape tail on VOLT's left side of the picture moves. The scarf around his neck stays fixed, and the tail stays attached to it.
- Give one rectangle per pose, the cape box, that contains all the movement. Outside it, every pixel must be identical to frame 0, including transparency. Build each frame by editing the cape in the original file. Don't regenerate VOLT: even tiny changes make him flicker.
- Where the moving tail uncovers something, paint what belongs there: transparency, arm, body or flame.
- Keep the cape at least 2 px inside the image edge.
- Same reds, dark outline and pixel size as now. The cape keeps about the same length and weight in every frame.
- Frame 5 must flow back into frame 0.
- In the charging pose, don't touch the bolt, the sparks or the raised arm. In the hot pose, don't move the flames.

PART C: THE LAB (Part 2 only)
Read section 3.6. Source: Resources/Art/scene-lab.png, 640 x 156.
- lab-sky.png (opaque), lab-clouds.png (1280 x 156, transparent, seamless loop) and lab-front.png (transparent where the window sky shows). Same layer rules as Part A.
- lab-front.png has no cape tail, no bubbles, and an empty monitor screen. Paint what belongs behind them.
- lab-cape-0 to 5, lab-bubbles-0 to 7 and lab-wave-0 to 7: small crops, each set one fixed size, with frame 0 exactly as painted now.
- The cape flies left like the rooftop one. The scarf at the neck stays fixed.
- Bubbles rise from the flask's neck, drift slightly and vanish before the top edge. No more than five at once.
- The wave scrolls smoothly across the monitor and joins up with itself. It stays inside the screen.
- People read numbers just below this picture, so keep it calm.
- Frame 0 of every set, stacked, must reproduce scene-lab.png, except within 2 px of a cloud's edge, as in Part A.
- Add to wind-values.json, under lab: cloudPxPerTick, and for cape, bubbles and wave: rect [x, y, width, height], framesCount and ticksPerFrame.

TECHNICAL LIMITS
- PNG, sRGB, 8-bit. sky and city at most 250 KB each, clouds at most 120 KB each, cape frames at most 120 KB each. At most 4.5 MB of new art in total.
- VOLT is drawn 149 x 149 pt at panel (85.5, 42) pt. The scene is 320 x 152 pt at panel (0, 44) pt.
- VOLT's reactions are drawn over him and move him by a few points. The cape must look right while that happens.

DELIVER one zip named PixelCap-Phase5-Design.zip containing:
1. art/ : 4 sky, 4 clouds, 4 city, 20 cape and 25 lab files, named as above
2. previews/ : an animated GIF or WebP for each time of day, for each pose and for the lab, at real speed
3. storyboards/ : all 6 cape frames in a row for each pose; each sky at ticks 0, 80, 160, 240 and 319
4. wind-values.json : ticksPerSecond, cloudPxPerTick, cloudLoopPx, direction, and for each pose framesCount, ticksPerFrame and capeBox [x, y, width, height]
5. design-spec.md : what moves, what never moves, and why
6. decisions-and-checks.md : your choices, every check with its result, and anything you couldn't check
Don't include a CLAUDE.md file.

CHECK BEFORE DELIVERING, with a script and not by eye, and report the numbers
- Sizes, colour space, file sizes, and that the layers contain no half-transparent pixels.
- The stacked layers against each scene-<time>.png: how many pixels differ.
- Each cape frame against frame 0 outside the cape box: must be 0 different pixels.
- The cloud loop: no seam between column 1279 and column 0.
- VOLT stands out from the clouds in every sky.
- Use made-up battery numbers only. The repo is public.
````

---

## 5. Claude: checks before any code is written

Run by script on the delivered files. If one fails, send it back to ChatGPT with the exact file and numbers. Don't repair the art by hand.

**Done 2026-12-14.** The art passed and is committed in this folder. The last box, the owner's look at the other skies, poses and lab, happens in the built app.

- [x] All 57 art files are present, with the right names, sizes, sRGB and file sizes
- [x] Sky is fully opaque; clouds and city contain only alpha 0 or 255
- [x] Sky + clouds at 0 + city equals `scene-<time>.png`, except within 2 px of a cloud's edge
- [x] Clouds keep no pale or dark fringe when they move, and no ghost outline stays in the sky (found 2026-12-14: an exact match had caused both)
- [x] Clouds never show in front of a building at any of the 1280 positions
- [x] Both cloud joins are clean: column 639 to 640, and 1279 to 0
- [x] Every cape frame equals frame 0 outside its cape box, including alpha
- [x] The cape stays 2 px inside the image, and inside the scene during every reaction
- [x] `wind-values.json` matches §3.4, or the change is explained
- [x] No personal details in the files or their metadata
- [x] The lab's frame 0 layers equal `scene-lab.png` by the same rule, and nothing outside the three crops changes except clouds
- [ ] The previews look right to the owner (the afternoon sample was approved)

Then copy everything except `CLAUDE.md` into `Design/Phase5/` and commit.

---

## 6. Antigravity: build brief

Claude sends the box below with `delegate_task`: provider `antigravity`, model `gemini-4-neon`, `thought_level` high, isolation `worktree`, mode `async`. The art must be committed first.

````text
You are the UI developer on PixelCap, a pixel-art macOS menu bar app (Swift Package Manager, Command Line Tools only, no Xcode). Work only in your own checkout, on its current branch. Do the work yourself, with no subagents.

GOAL
While the panel is open, clouds drift across the rooftop sky and VOLT's cape flies. The approved design is in Design/Phase5.

READ FIRST
- CLAUDE.md sections 1, 5.8, 7, 8 and 9, and FRONTEND_CONTRACT.md "Motion"
- .claude/skills/ponytail/SKILL.md and .claude/skills/graphify/SKILL.md: keep the change small, and outline big files before opening them
- Design/Phase5/CLAUDE.md section 3 (the rules), design-spec.md, wind-values.json, decisions-and-checks.md
- Sources/PixelCap/UI: PixelComponents.swift (SceneView, SceneBackdropHost, SceneFadeView), VoltReactionView.swift, PanelView.swift, PanelWindow.swift, Motion.swift (PanelSession), Theme.swift (Art), Genie.swift
- Tests: SceneTests.swift, ReactionTests.swift, MotionTests.swift, and the snapshots test in AppTests.swift

WHAT TO BUILD
1. Art. Copy the 12 layers, 20 cape frames and 25 lab files from Design/Phase5/art into Resources/Art byte for byte. Remove the four scene-<time>.png files and scene-lab.png from Resources/Art: the layers replace them. First move scene-lab.png to Design/Phase5/reference/ for the tests (the one change you may make in Design/). The other originals stay in Design/Phase4/art. The four volt-<pose>.png files are frame 0 and don't change. Update Art.names.
2. Pure logic in a new Sources/PixelCap/UI/SceneWind.swift: the constants, cloud offset for a tick, cape frame for a tick and pose, and whether the scene may move. No views in it, so it can be tested directly.
3. One clock: a small ObservableObject holding the tick, owned by PanelView so it survives the For the Nerds page. Only the cloud view and the VOLT sprite view observe it. PanelView, SceneView and ReactionRunner must not re-evaluate on a tick.
   Drive it with a task that sleeps between ticks and ends when the scene may not move. Don't use TimelineView, a repeating Timer, a display link or a repeatForever animation: TimelineView cost 5% CPU even with the panel closed.
   Stopping keeps the tick. Starting continues from it.
4. The rooftop moves only when all of these are true: the panel has landed and is open, the main page is showing, the window is really visible (use the window's occlusionState, which also covers a sleeping display and the lock screen), Reduce Motion is off, and Low Power Mode is off. With Reduce Motion or Low Power Mode, show tick 0. In every other stopped case, stay frozen on the current tick.
5. Sky: draw sky, then clouds, then city. Draw the cloud strip twice, side by side, so it never runs out. Move it in whole device pixels with interpolation off, so it stays sharp on 1x and 2x screens.
6. The Phase 4 fade between times must look the same as now. Each time's three layers fade as one picture: flatten the incoming group (compositingGroup) before applying opacity, or the old city will show through. Both skies use the same tick.
7. VOLT: the resting sprite and VoltReactionLayer both show the current cape frame. A pose change uses the same tick. A tick must never restart a reaction, change its id or move VOLT.
8. The genie pictures show the current tick, so nothing jumps when the panel lands or leaves.
9. The lab on For the Nerds (section 3.6) uses the same clock and the same conditions, except that For the Nerds must be the page showing. Only its own small views observe the clock: the tabs, text and graphs below must not re-evaluate on a tick. During the page slide both pictures are frozen.

RULES
- No Canvas for anything that moves (it costs 50 to 90 MB).
- Nothing may run while the panel is closed or while the visible scene is still.
- A Task inside a SwiftUI view captures stale plain properties and environment values. Change state in the task and decide in .onChange, or key the task on the condition.
- No new dependency, setting or feature. Keep it small, and match the surrounding style and comment density.
- Decoration stays out of clicks and VoiceOver.
- Never launch PixelCap, dist/PixelCap.app or a second copy of it. Don't change charge settings. No network requests.
- Made-up battery numbers only; no personal details. The repo is public.
- Don't edit any CLAUDE.md, FRONTEND_CONTRACT.md, README.md, Design/, the version, the updater, the scripts or the workflows. Don't push, merge, tag or open a PR.

TESTS (Swift Testing, in a new Tests/PixelCapAppTests/WindTests.swift)
- Values match wind-values.json. Shipped art is byte-identical to Design/Phase5/art.
- Offsets and frames at ticks 0, 1, 319 and 320, and at a very large tick.
- Tick 0 looks like Phase 4: each time's stacked layers against Design/Phase4/art/scene-<time>.png, allowing differences only within 2 px of a cloud's edge.
- In every cape frame, pixels outside the cape box equal frame 0.
- In a real window: sky pixels change over time at both the left and right, and VOLT's body pixels don't.
- The lab at tick 0 is the old scene-lab.png by the same rule; its clouds, cape, bubbles and wave change over time, and the tabs below don't redraw.
- On For the Nerds the rooftop's views don't update, and on the main page the lab's don't.
- The clock stops for each of: closing, the page slide, Reduce Motion, Low Power Mode, window not visible. Prove it by the tick not changing.
- Reduce Motion and Low Power Mode show tick 0. Reopening continues from the old tick.
- A reaction running while the scene moves keeps its id and finishes once.
- A Phase 4 fade while moving shows a true mixture midway, never the old city through the new one, and ends on exactly the new scene.
- Opening and closing pictures match the panel at the same tick.
- Tests must SET Reduce Motion and Low Power Mode, never read the machine's: GitHub's runner has Reduce Motion on, a 1x screen and is slow. Poll for results with generous limits. Window tests need .enabled(if:) the display is awake and !screenIsLocked.
- If a test fails, find the root cause. Don't weaken or delete existing tests. All existing snapshots must be unchanged at tick 0, apart from listed exceptions.

SNAPSHOTS
Extend the existing snapshots test, using a test-only fixed tick: each sky at ticks 0, 80, 160, 240 and 319, all 6 cape frames for each pose, and the lab at ticks 0 to 15. Compare them with Design/Phase5/storyboards and report the largest difference honestly.

BEFORE YOU FINISH
- Run (caffeinate -u -d -t 300 &), then make test three times. All must pass, with no window test skipped except snapshots.
- Run make build. Don't open the result.
- Measure CPU in a release build: 10 seconds open and moving, 10 seconds closed. Report both numbers and the memory. Don't commit the measuring code.
- Commit in clear steps. End each message with: Co-Authored-By: Gemini <noreply@google.com>
- Leave the checkout clean.

REPORT
Branch and commits; files changed; how the clock starts and stops; test counts for all three runs; snapshot differences; CPU and memory; anything you couldn't verify. Don't claim something you didn't run.
````

---

## 7. Claude: review before merging

**Code**
- [ ] Only the moving views of the visible page redraw on a tick
- [ ] No timer or task survives closing, a hidden window, Reduce Motion or Low Power Mode
- [ ] No Canvas, TimelineView or repeatForever
- [ ] No unrelated changes

**Run by Claude, not taken from the report**
- [ ] `make test` three times, then CI. GitHub tests with Reduce Motion on and a 1x screen
- [ ] Every older snapshot at tick 0 against the version before
- [ ] CPU and memory against §3.5, in a release build
- [ ] Three full 40 s cloud loops and 100 openings and closings: memory settles
- [ ] Break it on purpose: make the clock ignore closing, and confirm a test fails

**By eye**
- [ ] All four skies and four poses, from the snapshots
- [ ] The owner looks at the real app: calm or distracting? Easy to read?

**Then**
- [ ] Merge with `--no-ff`
- [ ] Main `CLAUDE.md`: §7.1 memory and CPU figures, §7.2 moving scene, §7.3 image count, §8 files, §9.1 tests, §11 status
- [ ] `FRONTEND_CONTRACT.md`: "nothing loops while it's idle" becomes "only the rooftop or the lab loops, and only while its page is visible"
- [ ] `README.md`: one line about the moving scene

---

## 8. Releasing (both versions)

1. The owner says "release it".
2. `main` is clean, equal to GitHub, and CI is green on that exact commit.
3. Tag `vX.Y.Z` and push the tag. Commits and tags use the owner's GitHub noreply address.
4. Wait for `release.yml`. If GitHub has no free Mac, the run ends with no steps run: rerun it. Any other failure: stop and find out why.
5. Write plain-language release notes with the Full Changelog link.
6. Download the published files and check the update signature against the installed app's key, the code signature, the version, the DMG, and that it's the latest release with three files.
7. Update the status in the main `CLAUDE.md`, test, commit, push.
8. The owner quits and reopens PixelCap, then clicks UPDATE.

**If a release is bad:** fix it and release a higher version. The app never installs an older one by itself, so going back means installing the earlier DMG by hand.

---

## 9. Risks

| Risk | What we do |
|---|---|
| VOLT's body changes slightly between frames and flickers | Frames must be edited, not redrawn; a script compares every pixel outside the cape box |
| Cutting out clouds leaves marks in the sky | The sample comes first; layers must rebuild today's scene |
| The sky looks busy or distracting | One slow cloud layer; the owner approves the sample and the real app |
| It uses more power than expected | Budgets in §3.5, fewer ticks if needed, off in Low Power Mode |
| The timer keeps running out of sight | Visibility is part of the rule, with a test for every case |
| The updater changes break updating | Thorough tests in §2; the DMG always works |

## 10. Not in this phase

Moving sun or moon, stars, rain, birds, blinking windows, moving flames or sparks, VOLT blinking or breathing, a second cloud layer, sounds, a setting to turn it off (Reduce Motion and Low Power Mode do that), and any motion in the menu bar icon or in the text and graphs on For the Nerds.

---

## 11. What the owner says, and what happens

| Say | What happens |
|---|---|
| **"do the security fixes"** | Claude does §2 and reports |
| *(paste the box in §4 into ChatGPT)* | ChatGPT makes the sample |
| **"approved, do part 2"** (to ChatGPT) | ChatGPT makes the rest and the zip |
| **"start coding"** (to Claude, with the zip) | Claude runs §5, then sends §6 to Antigravity |
| **"release it"** | Claude releases whichever version is ready |
| **"stop"** | Work stops at the next clean point |
