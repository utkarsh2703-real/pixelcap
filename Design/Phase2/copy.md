# PixelCap · Phase 2 copy

Strings in backticks are screen text. Substitutions use the latest published snapshot. No guessed values, confidence score, or extra advice. Keep punctuation as shown. Use the same local calendar and time zone as the planner. All dates and weekday names are local.

## Navigation

| Visible copy | Source |
|---|---|
| `FOR THE NERDS` | Existing destination title. Back returns to main. |
| `FINDINGS` · `NUMBERS` · `GRAPHS` | Tab selection. Findings first. Other tab bodies unchanged. |
| `ROUTINE  1/2` · `HABITS  2/2` | Local Findings page selection, two spaces before the index. |

## Routine

| Text or template | Field and condition |
|---|---|
| `AUTO'S PICK TODAY` | Fixed recommendation heading in AUTO, MANUAL and OFF. |
| `{limit}%` | insight.plan.limit, custom pixel digits. Never substitute the active limit, battery level or forecast. |
| `STILL LEARNING` then `YOUR ROUTINE` | insight.plan.reason.learning. Two lines forming STILL LEARNING YOUR ROUTINE. |
| `IS ENOUGH TODAY` | insight.plan.reason.enough. The number is already visible. |
| `BUSY FROM {hour}` | insight.plan.reason.busy.fromHour. Hour only, e.g. 2PM. |
| `LEARNING PROGRESS` | learning. Fixed even when both rows are ready. |
| `WEEKDAYS` · `WEEKENDS` | learning.weekdays and learning.weekendDays respectively. |
| `{recorded}/{needed}` or `READY` | Show the ratio until isReady, then READY. An observed zero is meaningful. Read current state even after a past milestone. |
| `NEXT HEAVY PERIOD` | findings.heavyPeriods. Always use the first entry when present. |
| `{day} {hour}` · `NEEDS ABOUT {need}%` | First entry start and need. Use TODAY or TOMORROW for those local calendar dates, otherwise full weekday. Format start on the hour. Never substitute the suggested limit for need. |
| `80% COVERS YOU` | No heavy entries and both learning rows ready. |
| `LEARNING YOUR PATTERNS` | No heavy entries and either row still learning. |
| `BUSIEST DAYS` | First three available findings.busiest entries in backend order. Render weekday only. Ranking uses the mean largest stretch per recorded day. |
| `MOSTLY PLUGGED IN` | Empty busiest and both day types ready. |
| `NEED A FEW MORE DAYS` | Empty busiest and either day type still learning. |

Calendar weekday 1 through 7 maps to `SUNDAY`, `MONDAY`, `TUESDAY`, `WEDNESDAY`, `THURSDAY`, `FRIDAY`, `SATURDAY`. Use 12AM for midnight, 12PM for noon. No leading zero or space before AM/PM. The current recommendation and a future period can differ. Keep both in their own sections. Never infer a period from hasRoutine alone.

## Habits

| Text or template | Field and condition |
|---|---|
| `TYPICAL USE` | Four-week daily medians excluding today. |
| `WEEKDAYS` · `WEEKENDS` | findings.weekdays and findings.weekendDays. Apply independently. |
| `UNPLUG` · `POINTS USED` | DayType.unplugMinute and DayType.typicalUse. The time is for the day's main stretch. |
| `STILL LEARNING` | DayType nil. Replace both cells. |
| `{h}:{mm}{AM/PM}` | Known unplugMinute. Always include two minute digits, e.g. 12:30PM. |
| `NO USUAL TIME` | DayType present, unplugMinute nil and typicalUse positive. Keep points visible. |
| `{points}` | Positive typicalUse. No % sign or 100 cap. |
| `MOSTLY PLUGGED IN` | Known typicalUse of zero. Replace both cells if time absent. Preserve a known time as specified in the layout. |
| `AVERAGE A DAY` | findings.change. Daily arithmetic averages. Overflow-only heading `AVERAGE A DAY (POINTS)` if the suffix cannot fit. |
| `PREVIOUS 3 WEEKS VS LAST 3` | Earlier and recent 21-day windows, excluding today. |
| `BEFORE` · `NOW` · `TREND` | change.before, change.now and change.trend. |
| `{n} POINTS` · `1 POINT` | Average daily points, including real zero. When the unit is in the heading use the number alone. |
| `MORE` · `LESS` · `STEADY` | Map supplied trend directly. A difference below 10 points is steady. |
| `NEED ABOUT 5 WEEKS OF DATA` | change nil. Replace both header row and values. Each period needs 14 recorded days. |
| `WEEKLY SUMMARY` | findings.weeks, finished stretches only. |
| `THIS WEEK` then `SO FAR` · `LAST WEEK` | Two-line current heading. Match Week.start to the current local calendar week start and separately to that start minus one calendar week. Never use array position or elapsed seconds. |
| `POINTS USED` · `STRETCHES` | Week.used and Week.stretches, decimal integers with no percent sign. |
| `UNPLUGGED` | Week.unplugged seconds including sleep. Round total minutes to nearest integer, halves up, then split into hours and minutes. Use `{h}H {mm}M`, including hours over 24. Real zero may display `0`. |
| `--` | Missing matched week. Use in each missing cell, including both columns if neither exists. Never replace a real zero with dashes. |
| `1 POINT = 1% OF A FULL CHARGE.` | Fixed footnote once, below weekly values. |

## Main-panel event copy

Only the dispatched learned event supplies banner text. The underlying panel keeps its existing labels.

| LearningMilestone | Banner |
|---|---|
| weekdaysHalfway | `WEEKDAYS HALFWAY` |
| weekdaysReady | `WEEKDAYS LEARNED` |
| weekendHalfway | `WEEKENDS HALFWAY` |
| weekendReady | `WEEKENDS LEARNED` |
| routineFound | `ROUTINE FOUND` |
