# PixelCap — Build Spec v2

PixelCap is a retro pixel-art macOS menu bar app that manages the MacBook's charge limit. It learns when the owner is away from the charger, keeps the limit at 80% when that's enough, and raises it (up to 100%) ahead of long unplugged stretches. The owner can always take over by hand.

This file is the single source of truth and replaces v1. If something here is unclear or wrong for this machine, **stop and ask**. Do not guess.

---

## 0. Prompts to paste, one at a time

| # | Prompt |
|---|---|
| 1 | `Read CLAUDE.md. Do M1 (repo + skeleton + CI) only. Show me the test output and stop.` |
| 2 | `Do M2 (charge limit, plugged in) only. Walk me through the manual check, then stop.` |
| 3 | `Do M3 (core logic + tests) only. Show the test output and stop.` |
| 4 | `Do M4 (pixel UI) only. Show the test output and screenshots, then stop.` |
| 5 | `Do M5 (auto mode, login, hardening) only. Walk me through the manual check, then stop.` |
| 6 | `Do M6 (release) only. Tag v1.0.0, show me the release link, then stop.` |

If one fails: `Mx failed: <what happened>. Find the root cause, fix only that, re-run its checks.`

---

## 1. Rules (non-negotiable)

1. **Scope.** Do only the current milestone, and edit only the files it needs.
2. **No extras.** Add no feature, dependency, setting or abstraction this spec doesn't ask for. Propose it and wait.
3. **Tests.** Logic gets tests in the same milestone. `make test` must pass.
4. **Verify before claiming.** Show the output that proves it works.
5. **Probe first.** Confirm OS and hardware behaviour on this Mac with a read-only check before depending on it.
6. **Safety.** Turning the limit off or uninstalling must restore normal charging. If macOS's interface is missing or has changed, do nothing and show `UNSUPPORTED`.
7. **Licensing.** PixelCap is MIT. `charlie0129/batt` is **GPL-2.0**: learn from its behaviour, never copy its code.
8. **Privacy.** Usage history stays on this Mac. The only network requests are the updater's (§5.6), to GitHub, and they carry nothing about the owner or the battery.
9. **Git.** One clear commit per milestone or logical step. No secrets in git. Push to `main` only after tests pass.
10. **Lean.** For code, follow `.claude/skills/ponytail/SKILL.md`: the smallest complete change. Where it differs, this file wins. Before opening a large source file, get its outline with Graphify (`.claude/skills/graphify/SKILL.md`). Briefs for other agents say the same.

---

## 2. Definition of done (v1.0.0)

- [ ] A real `PixelCap.app` in `/Applications`, installed from a `.dmg` on GitHub Releases.
- [ ] No Dock icon, no admin password, no Shortcuts setup.
- [ ] The menu bar shows a pixel battery with charge level and state.
- [ ] Clicking it opens the pixel-art panel in §7.
- [ ] **AUTO**, **MANUAL** and **OFF** modes work as described in §5.
- [ ] The panel always says why the limit is what it is.
- [ ] The limit survives sleep, quitting the app and a reboot.
- [ ] OFF and uninstall restore normal charging.
- [ ] Unit tests pass locally and in CI, and the checklist in §9 passes on the owner's Mac.

---

## 3. Facts established on this Mac (2026-12-12)

MacBook, Apple M4 (`Mac16,13`), macOS 27.2.1 (26B131).

| Fact | Evidence |
|---|---|
| v1's SMC keys (`CHTE`, `CH0B`, `CH0C`) are gone | probe returned "key not found" for each |
| An unprivileged app can set macOS's own limit through `PowerUISmartChargeClient` | set 80, read back `limit=80, on=1`, then restored |
| Allowed limits are 80, 85, 90, 95, 100 | `availableChargeLimitsWithError:` |
| "Limit off" reads as `limit=100, on=0` | same test |
| Optimized Battery Charging was on, and setting a limit didn't change that | same test |
| `AppleSmartBattery` has no `Temperature` | `ioreg` |
| SMC key `TB0T` (float, °C) reads battery temperature without root | read 31.5 |
| `DesignCapacity` etc. are nested in `BatteryData` | `ioreg` |
| macOS reports Maximum Capacity 89%; computing it from raw capacity gives 85% | `system_profiler SPPowerDataType` |
| A `MenuBarExtra` app and Swift Testing both build with Command Line Tools alone | `swift build`, `swift test` |

| Turning Optimized Battery Charging off and on again works without root | toggled, read back, restored |
| The limit stays on after PixelCap quits, and `--restore` undoes everything | ran the built app, 2026-12-13 |

**Not proven yet:** that charging physically stops at the limit while plugged in, and that the limit survives sleep and reboot.

---

## 4. Architecture

One unprivileged app. PixelCap chooses the limit; macOS enforces it.

```
PixelCap.app (LSUIElement)
  PanelView / menu bar icon (SwiftUI)
        │
     AppModel ──► LimitPlanner, UsageHistory … (PixelCapCore, pure logic)
        ├──► PowerUILimiter ──► macOS PowerUIAgent   (sets the limit)
        ├──► BatteryReader  ──► IOKit, SMC read-only (charge, cycles, temp)
        ├──► Stores         ──► ~/Library/Application Support/PixelCap/
        └──► Updater        ──► GitHub Releases
```

**Build:** Swift Package Manager with Command Line Tools. **Xcode isn't required.** `Scripts/make-app.sh` assembles the `.app` bundle and ad-hoc signs it. No asset catalogs.

| Target | Purpose |
|---|---|
| `PixelCapCore` | all decision logic, no hardware access, fully tested |
| `PixelCapBridge` | small Objective-C/C layer: PowerUI client, SMC reads |
| `PixelCap` | the app |
| `PixelCapCoreTests` | Swift Testing |

---

## 5. Behaviour

### 5.1 Modes

| Mode | Limit |
|---|---|
| **AUTO** (default) | chosen by the planner (§5.3), 80–100% |
| **MANUAL** | fixed by the owner: 80, 85, 90, 95 or 100 |
| **OFF** | PixelCap's limit is removed and normal charging restored |

**Top up to 100%** works in AUTO and MANUAL. It raises the limit to 100 until the battery reaches 100% or the Mac is unplugged after charging started, then returns to the mode's limit. Tapping it again cancels it.

### 5.2 Setting the limit (`PowerUILimiter`)

Implements `protocol ChargeLimiting`. Tests use a fake.

- Load `/System/Library/PrivateFrameworks/PowerUI.framework` with `dlopen` and look up `PowerUISmartChargeClient`. Never link against it.
- Before calling a method, check that it exists **and** that its type encoding matches the one expected. Otherwise report `UNSUPPORTED`.
- Methods: `initWithClientName:`, `isMCLSupported`, `availableChargeLimitsWithError:`, `getMCLLimitWithError:`, `isMCLCurrentlyEnabled:`, `setMCLLimit:error:`, `disableMCL:`, `isSmartChargingCurrentlyEnabled:`, `enableSmartCharging:`, `disableSmartCharging:`.
- A target of 100 means no cap: use `disableMCL:`. Any other target uses `setMCLLimit:error:`.
- After every write, read the value back. A mismatch is an error shown in the panel.
- Write only when the target differs from the current value.
- **Optimized Battery Charging** also learns a routine and would compete with AUTO. When PixelCap first takes control, save whether it was on, then turn it off. On OFF or uninstall, restore the saved state. Verify this in M2.
- Keep calls off the main thread.

When PixelCap re-checks the limit: at launch, on wake, on plug or unplug, on any settings change, when the clock or time zone changes, and hourly. If it was changed elsewhere, PixelCap reapplies its own target at the next check.

### 5.3 The planner (AUTO)

The signal is **battery used while unplugged**, not general activity. Heavy use at a desk while plugged in doesn't need a fuller battery.

**Recording.** `UsageHistory` stores unplugged sessions `{start, end, startPercent, endPercent}` and the dates the app was running. Keep 8 weeks. If the app wasn't running and continuity can't be known, close the session at its last known sample. A rise of up to 2 points on battery is the battery settling, not a charge, and stays in the same session.

**Deciding.** `LimitPlanner` is a pure function of history, time and calendar:

1. Take past days of the same type (weekday or weekend) from the last 4 weeks.
2. If there are fewer than **10 weekdays** (or **4 weekend days**) recorded, return 80 with reason `LEARNING`.
3. For each of those days, look at the same 12-hour window that starts now. Take the largest battery drop among unplugged sessions that start in that window, or 0 if there are none. While plugged in, stretches that began up to an hour before the window count too, so running late doesn't lower the limit.
4. Take the larger of:
   - **usual need:** the 75th percentile of those drops
   - **weekday routine:** the second-highest drop among the same day of the week, so a heavy Tuesday counts once it has happened twice in four weeks

   A quieter weekday never lowers the limit below the usual need.
5. `limit = drop + 20` (a 20-point reserve), rounded **up** to the next 5 and clamped to 80…100.

The 12-hour window means the limit rises the evening before a busy morning, since the app can't act while the Mac sleeps. Day type is judged by each window's start date plus 6 hours, so Sunday evening plans for Monday. A window counts as recorded if the app ran on the day being planned for.

**Explaining.** The planner also returns a reason, shown in the panel:
- `LEARNING 6/10 DAYS`
- `80% IS ENOUGH TODAY`
- `95% - BUSY FROM 2PM` (median start time of the sessions that drove the decision, by the clock on those days)

**For the Nerds.** `LimitPlanner.explain` returns the working behind the plan, and the menu's FOR THE NERDS page shows it: stretches recorded, biggest drop, days seen of each type, usual need, weekday routine, reserve and AUTO's pick. Needs show `--` while learning. The planner is statistics, not a neural network, and the page says so.

The page opens on its FINDINGS tab: ROUTINE (AUTO's pick, learning progress, next heavy period, busiest days) and HABITS (typical use, change, weekly summary), worded by `FindingsPresentation.swift` from `Design/Phase2/copy.md`. A new learning milestone shows a banner on the main panel for 3 s; an error replaces it.

Its GRAPHS tab (`UsageCharts`) covers the last 28 days, finished stretches only: the biggest drop each day, the average of those by weekday, and how often the Mac is unplugged at each hour. A dashed line at 60% marks where a drop needs more than an 80% limit. Days not recorded leave a gap; recorded days without unplugged use show a stub. Pointing at a bar shows its value.

The approved look is `Design/Concepts/nerds-numbers.png` and `nerds-graphs.png`: VOLT in the lab above the tabs, with `Design/Phase2/screens/` for FINDINGS. This page is always cyan, to match the lab's lights.

### 5.4 Quit and uninstall

- **Quit keeps the limit on.** In AUTO, or during a top up, set the limit to 80 (AUTO) or the manual value first, so the Mac isn't left at 100% with nothing managing it.
- **`PixelCap --restore`** turns the limit off, restores Optimized Battery Charging and exits. `Scripts/uninstall.sh` stops the app, runs it, and lists what to drag to the Trash. It deletes nothing itself.
- Dragging the app to the Trash does not restore charging. The README must say so, and say to choose OFF first.

### 5.5 Storage

JSON in `~/Library/Application Support/PixelCap/`: `settings.json` and `history.json`, each with a `version` field, written atomically. Missing or corrupt files fall back to defaults. Reject manual limits outside 80/85/90/95/100.

### 5.6 Updates (`Updater.swift`)

- Checks GitHub's latest release at launch and then daily, or hourly after a failure. A newer version puts an **UPDATE** button in the header. Nothing installs until the owner clicks it.
- Each release carries `PixelCap-<version>.zip` and a `.sig`, an Ed25519 signature. The public key and feed address are in `Info.plist`.
- Downloads are limited to 1 MB for the release details, 4 KB for the signature and 50 MB for the archive, over `https` from `github.com`.
- Install only if the signature is valid and the app inside has our bundle ID, the promised version, a newer version than this one, and an intact code signature. Otherwise leave the app alone and show `COULDN'T UPDATE` with RETRY.
- Then swap the app in one step (`RENAME_SWAP`), so there's always a working copy, quit as in §5.4 (but keep a running top up), and reopen.
- The private key is in the owner's login Keychain as `PixelCap update key` and in the GitHub `release` environment secret `PIXELCAP_UPDATE_KEY` (usable only by `v*` tags, after the owner approves the run). Never in git. If it's lost, installed copies can't update themselves.

Rehearsed on this Mac 2026-12-13 from a local server: a copy in `/Applications` replaced itself without a macOS prompt and reopened in about a second. Repeated the same day from GitHub, updating to the published v0.5.0.

### 5.7 Reminders (`Reminder.swift`, `Notifier.swift`)

Off until the owner turns on REMINDERS in the menu, which is when macOS asks for permission. If it's refused, the panel shows `NOTIFICATIONS BLOCKED` with RETRY. Three notifications:

- **Plug in before 2PM:** on battery, the plan says a busy stretch is coming, and the charge is below that stretch's usual need plus 10 points (never asked for at 90% or above, or at the limit). Checked whenever the plan is refreshed. At most once in 12 hours, and not while the display is asleep. Never while learning or in OFF.
- **Time to charge:** on battery, the charge has dropped to 20%, when VOLT turns red. In every mode, once each time it runs down (the `batteryLow` event).
- **Topped up:** a top up reached 100%.

Probed 2026-12-13: an ad-hoc signed app can send notifications from `/Applications` but is refused in a temporary folder, and permission survives an update.

### 5.8 Events and findings (for the redesign)

`FRONTEND_CONTRACT.md` is the detail; these are the rules.

- **Events** (`VoltEvent.swift`): plugging in, unplugging, limit reached, low battery, top ups, learning milestones, a newly confirmed limit, and an update. Each real change gives one event. `AppModel` queues them until the panel takes them; moments expire after 10 seconds, news waits.
- **Reactions** (`UI/VoltReaction.swift`, `ReactionQueue.swift`, from `Design/Phase3/design-spec.md`): VOLT reacts for under a second to seven of the events. One per opening, then one per new event; the most important wins. Milestone banners are never dropped for a reaction. None with Reduce Motion or Low Power Mode.
- `settings.json` remembers the milestones celebrated and the last version run, so neither repeats. Both are optional fields.
- **Findings** (`UsageFindings.swift`) and **learning progress** (`LearningProgress.swift`) are computed with the plan, from the same history. Without enough of it they are nil. No confidence scores.
- **Time of day** (`TimeOfDay`): morning 07:00, afternoon 12:00, evening 17:00, night 21:00.
- No new repeating timers or network requests.

---

## 6. Battery data (read-only)

| Field | Source |
|---|---|
| Charge, AC, charging | `IOPSCopyPowerSourcesInfo`, updated by power-source notifications |
| Cycles | `AppleSmartBattery` → `CycleCount` |
| Health % | `system_profiler SPPowerDataType -json`, Maximum Capacity; at launch and daily |
| Temp °C | SMC `TB0T`, one decimal. PixelCap never writes to the SMC |

A missing value shows `--`, never a guess.

**State label** (pure function, first match wins):
1. `ON BATTERY`: not on AC
2. `FULL`: charge ≥ 100
3. `CHARGING`: charging
4. `HOLDING`: a limit is active and charge ≥ limit − 1
5. `PLUGGED IN`: anything else

---

## 7. UI: VOLT on the rooftop

The approved look is `Design/Phase4/comparison.png`, from `Design/Concepts/day-night.png`; `Design/Concepts/IMPLEMENTATION.md` is the brief. A 16-bit arcade HUD: navy `#121833`, hard pixels, one glow colour at a time. Colours live in `Theme.swift`.

### 7.1 Panel (320 × 516 pt, always the same size)

A status item opens a borderless window. `MenuBarExtra` isn't used because its window has rounded corners.

**Motion** follows `Design/Phase1/motion-spec.md`; its numbers are in `UI/Motion.swift` and tested against `motion-values.json`. Everything takes under 350 ms, continues from what's on screen when interrupted, is instant with Reduce Motion, and stops when done. Animate shapes, not a `Canvas`: animating one made macOS set aside 50 to 90 MB for a moment. Measured 2026-12-14, after also removing the Canvas from `PixelArt`: no CPU use at rest, and a steady 32 MB, 33 at most while things move (it peaked at 94 before). With the moving scene (v0.11.0, measured 2026-12-14 in a release build): 1.6% of one core while the clouds move, under 0.01% closed or still, and memory flat at about 28 MB through 100 openings and three cloud loops.

It opens out of the menu bar icon and closes back into it with a genie effect (`Genie.swift`, 260 ms open and 200 ms closed, reversible midway, skipped with Reduce Motion). macOS has no public API for the Dock's version, so ours bends a picture of the panel. That picture has an empty meter, which fills once the panel lands. Clicking the icon again, clicking elsewhere or pressing Escape closes it. The system owns the icon, so global click monitors see clicks on it and must ignore them.

Top to bottom:

1. **Header:** name, an UPDATE button when there is one (§5.6), and a menu holding Launch at login, Reminders (§5.7), For the Nerds (§5.3) and Quit.
2. **Scene:** the rooftop with VOLT. Problems appear as a red banner across its lower edge, with RETRY where that can help.
3. **Readout:** charge in large pixel digits, the status label, and the limit.
4. **Meter:** 20 segments filled to the exact charge, a white line at the limit, stripes beyond it.
5. **Note:** the planner's reason in AUTO, − and + in MANUAL.
6. **Stats:** health, cycles, temperature. Missing values show `--`.
7. **AUTO / MANUAL / OFF**, then **TOP UP TO 100%** (CANCEL TOP UP while running, disabled in OFF).

Every control is a real `Button` with an accessibility label and a target at least 28 pt high.

### 7.2 Scene (`PanelScene.swift`, tested)

- **Backdrop** (`Design/Phase4/design-spec.md`): morning, afternoon, evening or night, at the hours in §5.8. Updates at those times, on wake, when the panel opens, and when the clock or time zone changes. `SceneTime` says whether the hour was reached on time; only then, with the panel open, does the new scene fade in over 600 ms. After waking or a clock change it switches at once, as it does with Reduce Motion or Low Power Mode.
- **Moving scene** (`UI/SceneWind.swift`, `Design/Phase5/CLAUDE.md` §3): each backdrop is three layers, sky, clouds and city. While the panel is open, landed and really visible on the main page, one 8-tick-a-second clock drifts the clouds left (2 pt a tick, a 40 s loop) and flies VOLT's cape through 6 frames. The lab on For the Nerds moves the same way while that page shows: clouds, cape, bubbles and the wave on the screen. The clock stops while closed, during the genie and page slide, and when the window is hidden, the display sleeps or the screen locks; it continues from the same tick. Reduce Motion and Low Power Mode show tick 0, which is the Phase 4 scene. Only the moving views redraw on a tick.
- **VOLT and the glow colour**, first match wins:

| Pose | When | Glow |
|---|---|---|
| hot | battery ≥ 40 °C (our choice, not an Apple figure) | orange |
| charging | charging, below 100% | lime |
| low | on battery at ≤ 20% | red |
| holding | anything else | cyan |

The status label always gives the precise state.

### 7.3 Lettering and art

- Silkscreen (SIL OFL) at 12 and 16 pt, 14 for status. On the main panel, numbers with `%` and `°` use our own glyphs in `PixelText.swift`.
- `Resources/Art` holds the 61 shipped images: sky, clouds and city for each of the four times, six cape frames for each of the four poses, and the lab's 25 layers and frames. Originals, the flat scenes and mockups aren't shipped.
- Menu bar icon: an 18 × 18 pt template image of VOLT's battery with 0–4 bars. His visor gives way to a bolt when charging and a lock when holding. Tested against `Design/Icons/menu-grids.json`.
- App icon: VOLT's portrait, `Design/Icons/AppIcon.iconset`, packed by `Scripts/make-icons.sh`.

---

## 8. Repo

```
pixelcap/
├── CLAUDE.md  FRONTEND_CONTRACT.md  RELEASING.md  README.md  LICENSE (MIT)  Makefile  Package.swift
├── .claude/skills/              # Ponytail (MIT, unmodified), and how to use Graphify here
├── Design/                      # approved concepts and original artwork
├── Sources/
│   ├── PixelCapCore/            # LimitPlanner, UsageHistory, LimitPolicy (modes, top up),
│   │                            # Settings, BatteryInfo, StatusLabel, MenuBarIconModel, PanelScene, Update,
│   │                            # Reminder, VoltEvent, LearningProgress, UsageFindings
│   ├── PixelCapBridge/          # PowerUIClient.m, SMCRead.c, include/
│   └── PixelCap/                # PixelCapApp, AppModel, PowerUILimiter, BatteryReader,
│                                # Stores, Updater, Notifier, UI/
├── Resources/                   # Info.plist, Fonts/, Art/, OFL.txt
├── Tests/                       # PixelCapCoreTests, PixelCapAppTests (stores, restore, updater, AppModel, events, motion, scenes, wind, live read-only sensors, icon, screenshots)
├── Scripts/                     # make-app.sh, make-icons.sh, make-dmg.sh, make-update.sh, sign-update.swift, uninstall.sh
└── .github/workflows/           # ci.yml, release.yml
```

Bundle ID `com.pixelcap.app`. Minimum macOS 26.4, where the charge limit first shipped; only macOS 27.2 is tested. Ask before adding files not covered here.

---

## 9. Testing

### 9.1 Unit tests (aim for 100% line coverage of `PixelCapCore`; `make test` prints it)

| Area | Must cover |
|---|---|
| `LimitPlanner` | learning thresholds (9/10 weekdays, 3/4 weekend days); no unplugged use → 80; light, heavy and extreme days; rounding and clamping; the For the Nerds numbers; one outlier day doesn't force 100; weekly routines starting, stopping and happening only once; six- and twelve-week simulations; running late; random histories; evening before a busy morning; Friday, Saturday and Sunday evenings; daylight-saving change; reason text |
| `UsageHistory` | session start and end; gaps while not running; small rebounds; clock moving backwards; 8-week pruning; the graphs, with gaps, midnight and no history |
| `LimitPolicy` | each mode; top up start, finish, cancel and unplug; quit target in each mode; saving and restoring Optimized Charging |
| `Settings` | defaults; valid and invalid limits; corrupt and missing files; round trip |
| `BatteryInfo` | complete, missing and malformed input |
| `StatusLabel` | all five states and their boundaries |
| `PanelScene` | both sides of each time of day; on time, late, woken and clock-changed arrivals; time zones, clock changes, every pose |
| Wind (app tests) | values match `wind-values.json`; offsets and frames at the loop's edges; tick 0 matches Phase 4; cape frames change only inside the cape box; the clock stops for closing, the page slide, a hidden window, Reduce Motion and Low Power Mode, and resumes from its tick; reactions and fades while moving; genie pictures at the same tick |
| `VoltEvent` | once per real change; repeated readings; small charges while holding; low battery bouncing around 20%; order, replacement and expiry |
| `UsageFindings` | not enough history; ranking; medians around midnight; today left out; weeks, gaps and first weekday; heavy periods agree with the planner; clock changes |
| `LearningProgress` | matches the planner day by day; milestones |
| `Update` | version order; GitHub replies, good and bad; forged, damaged and missing signatures; wrong hosts; oversized downloads; a failed swap |
| `Reminder` | low battery, once per run-down, in every mode; busy, quiet and learning days; on power; OFF and manual limits; charge thresholds; once in 12 hours; real history |
| `MenuBarIconModel` | bars at 0, 1, 24, 25, 50, 99, 100; bolt and lock |

### 9.2 Manual checklist (walk the owner through it)
1. Below 80%, plugged in, MANUAL 80 → `CHARGING`.
2. It reaches 80% → charging stops, `HOLDING`, lock on the menu bar icon.
3. Set 90 → charging resumes.
4. Quit → the limit stays on.
5. OFF → charging resumes and Optimized Battery Charging is back as it was.
6. Top up → charges to 100, then the limit returns.
7. Overnight with the lid closed at 80% → still about 80%.
8. Reboot → PixelCap is back and the limit is on.
9. AUTO with no history → `LEARNING`, limit 80.
10. `uninstall.sh` → normal charging restored, and it lists what to trash.

macOS may occasionally charge to 100% to recalibrate, and may drain down to a newly lowered limit while plugged in. Neither counts as a failure.

---

## 10. CI and release

- **Repo:** GitHub repo `pixelcap`, public since 2026-12-13 so the app can fetch updates.
- **`ci.yml`** (push and PR, `macos-15` or newer): `make test`, `make build`. Never touches the runner's charge settings.
- **`release.yml`** (tag `v*`): build, ad-hoc sign, make the `.dmg` with `hdiutil`, zip and sign the update, attach them all to the GitHub Release. Runs in the `release` environment: the owner approves each run before it can read the `PIXELCAP_UPDATE_KEY` secret. Rulesets protect `main` and `v*` tags from deletion and force-pushes, and Actions must be pinned to a full SHA.
- **Release gate:** every feature release passes `RELEASING.md` first: Antigravity builds, tests and audits security; Claude verifies and writes the testing, security and product quality reports; the owner then says "release it".
- There is no paid Apple Developer account, so the app isn't notarized. The README explains approving it the first time in System Settings › Privacy & Security.

---

## 11. Milestones

**Status 2026-12-17:** the code for M1 to M6 is written, builds, and passes its unit tests. CI is green on GitHub. v0.12.0 is released: security fixes from two audits (v0.11.1 freed the panel's pictures while closed, v0.11.2 brought the new icon). Command Line Tools 27.3's SDK can't compile the SwiftUI code, so the `Makefile` uses the 26.5 SDK. Still open: the manual checklist (§9.2), and the v1.0.0 release.

**Redesign, agreed 2026-12-14:** (1) interface motion, released in v0.7.0, (2) findings and learning pages, released in v0.8.0, (3) VOLT's reactions, released in v0.9.0, (4) four times of day, released in v0.10.0 with new icons. ChatGPT designs, Antigravity builds `UI/` on its own branch, Claude does the backend, review, merging and releases. From 2026-12-14 Antigravity also runs the tests and the security audit, and Claude verifies them (`RELEASING.md`). Security fixes and the 20% alert were released in v0.10.1. (5) Moving clouds, VOLT's flying cape and a living lab, released in v0.11.0. The full plan, with the ChatGPT and Antigravity prompts, is `Design/Phase5/CLAUDE.md`. Each phase is tested as a whole before release. Approved designs: `Design/Phase1/motion-spec.md`, `Design/Phase2/design-spec.md` with `copy.md`, `Design/Phase3/design-spec.md` and `Design/Phase4/design-spec.md`. The repo is public, so designs, tests and screenshots must use made-up usage, never the owner's history.

| M | Deliverable | Done when |
|---|---|---|
| **M0** | Preflight and feasibility | **Done 2026-12-12** (§3) |
| **M1** | Package, skeleton app, Makefile, `ci.yml`, README stub, GitHub repo. Needs `brew install gh` and `gh auth login` | build and tests pass locally and in CI |
| **M2** | `PixelCapBridge`, `PowerUILimiter`, a temporary command-line switch | checklist 1–5 pass, with "quit" meaning the test process exits; §3 updated with the results |
| **M3** | All of `PixelCapCore` with tests | §9.1 covered, CI green |
| **M4** | Pixel UI, icons, live battery data, MANUAL, OFF and top up | matches §7; screenshots shown; checklist 1–6 pass in the app |
| **M5** | AUTO recording and planning, launch at login, `--restore`, uninstall, error states | checklist 7–10 pass |
| **M6** | DMG, release workflow, README, tag `v1.0.0` | the DMG install passes the whole checklist |

---

## 12. Out of scope for v1

Intel Macs; macOS before 26.4; limits below 80%; cutting adapter power or forced discharge; calendar or location signals; hand-made schedules; installing updates without asking; App Store; localization; other themes.

---

## 13. Known risks

| Risk | Response |
|---|---|
| A macOS update changes the private interface | signature checks, `UNSUPPORTED` state, no writes. Fallback: Apple's "Set Battery Charge Limit" Shortcuts action |
| AUTO guesses wrong on an unusual day | one-tap top up, MANUAL, and the reason is always visible |
| The app isn't running, so AUTO can't adjust | launch at login; quitting leaves a safe fixed limit |
| Gatekeeper blocks the app at first | documented approval step |

*Credits: `charlie0129/batt` (GPL-2.0) for documenting how macOS 27 handles charge limits; no code used. Font: Silkscreen by Jason Kottke (SIL OFL 1.1). Development only, not in the app: Ponytail by Dietrich Gebert (MIT), Graphify by Graphify Labs (Apache 2.0).*
