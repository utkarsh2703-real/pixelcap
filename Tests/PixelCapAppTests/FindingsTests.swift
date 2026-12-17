import AppKit
@testable import PixelCapCore
import SwiftUI
import Testing
@testable import PixelCap

@Suite struct FindingsTests {
    private static var resources: URL {
        URL(filePath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Resources")
    }

    private func makeCalendar(timeZone id: String = "UTC", firstWeekday: Int = 1) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: id)!
        calendar.firstWeekday = firstWeekday
        return calendar
    }

    private func makeInsight(limit: Int = 80, reason: Plan.Reason = .enough, weekdays: Int = 10, weekends: Int = 4) -> Insight {
        var insight = LimitPlanner.explain(history: UsageHistory(), now: .now, calendar: .current)
        insight.plan = Plan(limit: limit, reason: reason)
        insight.weekdays = weekdays
        insight.weekendDays = weekends
        return insight
    }

    private func makeFindings(
        busiest: [UsageFindings.Weekday] = [],
        weekdays: UsageFindings.DayType? = nil,
        weekendDays: UsageFindings.DayType? = nil,
        heavyPeriods: [HeavyPeriod] = [],
        change: UsageFindings.Change? = nil,
        weeks: [UsageFindings.Week] = []
    ) -> UsageFindings {
        var f = UsageFindings(history: UsageHistory(), now: .now, calendar: .current)
        f.busiest = busiest
        f.weekdays = weekdays
        f.weekendDays = weekendDays
        f.heavyPeriods = heavyPeriods
        f.change = change
        f.weeks = weeks
        return f
    }

    // MARK: - Routine copy branches

    @Test func routineAutoPickAndReasonBranches() {
        let cal = makeCalendar()
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 10))!
        let empty = makeFindings()

        let learningInsight = makeInsight(limit: 80, reason: .learning(recorded: 3, needed: 10), weekdays: 3, weekends: 1)
        let rLearning = FindingsCopy.routine(insight: learningInsight, findings: empty, learning: LearningProgress(learningInsight, heavyPeriods: []), now: now, calendar: cal)
        #expect(rLearning.limitText == "80%")
        #expect(rLearning.reason == .learning("STILL LEARNING", "YOUR ROUTINE"))

        let enoughInsight = makeInsight(limit: 80, reason: .enough, weekdays: 10, weekends: 4)
        let rEnough = FindingsCopy.routine(insight: enoughInsight, findings: empty, learning: LearningProgress(enoughInsight, heavyPeriods: []), now: now, calendar: cal)
        #expect(rEnough.limitText == "80%")
        #expect(rEnough.reason == .single("IS ENOUGH TODAY"))

        for (hour, expected) in [(0, "BUSY FROM 12AM"), (1, "BUSY FROM 1AM"), (11, "BUSY FROM 11AM"), (12, "BUSY FROM 12PM"), (14, "BUSY FROM 2PM"), (23, "BUSY FROM 11PM")] {
            let busyInsight = makeInsight(limit: 95, reason: .busy(fromHour: hour), weekdays: 10, weekends: 4)
            let rBusy = FindingsCopy.routine(insight: busyInsight, findings: empty, learning: LearningProgress(busyInsight, heavyPeriods: []), now: now, calendar: cal)
            #expect(rBusy.limitText == "95%")
            #expect(rBusy.reason == .single(expected))
        }
    }

    @Test func routineProgressClampingAndReadyLabels() {
        let cal = makeCalendar()
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 10))!
        let empty = makeFindings()

        let zero = makeInsight(weekdays: 0, weekends: 0)
        let rZero = FindingsCopy.routine(insight: zero, findings: empty, learning: LearningProgress(zero, heavyPeriods: []), now: now, calendar: cal)
        #expect(rZero.weekdays == .init(title: "WEEKDAYS", earned: 0, needed: 10, isReady: false, label: "0/10"))
        #expect(rZero.weekends == .init(title: "WEEKENDS", earned: 0, needed: 4, isReady: false, label: "0/4"))

        // Recorded exceeding needed still clamps earned blocks to needed and shows READY.
        let over = makeInsight(weekdays: 18, weekends: 7)
        let rOver = FindingsCopy.routine(insight: over, findings: empty, learning: LearningProgress(over, heavyPeriods: []), now: now, calendar: cal)
        #expect(rOver.weekdays == .init(title: "WEEKDAYS", earned: 10, needed: 10, isReady: true, label: "READY"))
        #expect(rOver.weekends == .init(title: "WEEKENDS", earned: 4, needed: 4, isReady: true, label: "READY"))
    }

    @Test func routineNextHeavyPeriodTodayTomorrowWeekdaysAndLearningRules() {
        let cal = makeCalendar()
        // Wednesday 2026-12-16 10:00 UTC
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 10))!
        let todayMidnight = cal.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 0))!
        let tomorrowNoon = cal.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: 12))!
        let friday2pm = cal.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 14))!

        // A first heavy period is ALWAYS shown, even when one day type is still learning!
        let partialInsight = makeInsight(limit: 80, reason: .learning(recorded: 6, needed: 10), weekdays: 6, weekends: 4)
        let fToday = makeFindings(heavyPeriods: [
            HeavyPeriod(start: todayMidnight, need: 68, limit: 90),
            HeavyPeriod(start: tomorrowNoon, need: 80, limit: 100),
        ])
        let rToday = FindingsCopy.routine(insight: partialInsight, findings: fToday, learning: LearningProgress(partialInsight, heavyPeriods: fToday.heavyPeriods), now: now, calendar: cal)
        // Uses need (68%), never limit (90%), and 12AM for hour 0.
        #expect(rToday.nextHeavy == .period(when: "TODAY 12AM", need: "NEEDS ABOUT 68%"))

        let readyInsight = makeInsight(weekdays: 10, weekends: 4)
        let fTomorrow = makeFindings(heavyPeriods: [HeavyPeriod(start: tomorrowNoon, need: 75, limit: 95)])
        let rTomorrow = FindingsCopy.routine(insight: readyInsight, findings: fTomorrow, learning: LearningProgress(readyInsight, heavyPeriods: fTomorrow.heavyPeriods), now: now, calendar: cal)
        #expect(rTomorrow.nextHeavy == .period(when: "TOMORROW 12PM", need: "NEEDS ABOUT 75%"))

        let fFriday = makeFindings(heavyPeriods: [HeavyPeriod(start: friday2pm, need: 100, limit: 100)])
        let rFriday = FindingsCopy.routine(insight: readyInsight, findings: fFriday, learning: LearningProgress(readyInsight, heavyPeriods: fFriday.heavyPeriods), now: now, calendar: cal)
        #expect(rFriday.nextHeavy == .period(when: "FRIDAY 2PM", need: "NEEDS ABOUT 100%"))

        // 80% COVERS YOU requires no heavy periods AND both day types ready.
        let empty = makeFindings()
        let rCovered = FindingsCopy.routine(insight: readyInsight, findings: empty, learning: LearningProgress(readyInsight, heavyPeriods: []), now: now, calendar: cal)
        #expect(rCovered.nextHeavy == .covered)

        let onlyWeekdays = makeInsight(weekdays: 10, weekends: 3)
        let rOnlyWeekdays = FindingsCopy.routine(insight: onlyWeekdays, findings: empty, learning: LearningProgress(onlyWeekdays, heavyPeriods: []), now: now, calendar: cal)
        #expect(rOnlyWeekdays.nextHeavy == .learning)

        let onlyWeekends = makeInsight(weekdays: 9, weekends: 4)
        let rOnlyWeekends = FindingsCopy.routine(insight: onlyWeekends, findings: empty, learning: LearningProgress(onlyWeekends, heavyPeriods: []), now: now, calendar: cal)
        #expect(rOnlyWeekends.nextHeavy == .learning)

        // Never infer a heavy period from hasRoutine alone.
        var fakeLearning = LearningProgress(readyInsight, heavyPeriods: [])
        fakeLearning.hasRoutine = true
        let rFake = FindingsCopy.routine(insight: readyInsight, findings: empty, learning: fakeLearning, now: now, calendar: cal)
        #expect(rFake.nextHeavy == .covered)
    }

    @Test func routineTodayAndTomorrowAcrossDSTChanges() {
        let nyCal = makeCalendar(timeZone: "America/New_York", firstWeekday: 1)
        // Spring forward: 2026-03-08 has 23 hours; 2026-03-07 23:00 -> next day 01:00 is only 2 hours later, still TOMORROW.
        let springEve = nyCal.date(from: DateComponents(year: 2026, month: 3, day: 7, hour: 23))!
        let springDay = nyCal.date(from: DateComponents(year: 2026, month: 3, day: 8, hour: 14))!
        #expect(FindingsCopy.relativeDayName(for: springDay, now: springEve, calendar: nyCal) == "TOMORROW")
        // Fall back: 2026-11-01 has 25 hours; 2026-11-01 00:30 and 23:30 are 24 hours apart yet STILL TODAY.
        let fallStart = nyCal.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 0, minute: 30))!
        let fallEnd = nyCal.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 23, minute: 30))!
        let fallNext = nyCal.date(from: DateComponents(year: 2026, month: 11, day: 2, hour: 9))!
        #expect(FindingsCopy.relativeDayName(for: fallEnd, now: fallStart, calendar: nyCal) == "TODAY")
        #expect(FindingsCopy.relativeDayName(for: fallNext, now: fallStart, calendar: nyCal) == "TOMORROW")
    }

    @Test func routineBusiestDaysBranches() {
        let cal = makeCalendar()
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 10))!
        let readyInsight = makeInsight(weekdays: 10, weekends: 4)
        let learningInsight = makeInsight(weekdays: 6, weekends: 4)

        // Up to 3 in backend order.
        let fFour = makeFindings(busiest: [
            .init(weekday: 4, averageDrop: 75),
            .init(weekday: 5, averageDrop: 62),
            .init(weekday: 7, averageDrop: 55),
            .init(weekday: 1, averageDrop: 40),
        ])
        let rFour = FindingsCopy.routine(insight: readyInsight, findings: fFour, learning: LearningProgress(readyInsight, heavyPeriods: []), now: now, calendar: cal)
        #expect(rFour.busiest == .days(["WEDNESDAY", "THURSDAY", "SATURDAY"]))

        // Empty + both ready -> MOSTLY PLUGGED IN.
        let rPlugged = FindingsCopy.routine(insight: readyInsight, findings: makeFindings(), learning: LearningProgress(readyInsight, heavyPeriods: []), now: now, calendar: cal)
        #expect(rPlugged.busiest == .mostlyPluggedIn)

        // Empty + still learning -> NEED A FEW MORE DAYS.
        let rNeedMore = FindingsCopy.routine(insight: learningInsight, findings: makeFindings(), learning: LearningProgress(learningInsight, heavyPeriods: []), now: now, calendar: cal)
        #expect(rNeedMore.busiest == .needMoreDays)
    }

    // MARK: - Habits copy branches

    @Test func habitsTypicalUseAndUnplugMinutesFormatting() {
        #expect(FindingsCopy.unplugTimeText(0) == "12:00AM")
        #expect(FindingsCopy.unplugTimeText(5) == "12:05AM")
        #expect(FindingsCopy.unplugTimeText(555) == "9:15AM")
        #expect(FindingsCopy.unplugTimeText(630) == "10:30AM")
        #expect(FindingsCopy.unplugTimeText(720) == "12:00PM")
        #expect(FindingsCopy.unplugTimeText(750) == "12:30PM")
        #expect(FindingsCopy.unplugTimeText(1439) == "11:59PM")

        #expect(FindingsCopy.typicalRow(nil) == .stillLearning)
        #expect(FindingsCopy.typicalRow(.init(typicalUse: 0, unplugMinute: nil)) == .mostlyPluggedIn)
        #expect(FindingsCopy.typicalRow(.init(typicalUse: 0, unplugMinute: 570)) == .timeAndMostlyPluggedIn(time: "9:30AM"))
        #expect(FindingsCopy.typicalRow(.init(typicalUse: 48, unplugMinute: nil)) == .values(unplug: "NO USUAL TIME", unplugMuted: true, points: "48"))
        #expect(FindingsCopy.typicalRow(.init(typicalUse: 125, unplugMinute: 750)) == .values(unplug: "12:30PM", unplugMuted: false, points: "125"))
    }

    @Test func habitsAverageDayPointsPluralOverflowAndTrends() {
        #expect(FindingsCopy.averageDay(nil) == .init(heading: "AVERAGE A DAY", values: nil))

        let singular = FindingsCopy.averageDay(.init(before: 0, now: 1), measure: { _ in 60 })
        #expect(singular.heading == "AVERAGE A DAY")
        #expect(singular.values == .init(before: "0 POINTS", now: "1 POINT", trend: "STEADY"))

        let threeDigit = FindingsCopy.averageDay(.init(before: 105, now: 215), measure: { _ in 82.5 })
        #expect(threeDigit.heading == "AVERAGE A DAY")
        #expect(threeDigit.values == .init(before: "105 POINTS", now: "215 POINTS", trend: "MORE"))

        let less = FindingsCopy.averageDay(.init(before: 90, now: 40), measure: { _ in 75 })
        #expect(less.values?.trend == "LESS")

        // When either number + suffix exceeds 92 pt, move unit to heading and never abbreviate value.
        let overflow = FindingsCopy.averageDay(.init(before: 1234, now: 1500), measure: { $0.count > 10 ? 95 : 80 })
        #expect(overflow.heading == "AVERAGE A DAY (POINTS)")
        #expect(overflow.values == .init(before: "1234", now: "1500", trend: "MORE"))
    }

    @Test func habitsWeeklySummaryMissingGapsMondayFirstAndDSTWeeks() {
        // Duration rounding: halves up, real zero displays "0", hours over 24 supported.
        #expect(FindingsCopy.unpluggedDurationText(0) == "0")
        #expect(FindingsCopy.unpluggedDurationText(29) == "0")
        #expect(FindingsCopy.unpluggedDurationText(30) == "0H 01M")
        #expect(FindingsCopy.unpluggedDurationText(89) == "0H 01M")
        #expect(FindingsCopy.unpluggedDurationText(90) == "0H 02M")
        #expect(FindingsCopy.unpluggedDurationText(3600) == "1H 00M")
        #expect(FindingsCopy.unpluggedDurationText((15 * 60 + 4) * 60) == "15H 04M")
        #expect(FindingsCopy.unpluggedDurationText((24 * 60 + 30) * 60) == "24H 30M")
        #expect(FindingsCopy.unpluggedDurationText((168 * 60 + 59) * 60) == "168H 59M")
        // Non-finite, negative, or overflow-inducing durations return "0" safely.
        #expect(FindingsCopy.unpluggedDurationText(-1) == "0")
        #expect(FindingsCopy.unpluggedDurationText(-3600) == "0")
        #expect(FindingsCopy.unpluggedDurationText(.nan) == "0")
        #expect(FindingsCopy.unpluggedDurationText(.infinity) == "0")
        #expect(FindingsCopy.unpluggedDurationText(-.infinity) == "0")
        #expect(FindingsCopy.unpluggedDurationText(.greatestFiniteMagnitude) == "0")

        // Gaps: weeks array only contains a week from 2 weeks ago -> both columns must be missing (--).
        let sunCal = makeCalendar(firstWeekday: 1)
        let now = sunCal.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 12))!
        let twoWeeksAgoStart = sunCal.dateInterval(of: .weekOfYear, for: sunCal.date(byAdding: .weekOfYear, value: -2, to: now)!)!.start
        let gapFindings = makeFindings(weeks: [
            .init(start: twoWeeksAgoStart, daysRecorded: 5, stretches: 4, used: 120, biggestDrop: 40, unplugged: 7200)
        ])
        let gapHabits = FindingsCopy.habits(findings: gapFindings, now: now, calendar: sunCal)
        #expect(gapHabits.thisWeek == .missing)
        #expect(gapHabits.lastWeek == .missing)

        // Real zero week shows "0", never "--".
        let thisStart = sunCal.dateInterval(of: .weekOfYear, for: now)!.start
        let zeroFindings = makeFindings(weeks: [
            .init(start: thisStart, daysRecorded: 2, stretches: 0, used: 0, biggestDrop: 0, unplugged: 0)
        ])
        let zeroHabits = FindingsCopy.habits(findings: zeroFindings, now: now, calendar: sunCal)
        #expect(zeroHabits.thisWeek == .init(isMissing: false, pointsUsed: "0", stretches: "0", unplugged: "0"))
        #expect(zeroHabits.lastWeek == .missing)

        // Monday-first calendar: Sunday 2026-12-20 belongs to the week starting Monday 2026-12-14.
        let monCal = makeCalendar(firstWeekday: 2)
        let sunday = monCal.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 18))!
        let monThisStart = monCal.dateInterval(of: .weekOfYear, for: sunday)!.start
        let monLastStart = monCal.dateInterval(of: .weekOfYear, for: monCal.date(byAdding: .weekOfYear, value: -1, to: sunday)!)!.start
        #expect(monCal.component(.weekday, from: monThisStart) == 2)
        #expect(monCal.component(.weekday, from: monLastStart) == 2)
        let monFindings = makeFindings(weeks: [
            .init(start: monLastStart, daysRecorded: 7, stretches: 5, used: 111, biggestDrop: 30, unplugged: 3600)
        ])
        let monHabits = FindingsCopy.habits(findings: monFindings, now: sunday, calendar: monCal)
        #expect(monHabits.thisWeek == .missing)
        #expect(monHabits.lastWeek == .init(isMissing: false, pointsUsed: "111", stretches: "5", unplugged: "1H 00M"))

        // Daylight-saving weeks (America/New_York spring forward 2026-03-08 & fall back 2026-11-01).
        let nyCal = makeCalendar(timeZone: "America/New_York", firstWeekday: 1)
        for dstNow in [
            nyCal.date(from: DateComponents(year: 2026, month: 3, day: 10, hour: 12))!,
            nyCal.date(from: DateComponents(year: 2026, month: 11, day: 3, hour: 12))!,
        ] {
            // Build real UsageHistory sessions across this week and last week so UsageFindings generates Week.start.
            var days: [String] = []
            var sessions: [UnpluggedSession] = []
            for ago in [1, 8] {
                let d = nyCal.date(byAdding: .day, value: -ago, to: dstNow)!
                let comps = nyCal.dateComponents([.year, .month, .day], from: d)
                days.append(String(format: "%04d-%02d-%02d", comps.year!, comps.month!, comps.day!))
                let s = nyCal.date(bySettingHour: 10, minute: 0, second: 0, of: d)!
                sessions.append(UnpluggedSession(start: s, end: s.addingTimeInterval(3600), startPercent: 100, endPercent: 75))
            }
            let findings = UsageFindings(history: UsageHistory(sessions: sessions, days: days), now: dstNow, calendar: nyCal)
            let habits = FindingsCopy.habits(findings: findings, now: dstNow, calendar: nyCal)
            #expect(!habits.thisWeek.isMissing && habits.thisWeek.pointsUsed == "25")
            #expect(!habits.lastWeek.isMissing && habits.lastWeek.pointsUsed == "25")
        }
    }

    @Test func milestoneBannerCopyCoversAllMilestones() {
        #expect(FindingsCopy.milestoneText(.weekdaysHalfway) == "WEEKDAYS HALFWAY")
        #expect(FindingsCopy.milestoneText(.weekdaysReady) == "WEEKDAYS LEARNED")
        #expect(FindingsCopy.milestoneText(.weekendHalfway) == "WEEKENDS HALFWAY")
        #expect(FindingsCopy.milestoneText(.weekendReady) == "WEEKENDS LEARNED")
        #expect(FindingsCopy.milestoneText(.routineFound) == "ROUTINE FOUND")
    }

    @Test func longestStringsFitTheirBoxesWithRealSilkscreenFont() throws {
        for name in ["Silkscreen-Regular", "Silkscreen-Bold"] {
            CTFontManagerRegisterFontsForURL(Self.resources.appending(path: "Fonts/\(name).ttf") as CFURL, .process, nil)
        }
        // Verify Silkscreen actually loaded.
        let loadedRegular = NSFont(name: "Silkscreen-Regular", size: 12) != nil
        let loadedBold = NSFont(name: "Silkscreen-Bold", size: 12) != nil
        #expect(loadedRegular && loadedBold)

        let checks: [(text: String, bold: Bool, maxWidth: CGFloat)] = [
            ("FINDINGS", true, 94.5),
            ("NUMBERS", true, 95),
            ("GRAPHS", true, 94.5),
            ("AUTO'S PICK TODAY", true, 275),
            ("LEARNING PROGRESS", true, 275),
            ("NEXT HEAVY PERIOD", true, 275),
            ("BUSIEST DAYS", true, 275),
            ("STILL LEARNING", false, 200),
            ("YOUR ROUTINE", false, 200),
            ("IS ENOUGH TODAY", false, 200),
            ("BUSY FROM 12PM", false, 200),
            ("WEDNESDAY", false, 92),
            ("WEDNESDAY 12PM", false, 137),
            ("NEEDS ABOUT 100%", false, 143),
            ("LEARNING YOUR PATTERNS", false, 284),
            ("80% COVERS YOU", false, 284),
            ("NEED A FEW MORE DAYS", false, 284),
            ("MOSTLY PLUGGED IN", false, 284),
            ("MOSTLY PLUGGED IN", false, 203),
            ("MOSTLY PLUGGED IN", false, 141),
            ("12:30PM", false, 59),
            ("12:30PM", false, 110),
            ("NO USUAL TIME", false, 110),
            ("AVERAGE A DAY (POINTS)", true, 275),
            ("PREVIOUS 3 WEEKS VS LAST 3", false, 284),
            ("NEED ABOUT 5 WEEKS OF DATA", false, 284),
            ("999 POINTS", false, 92),
            ("168H 59M", false, 89),
            ("1 POINT = 1% OF A FULL CHARGE.", false, 284),
            ("ROUTINE  1/2", false, 220),
            ("HABITS  2/2", false, 220),
            ("WEEKDAYS HALFWAY", true, 192),
            ("WEEKDAYS LEARNED", true, 192),
            ("WEEKENDS HALFWAY", true, 192),
            ("WEEKENDS LEARNED", true, 192),
            ("ROUTINE FOUND", true, 192),
        ]

        for item in checks {
            let width = FindingsCopy.measureWidth(item.text, size: 12, bold: item.bold)
            #expect(width <= item.maxWidth, "\(item.text) measured \(width) > \(item.maxWidth)")
        }

        // Verify large values that exceed 92 pt activate the real-font overflow fallback automatically.
        let fiveDigit = FindingsCopy.averageDay(.init(before: 10000, now: 12000))
        #expect(fiveDigit.heading == "AVERAGE A DAY (POINTS)")
        #expect(fiveDigit.values?.before == "10000" && fiveDigit.values?.now == "12000")
    }
}

// MARK: - Live-window Phase 2 UI tests (serialized in AppTests)

extension AppTests {
    private static var phase2DisplayAwake: Bool { !NSScreen.screens.isEmpty && Notifier.ownerCanSee }

    @MainActor
    private func waitUntil(timeoutMs: Int = 2500, _ condition: @escaping () -> Bool) async -> Bool {
        let steps = max(1, timeoutMs / 15)
        for _ in 0..<steps {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(15))
        }
        return condition()
    }

    @MainActor
    private func sendClick(to panel: PanelWindow, x: CGFloat, yFromTop: CGFloat, delayMs: Int = 30) async throws {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try #require(NSEvent.mouseEvent(
                with: type,
                location: NSPoint(x: x, y: 516 - yFromTop),
                modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: panel.windowNumber,
                context: nil,
                eventNumber: 0,
                clickCount: 1,
                pressure: 1
            ))
            panel.sendEvent(event)
            try await Task.sleep(for: .milliseconds(delayMs))
        }
    }

    private func samplePhase2State(
        problem: PanelState.Problem? = nil,
        lowPowerMode: Bool = false,
        weekdaysRecorded: Int = 6,
        weekendsRecorded: Int = 4
    ) -> PanelState {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        cal.firstWeekday = 1
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 10))!
        var insight = LimitPlanner.explain(history: UsageHistory(), now: now, calendar: cal)
        insight.plan = Plan(limit: 95, reason: .busy(fromHour: 14))
        insight.weekdays = weekdaysRecorded
        insight.weekendDays = weekendsRecorded
        insight.stretches = 24
        insight.biggestDrop = 75
        var findings = UsageFindings(history: UsageHistory(), now: now, calendar: cal)
        findings.heavyPeriods = [.init(start: cal.date(bySettingHour: 14, minute: 0, second: 0, of: now)!, need: 75, limit: 95)]
        findings.busiest = [.init(weekday: 4, averageDrop: 75), .init(weekday: 5, averageDrop: 60)]
        findings.weekdays = .init(typicalUse: 125, unplugMinute: 12 * 60 + 30)
        findings.weekendDays = .init(typicalUse: 42, unplugMinute: 9 * 60 + 30)
        findings.change = .init(before: 82, now: 105)
        let thisWeekStart = cal.dateInterval(of: .weekOfYear, for: now)!.start
        findings.weeks = [.init(start: thisWeekStart, daysRecorded: 3, stretches: 6, used: 180, biggestDrop: 75, unplugged: 18000)]
        let learning = LearningProgress(insight, heavyPeriods: findings.heavyPeriods)
        let charts = UsageCharts(history: UsageHistory(sessions: [
            UnpluggedSession(start: now.addingTimeInterval(-3600 * 24), end: now.addingTimeInterval(-3600 * 20), startPercent: 100, endPercent: 25)
        ], days: ["2026-12-15"]), now: now, calendar: cal)
        return PanelState(
            battery: BatteryInfo(percent: 80, onAC: true, isCharging: false),
            status: .holding,
            health: 89,
            cycles: 340,
            temperature: 31.5,
            mode: .auto,
            limit: 80,
            reason: "80% IS ENOUGH TODAY",
            toppingUp: false,
            launchAtLogin: true,
            problem: problem,
            sceneTime: SceneTime(.afternoon),
            insight: insight,
            charts: charts,
            findings: findings,
            learning: learning,
            lowPowerMode: lowPowerMode,
            findingsDate: now,
            findingsCalendar: cal
        )
    }

    private func countMatchingPixels(in image: CGImage, rect: CGRect, target: Motion.RGB, tolerance: Int = 20) -> Int {
        let width = image.width
        let height = image.height
        let scaleX = CGFloat(width) / 320
        let scaleY = CGFloat(height) / 516
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let ctx = CGContext(
            data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

        let x0 = max(0, Int(floor(rect.minX * scaleX)))
        let x1 = min(width, Int(ceil(rect.maxX * scaleX)))
        let y0 = max(0, Int(floor(rect.minY * scaleY)))
        let y1 = min(height, Int(ceil(rect.maxY * scaleY)))
        var count = 0
        for y in y0..<y1 {
            for x in x0..<x1 {
                let offset = (y * width + x) * 4
                let dr = abs(Int(pixels[offset]) - Int(target.r))
                let dg = abs(Int(pixels[offset + 1]) - Int(target.g))
                let db = abs(Int(pixels[offset + 2]) - Int(target.b))
                if dr <= tolerance && dg <= tolerance && db <= tolerance { count += 1 }
            }
        }
        return count
    }

    @Test(.enabled(if: phase2DisplayAwake)) @MainActor func findingsTabsJumpsReversalsArrowsAndReset() async throws {
        let state = samplePhase2State()
        let panel = PanelWindow(rootView: PanelView(state: state))
        let visible = NSRect(x: 0, y: 0, width: 1440, height: 900)
        let icon = NSRect(x: 600, y: 876, width: 20, height: 24)
        panel.show(below: icon, visible: visible, animated: false)
        defer { panel.hide(animated: false) }
        try await Task.sleep(for: .milliseconds(150))

        let cyan = Glow(.holding).mainRGB
        let findingsUnderline = CGRect(x: 24, y: 154, width: 80, height: 3)
        let numbersUnderline = CGRect(x: 120, y: 154, width: 80, height: 3)
        let graphsUnderline = CGRect(x: 215, y: 154, width: 80, height: 3)
        let prevArrowRect = CGRect(x: 28, y: 486, width: 14, height: 16)
        let nextArrowRect = CGRect(x: 278, y: 486, width: 14, height: 16)
        // Region where NUMBERS step "1" cyan badge lives (x 18..37, y 212..229).
        let numbersStep1Badge = CGRect(x: 18, y: 212, width: 19, height: 17)

        // Open menu -> For the Nerds: opens on FINDINGS / ROUTINE.
        try await sendClick(to: panel, x: 284, yFromTop: 22)
        try await sendClick(to: panel, x: 200, yFromTop: 132)
        let landedOnFindings = await waitUntil {
            guard let img = panel.picture() else { return false }
            return self.countMatchingPixels(in: img, rect: findingsUnderline, target: cyan) > 0
                && self.countMatchingPixels(in: img, rect: nextArrowRect, target: cyan) > 0
        }
        #expect(landedOnFindings)

        // On ROUTINE, Previous arrow is disabled (muted line colour, not cyan) and clicking it does nothing.
        let routineImg = try #require(panel.picture())
        #expect(countMatchingPixels(in: routineImg, rect: prevArrowRect, target: cyan) == 0)
        #expect(countMatchingPixels(in: routineImg, rect: nextArrowRect, target: cyan) > 0)
        try await sendClick(to: panel, x: 34, yFromTop: 494) // disabled Previous
        try await Task.sleep(for: .milliseconds(80))
        let stillRoutine = try #require(panel.picture())
        #expect(countMatchingPixels(in: stillRoutine, rect: prevArrowRect, target: cyan) == 0)

        // Click Next -> HABITS: Previous enabled (cyan), Next disabled (not cyan).
        try await sendClick(to: panel, x: 286, yFromTop: 494)
        let onHabits = await waitUntil {
            guard let img = panel.picture() else { return false }
            return self.countMatchingPixels(in: img, rect: prevArrowRect, target: cyan) > 0
                && self.countMatchingPixels(in: img, rect: nextArrowRect, target: cyan) == 0
        }
        #expect(onHabits)

        // Clicking disabled Next stays on HABITS.
        try await sendClick(to: panel, x: 286, yFromTop: 494)
        try await Task.sleep(for: .milliseconds(80))
        let stillHabits = try #require(panel.picture())
        #expect(countMatchingPixels(in: stillHabits, rect: nextArrowRect, target: cyan) == 0)

        // Direct jump FINDINGS -> GRAPHS never shows NUMBERS badge and lands on GRAPHS.
        try await sendClick(to: panel, x: 254, yFromTop: 141, delayMs: 15)
        let midJumpImg = try #require(panel.picture())
        #expect(countMatchingPixels(in: midJumpImg, rect: numbersStep1Badge, target: cyan) == 0)
        let landedOnGraphs = await waitUntil {
            guard let img = panel.picture() else { return false }
            return self.countMatchingPixels(in: img, rect: graphsUnderline, target: cyan) > 0
                && self.countMatchingPixels(in: img, rect: findingsUnderline, target: cyan) == 0
        }
        #expect(landedOnGraphs)

        // Jump GRAPHS -> NUMBERS -> rapid reversal back to FINDINGS preserves HABITS subpage!
        try await sendClick(to: panel, x: 160, yFromTop: 141, delayMs: 20)
        try await sendClick(to: panel, x: 65, yFromTop: 141, delayMs: 20)
        let returnedToFindings = await waitUntil {
            guard let img = panel.picture() else { return false }
            return self.countMatchingPixels(in: img, rect: findingsUnderline, target: cyan) > 0
                && self.countMatchingPixels(in: img, rect: numbersUnderline, target: cyan) == 0
                && self.countMatchingPixels(in: img, rect: prevArrowRect, target: cyan) > 0
        }
        #expect(returnedToFindings)

        // Rapid reversal on Findings arrows: Previous (HABITS -> ROUTINE) then mid-flight Next -> ends on HABITS.
        try await sendClick(to: panel, x: 34, yFromTop: 494, delayMs: 20)
        try await sendClick(to: panel, x: 286, yFromTop: 494, delayMs: 20)
        let reversedBackToHabits = await waitUntil {
            guard let img = panel.picture() else { return false }
            return self.countMatchingPixels(in: img, rect: prevArrowRect, target: cyan) > 0
                && self.countMatchingPixels(in: img, rect: nextArrowRect, target: cyan) == 0
        }
        #expect(reversedBackToHabits)

        // Navigate Back to Main, then re-enter For the Nerds -> resets to FINDINGS / ROUTINE!
        try await sendClick(to: panel, x: 20, yFromTop: 19)
        try await Task.sleep(for: .milliseconds(260))
        try await sendClick(to: panel, x: 284, yFromTop: 22)
        try await sendClick(to: panel, x: 200, yFromTop: 132)
        let resetToRoutineOnReenter = await waitUntil {
            guard let img = panel.picture() else { return false }
            return self.countMatchingPixels(in: img, rect: findingsUnderline, target: cyan) > 0
                && self.countMatchingPixels(in: img, rect: nextArrowRect, target: cyan) > 0
                && self.countMatchingPixels(in: img, rect: prevArrowRect, target: cyan) == 0
        }
        #expect(resetToRoutineOnReenter)

        // Closing the panel resets back to Main page.
        panel.hide(animated: false)
        panel.show(below: icon, visible: visible, animated: false)
        try await Task.sleep(for: .milliseconds(150))
        let backOnMain = try #require(panel.picture())
        // On Main, the 44pt header has PIXELCAP and no tab underline at y 154.
        #expect(countMatchingPixels(in: backOnMain, rect: findingsUnderline, target: cyan) == 0)
    }

    @Test(.enabled(if: phase2DisplayAwake)) @MainActor func progressFillPlaysOncePerOpeningAndSkipsMotionInLowPowerMode() async throws {
        let cyan = Glow(.holding).mainRGB
        // 6th weekday block sits at panel x = 111 + 5 * 11 = 166, y = 263, w = 9, h = 12.
        let sixthBlockRect = CGRect(x: 166, y: 263, width: 9, height: 12)
        let visible = NSRect(x: 0, y: 0, width: 1440, height: 900)
        let icon = NSRect(x: 600, y: 876, width: 20, height: 24)

        let panel = PanelWindow(rootView: PanelView(state: samplePhase2State(lowPowerMode: false, weekdaysRecorded: 6, weekendsRecorded: 4)))
        panel.show(below: icon, visible: visible, animated: false)
        defer { panel.hide(animated: false) }
        try await Task.sleep(for: .milliseconds(120))

        // First entry into For the Nerds -> progress fill settles with all 6 blocks lit.
        try await sendClick(to: panel, x: 284, yFromTop: 22)
        try await sendClick(to: panel, x: 200, yFromTop: 132)
        let settledFirst = await waitUntil {
            guard let img = panel.picture() else { return false }
            return self.countMatchingPixels(in: img, rect: sixthBlockRect, target: cyan) > 0
        }
        #expect(settledFirst)

        // Navigate Back, then re-enter For the Nerds during the same opening -> 6th block is lit without replaying from 0.
        try await sendClick(to: panel, x: 20, yFromTop: 19)
        try await Task.sleep(for: .milliseconds(260))
        try await sendClick(to: panel, x: 284, yFromTop: 22)
        try await sendClick(to: panel, x: 200, yFromTop: 132)
        let settledSecond = await waitUntil {
            guard let img = panel.picture() else { return false }
            return self.countMatchingPixels(in: img, rect: sixthBlockRect, target: cyan) > 0
        }
        #expect(settledSecond)

        // Low Power Mode resolves progress immediately on first entry.
        let lpPanel = PanelWindow(rootView: PanelView(state: samplePhase2State(lowPowerMode: true, weekdaysRecorded: 6, weekendsRecorded: 4)))
        lpPanel.show(below: icon, visible: visible, animated: false)
        defer { lpPanel.hide(animated: false) }
        try await Task.sleep(for: .milliseconds(120))
        try await sendClick(to: lpPanel, x: 284, yFromTop: 22)
        try await sendClick(to: lpPanel, x: 200, yFromTop: 132)
        let lpLit = await waitUntil {
            guard let img = lpPanel.picture() else { return false }
            return self.countMatchingPixels(in: img, rect: sixthBlockRect, target: cyan) > 0
        }
        #expect(lpLit)
    }

    @Test(.enabled(if: phase2DisplayAwake)) @MainActor func milestoneBannerWaitingQueueingErrorMenuNavigationCloseAndClickThrough() async throws {
        final class Harness: ObservableObject {
            @Published var state: PanelState
            @Published var events = EventQueue()
            var taken: [VoltEvent] = []
            var shownBanners: [LearningMilestone] = []
            var actionLog: [String] = []

            init(_ state: PanelState) { self.state = state }

            func enqueue(_ event: VoltEvent) {
                events.add(event, at: .now)
            }

            func take() -> VoltEvent? {
                guard let next = events.take(at: .now) else { return nil }
                taken.append(next)
                return next
            }
        }

        struct HarnessPanel: View {
            @ObservedObject var harness: Harness
            var holdMs: Int
            var body: some View {
                PanelView(
                    state: harness.state,
                    actions: PanelActions(select: { harness.actionLog.append($0.rawValue) }),
                    events: harness.events,
                    takeEvent: { harness.take() },
                    bannerHoldMs: holdMs,
                    onBannerStart: { harness.shownBanners.append($0) }
                )
            }
        }

        let cyan = Glow(.holding).mainRGB
        let red = Theme.redRGB
        let bannerTopBorder = CGRect(x: 4, y: 164, width: 312, height: 1)
        let bannerSlot = CGRect(x: 4, y: 166, width: 312, height: 28)
        let visible = try #require(NSScreen.screens.first).visibleFrame
        let icon = NSRect(x: visible.midX, y: visible.maxY, width: 22, height: 22)

        // 1. Events queued while closed are NEVER taken until open and landed; unrelated events are skipped;
        //    milestones play in order; clicks pass through without being blocked.
        let harness = Harness(samplePhase2State())
        harness.enqueue(.chargerConnected)
        harness.enqueue(.learned(.weekdaysHalfway))
        harness.enqueue(.learned(.weekdaysReady))
        let panel = PanelWindow(rootView: HarnessPanel(harness: harness, holdMs: 220))
        defer { panel.hide(animated: false) }

        try await Task.sleep(for: .milliseconds(80))
        #expect(harness.taken.isEmpty, "must never dequeue while panel is closed")

        // Open animated with Genie: opening picture has NO banner and still has not dequeued!
        panel.show(below: icon, visible: visible, animated: true)
        let openPic = try #require(panel.genie?.picture)
        #expect(countMatchingPixels(in: openPic, rect: bannerTopBorder, target: cyan) == 0)
        #expect(harness.taken.isEmpty, "must not dequeue before panel lands")

        // Once landed + 240 ms delay, opening batch drains to nil, displaying first milestone first.
        let firstShown = await waitUntil(timeoutMs: 3000) {
            guard harness.shownBanners == [.weekdaysHalfway], let img = panel.picture() else { return false }
            return self.countMatchingPixels(in: img, rect: bannerTopBorder, target: cyan) > 0
        }
        #expect(firstShown)
        // Phase 3 drains the batch synchronously; second milestone waits in the view's banner queue.
        #expect(harness.taken.contains(.learned(.weekdaysReady)))
        #expect(harness.shownBanners == [.weekdaysHalfway])

        // Clicking AUTO while banner is visible still works (banner never blocks clicks).
        try await sendClick(to: panel, x: 66, yFromTop: 409)
        #expect(harness.actionLog == ["auto"])

        // After first finishes, second milestone automatically displays in order.
        let secondShown = await waitUntil(timeoutMs: 3000) {
            harness.shownBanners == [.weekdaysHalfway, .weekdaysReady]
        }
        #expect(secondShown)
        // Wait for second banner to finish and disappear.
        let allCleared = await waitUntil(timeoutMs: 3000) {
            guard let img = panel.picture() else { return false }
            return self.countMatchingPixels(in: img, rect: bannerTopBorder, target: cyan) == 0
        }
        #expect(allCleared)

        // 2. Error waiting & immediate replacement without replay.
        harness.state.problem = .limitNotSet
        try await Task.sleep(for: .milliseconds(60))
        harness.enqueue(.learned(.weekendHalfway))
        try await Task.sleep(for: .milliseconds(100))
        #expect(!harness.taken.contains(.learned(.weekendHalfway)), "milestone must wait while error is visible")

        // Clear error -> waiting milestone appears!
        harness.state.problem = nil
        let afterErrorCleared = await waitUntil(timeoutMs: 2000) {
            guard harness.taken.contains(.learned(.weekendHalfway)), let img = panel.picture() else { return false }
            return self.countMatchingPixels(in: img, rect: bannerTopBorder, target: cyan) > 0
        }
        #expect(afterErrorCleared)

        // Error arrives while banner is visible -> replaces immediately with red error banner!
        harness.enqueue(.learned(.weekendReady))
        harness.state.problem = .storage
        let errorReplaced = await waitUntil(timeoutMs: 2000) {
            guard let img = panel.picture() else { return false }
            return self.countMatchingPixels(in: img, rect: bannerSlot, target: red) > 50
                && self.countMatchingPixels(in: img, rect: bannerTopBorder, target: cyan) == 0
        }
        #expect(errorReplaced)
        // Clearing error advances to the NEXT queued milestone (.weekendReady), never replaying the interrupted one.
        harness.state.problem = nil
        let nextAfterReplacement = await waitUntil(timeoutMs: 2000) {
            harness.shownBanners.contains(.weekendReady)
        }
        #expect(nextAfterReplacement)
        #expect(harness.shownBanners.filter { $0 == .weekendHalfway }.count == 1)

        // 3. Opening menu ends the visible banner immediately; milestones arriving while menu is open wait.
        try await sendClick(to: panel, x: 284, yFromTop: 22) // open menu
        let menuEndedBanner = await waitUntil(timeoutMs: 2000) {
            guard let img = panel.picture() else { return false }
            return self.countMatchingPixels(in: img, rect: bannerTopBorder, target: cyan) == 0
        }
        #expect(menuEndedBanner)
        harness.enqueue(.learned(.routineFound))
        try await Task.sleep(for: .milliseconds(80))
        #expect(!harness.taken.contains(.learned(.routineFound)))

        // Navigate to For the Nerds from menu -> milestone still waits while on Nerds!
        try await sendClick(to: panel, x: 200, yFromTop: 132)
        try await Task.sleep(for: .milliseconds(250))
        #expect(!harness.taken.contains(.learned(.routineFound)))

        // Return Back to Main -> pending milestone now plays!
        try await sendClick(to: panel, x: 20, yFromTop: 19)
        let playedOnReturn = await waitUntil(timeoutMs: 2500) {
            harness.shownBanners.contains(.routineFound)
        }
        #expect(playedOnReturn)

        // 4. Closing the panel ends a visible banner immediately; Low Power Mode shows stationary banner.
        harness.state.lowPowerMode = true
        harness.enqueue(.learned(.weekdaysReady))
        let lpShown = await waitUntil(timeoutMs: 2000) {
            guard let img = panel.picture() else { return false }
            return self.countMatchingPixels(in: img, rect: bannerTopBorder, target: cyan) > 0
        }
        #expect(lpShown)
        panel.hide(animated: false)
        let closedCleared = await waitUntil(timeoutMs: 2000) {
            !panel.session.isLanded
        }
        #expect(closedCleared)
    }

    @Test(.enabled(if: phase2DisplayAwake)) @MainActor func livePanelWiresAppModelFindingsLearningAndMilestoneEvents() async throws {
        final class FakeLimiter: ChargeLimiting, @unchecked Sendable {
            func read() -> LimiterState { LimiterState(limit: 80, limitOn: true, optimizedOn: false) }
            func setLimit(_ limit: Int) {}
            func clearLimit() {}
            func setOptimizedCharging(_ on: Bool) {}
        }
        let folder = FileManager.default.temporaryDirectory.appending(path: "PixelCapLivePanel-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let stores = Stores(folder: folder)
        var settings = Settings.defaults
        settings.milestones = []
        try stores.save(settings)

        // Seed 6 weekdays so learning crosses weekdaysHalfway and emits .learned(.weekdaysHalfway).
        let cal = Calendar.current
        var days: [String] = []
        for ago in 1...12 {
            let d = cal.date(byAdding: .day, value: -ago, to: .now)!
            if !cal.isDateInWeekend(d) {
                let c = cal.dateComponents([.year, .month, .day], from: d)
                days.append(String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!))
            }
            if days.count == 6 { break }
        }
        try stores.save(UsageHistory(sessions: [], days: days))

        let model = AppModel(
            stores: stores,
            limiter: FakeLimiter(),
            readBattery: { BatteryInfo(percent: 80, onAC: true, isCharging: false) }
        )
        model.sample(recheck: true)
        #expect(!model.events.isEmpty)

        let panel = PanelWindow(rootView: LivePanel(model: model))
        defer { panel.hide(animated: false) }
        let visible = NSRect(x: 0, y: 0, width: 1440, height: 900)
        let icon = NSRect(x: 600, y: 876, width: 20, height: 24)
        panel.show(below: icon, visible: visible, animated: false)

        let cyan = Glow(.holding).mainRGB
        let bannerTopBorder = CGRect(x: 4, y: 164, width: 312, height: 1)
        let bannerShown = await waitUntil(timeoutMs: 2500) {
            guard model.events.isEmpty, let img = panel.picture() else { return false }
            return self.countMatchingPixels(in: img, rect: bannerTopBorder, target: cyan) > 0
        }
        #expect(bannerShown)
    }
}
