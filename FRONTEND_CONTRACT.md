# Frontend contract

What the backend offers the views. Types are in `Sources/PixelCapCore`; `AppModel` publishes them. `CLAUDE.md` remains the spec.

## Who edits what

| Area | Owner |
|---|---|
| `Sources/PixelCap/UI/`, `Resources/Art/`, UI tests | frontend |
| `Sources/PixelCapCore/`, `Sources/PixelCapBridge/`, every other file in `Sources/PixelCap/`, their tests | backend |
| `Design/` | designer |

Need something that isn't here? Ask for it; don't work around it in a view. Views never read the battery, the files in Application Support, or the network.

## Already in use

`PanelState` (built by `AppModel.panel`) and `PanelActions` are unchanged. `LivePanel` can read the properties below from `model` and pass them on.

## New on `AppModel`

All are `@Published private(set)` and on the main actor.

| Property | Type | Changes when |
|---|---|---|
| `events` | `EventQueue` | something happened; see below |
| `learning` | `LearningProgress` | the plan is refreshed* |
| `findings` | `UsageFindings` | the plan is refreshed* |
| `insight` | `Insight` | the plan is refreshed* |
| `sceneTime` | `SceneTime` | 07:00, 12:00, 17:00, 21:00, on wake, and when the clock or time zone changes |
| `lowPowerMode` | `Bool` | Low Power Mode is switched |

\* At launch, on wake, on plug or unplug, when a top up ends, when the clock or time zone changes, and hourly.

Don't add timers to keep any of these fresh.

## Events

```swift
func takeEvent() -> VoltEvent?   // AppModel
```

Returns the most important event not yet seen and removes it, or nil. Call it when the panel has finished opening and whenever `events` changes **while the panel is open**. Don't call it from a view's `body`, or while the panel is closed: what happens then waits its turn.

After playing a reaction, call it again. If one reaction is enough, leave the rest; short-lived ones expire by themselves.

| `VoltEvent` | Means | Waits for |
|---|---|---|
| `.batteryLow(percent)` | fell to 20% or less on battery | 12 hours, or until plugged in |
| `.updated(to: "0.7.0")` | first run of a newer version | until seen |
| `.learned(milestone)` | a `LearningMilestone`, once ever | until seen |
| `.topUpCompleted` | reached 100% | 12 hours |
| `.limitReached(limit)` | charged up to a limit below 100%, once per plug-in | 12 hours, or until unplugged |
| `.topUpStarted`, `.topUpCancelled` | cancelled covers the button, OFF and unplugging | 10 seconds |
| `.chargerConnected`, `.chargerDisconnected` | | 10 seconds |
| `.limitApplied(limit?)` | macOS confirmed a different limit; nil means OFF | 10 seconds |

Rows are in order of importance. Nothing is sent for the state found at launch, for repeated readings, or while quitting. The panel's `Pose` still shows the current state; events are only for the moment it changes.

"Until seen" covers this run only. If PixelCap quits before the panel is opened, unseen events are lost.

## Learning

`LearningProgress`

- `weekdays`, `weekendDays`: each has `recorded`, `needed` and `isReady`. `recorded` can pass `needed`, and can fall, because the planner looks back four weeks.
- `hasRoutine`: heavy use has repeated enough for AUTO to plan above 80% some time in the next week. False is normal for light use, so don't word it as a failure.
- `milestones`: those reached now. Use `.learned` for celebrations.

`LearningMilestone`: `weekdaysHalfway`, `weekdaysReady`, `weekendHalfway`, `weekendReady`, `routineFound`.

There is no confidence score. Don't show one.

## Findings

`UsageFindings` covers finished unplugged stretches; averages leave today out. **Nil or empty means not enough history yet: say so, never show 0 or a guess.**

| Property | Meaning |
|---|---|
| `busiest` | `[Weekday]`, busiest first. `weekday` is 1 for Sunday. `averageDrop` is the biggest stretch each day, averaged over four weeks. Each has at least two recorded days |
| `weekdays`, `weekendDays` | `DayType?`. `typicalUse` is the median battery used in a day. `unplugMinute` is the median time the day's main stretch began, in minutes after midnight; nil if unplugged on fewer than half the days |
| `heavyPeriods` | `[HeavyPeriod]`, soonest first, next seven days: `start`, `need`, `limit`. It's AUTO's own planner run ahead, and it is cautious on purpose: if a quarter of weekdays are heavy, every weekday is listed |
| `change` | `Change?`. Average daily use over the last three weeks (`now`) and the three before (`before`), with `trend`: `.more`, `.less`, or `.steady` for under 10 points. Needs 14 recorded days in each, so about five weeks |
| `weeks` | `[Week]`, newest first, up to five, the first still in progress: `start`, `daysRecorded`, `stretches`, `used`, `biggestDrop`, `unplugged` (seconds, including sleep) |

`typicalUse`, `change` and `used` add up stretches, so they are points of battery and can pass 100. Don't call them "% of your battery" without saying so.

**Today's recommendation** is `insight`, not `findings`: `plan.limit` and `plan.reason` (`.learning`, `.enough`, `.busy(fromHour:)`), with `usual`, `routine` and `LimitPlanner.reserve` behind it. Its window starts now, so it can differ slightly from `heavyPeriods`. If both are shown, `insight` is right.

## Time of day

`TimeOfDay`: `.morning` from 07:00, `.afternoon` from 12:00, `.evening` from 17:00, `.night` from 21:00, local time. `PanelState.sceneTime` carries it as `time`, with `fades`: true when the hour was just reached while the Mac was awake, false after waking, a clock or time zone change, or a late check. If `fades` turns false during a fade, finish at once. `fades` stays true afterwards, so only a change seen while the panel is open should animate.

## Motion

- Nothing animates or wakes the app while the panel is closed. Only the rooftop or the lab loops, and only while its page is visible.
- Respect Reduce Motion. When `lowPowerMode` is on, skip decoration such as VOLT's reactions and scenery; keep feedback for the owner's own clicks.
