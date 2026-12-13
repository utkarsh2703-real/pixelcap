import Foundation
import Testing
@testable import PixelCapCore

/// Builds history for the `count` days before `end`, one session per day.
private func history(before end: Date, count: Int, session: (Date) -> (hour: Int, drop: Int)?) -> UsageHistory {
    var days: [String] = [], sessions: [UnpluggedSession] = []
    for n in 1...count {
        let day = newYork.startOfDay(for: newYork.date(byAdding: .day, value: -n, to: end)!)
        days.append(UsageHistory.dayKey(day, newYork))
        if let s = session(day) {
            let start = newYork.date(bySettingHour: s.hour, minute: 0, second: 0, of: day)!
            sessions.append(UnpluggedSession(start: start, end: start.addingTimeInterval(7200), startPercent: 100, endPercent: 100 - s.drop))
        }
    }
    return UsageHistory(sessions: sessions, days: days)
}

private func plan(_ h: UsageHistory, _ now: Date) -> Plan {
    LimitPlanner.plan(history: h, now: now, calendar: newYork)
}

private func weekend(_ d: Date) -> Bool { newYork.isDateInWeekend(d) }

// Wednesday 9 December 2026.
private let wednesday = at(2026, 12, 9, 9)

@Test func learnsForTenWeekdays() {
    // 13 days back covers 9 weekdays, 14 covers 10.
    #expect(plan(history(before: wednesday, count: 13) { _ in nil }, wednesday) == Plan(limit: 80, reason: .learning(recorded: 9, needed: 10)))
    #expect(plan(history(before: wednesday, count: 14) { _ in nil }, wednesday).reason == .enough)
    #expect(plan(UsageHistory(), wednesday).text == "LEARNING 0/10 DAYS")
}

@Test func learnsForFourWeekendDays() {
    let saturday = at(2026, 12, 12, 9)
    // 13 days back covers 3 weekend days, 14 covers 4.
    #expect(plan(history(before: saturday, count: 13) { _ in nil }, saturday).reason == .learning(recorded: 3, needed: 4))
    #expect(plan(history(before: saturday, count: 14) { _ in nil }, saturday).reason == .enough)
}

@Test(arguments: [(0, 80), (30, 80), (60, 80), (61, 85), (65, 85), (70, 90), (75, 95), (80, 100), (99, 100)])
func scalesWithUnpluggedUse(drop: Int, limit: Int) {
    let h = history(before: wednesday, count: 28) { _ in (14, drop) }
    #expect(plan(h, wednesday).limit == limit)
}

@Test func explainsBusyPeriods() {
    let p = plan(history(before: wednesday, count: 28) { _ in (14, 75) }, wednesday)
    #expect(p.reason == .busy(fromHour: 14))
    #expect(p.text == "95% - BUSY FROM 2PM")
    #expect(plan(history(before: wednesday, count: 28) { _ in nil }, wednesday).text == "80% IS ENOUGH TODAY")
}

@Test func clockText() {
    #expect([0, 1, 11, 12, 13, 23].map(Plan.clock) == ["12AM", "1AM", "11AM", "12PM", "1PM", "11PM"])
}

@Test func ignoresUseOutsideTheWindow() {
    // Now is 4pm; the 2pm stretch starts again in 22 hours.
    #expect(plan(history(before: wednesday, count: 28) { _ in (14, 90) }, at(2026, 12, 9, 16)).limit == 80)
}

@Test func oneUnusualDayDoesNotForceAFullCharge() {
    let outlier = at(2026, 12, 8)
    #expect(plan(history(before: wednesday, count: 28) { (14, $0 == outlier ? 95 : 20) }, wednesday).limit == 80)
}

@Test func takesTheBiggestStretchRatherThanTheSum() {
    var h = history(before: wednesday, count: 28) { _ in (10, 45) }
    h = UsageHistory(sessions: h.sessions + h.sessions.map {
        UnpluggedSession(start: $0.start + 14400, end: $0.end + 14400, startPercent: 100, endPercent: 60)
    }, days: h.days)
    #expect(plan(h, wednesday).limit == 80)
}

@Test func eveningsPlanForTheNextMorning() {
    let busyWeekdayMornings = { (d: Date) in weekend(d) ? nil : (hour: 8, drop: 80) }
    // Tuesday 10pm -> busy Wednesday.
    let tuesday = at(2026, 12, 8, 22)
    #expect(plan(history(before: tuesday, count: 28, session: busyWeekdayMornings), tuesday).reason == .busy(fromHour: 8))
    // Friday 10pm -> quiet Saturday.
    let friday = at(2026, 12, 11, 22)
    #expect(plan(history(before: friday, count: 28, session: busyWeekdayMornings), friday).limit == 80)
    // Saturday 10pm -> quiet Sunday.
    let saturday = at(2026, 12, 12, 22)
    #expect(plan(history(before: saturday, count: 28, session: busyWeekdayMornings), saturday).limit == 80)
    // Sunday 10pm -> busy Monday.
    let sunday = at(2026, 12, 13, 22)
    #expect(plan(history(before: sunday, count: 28, session: busyWeekdayMornings), sunday).limit == 100)
}

@Test func survivesDaylightSavingChanges() {
    // Clocks went back on 1 November 2026.
    let now = at(2026, 11, 4, 9)
    #expect(plan(history(before: now, count: 28) { _ in (14, 75) }, now) == Plan(limit: 95, reason: .busy(fromHour: 14)))
}

// Tuesday 8 December 2026; the four before it are 1 December, 24, 17 and 10 November.
private let tuesdayMorning = at(2026, 12, 8, 8)

private func busyOn(_ days: [Date], before now: Date, count: Int = 28) -> UsageHistory {
    history(before: now, count: count) { days.contains($0) ? (13, 75) : (9, 20) }
}

@Test func learnsAWeeklyRoutine() {
    let twice = [at(2026, 12, 1), at(2026, 11, 17)]
    let h = busyOn(twice, before: tuesdayMorning)
    #expect(plan(h, tuesdayMorning) == Plan(limit: 95, reason: .busy(fromHour: 13)))
    // Other weekdays are unaffected.
    for day in [7, 9, 10, 11] { #expect(plan(h, at(2026, 12, day, 8)).limit == 80) }
}

@Test func onceOnThatWeekdayIsNotARoutine() {
    for day in [at(2026, 12, 1), at(2026, 11, 10)] {
        #expect(plan(busyOn([day], before: tuesdayMorning), tuesdayMorning).limit == 80)
    }
    // Nor are two heavy days that fell on different weekdays.
    #expect(plan(busyOn([at(2026, 12, 1), at(2026, 12, 2)], before: tuesdayMorning), tuesdayMorning).limit == 80)
}

@Test func learnsAWeeklyRoutineAsSoonAsLearningEnds() {
    let h = busyOn([at(2026, 12, 1), at(2026, 11, 24)], before: tuesdayMorning, count: 14)
    #expect(plan(h, tuesdayMorning).limit == 95)
}

@Test func forgetsAWeeklyRoutineThatStopped() {
    // Busy on the two oldest of the last four Tuesdays, seen again a week later.
    let h = busyOn([at(2026, 11, 10), at(2026, 11, 17)], before: at(2026, 12, 15, 8), count: 36)
    #expect(plan(h, tuesdayMorning).limit == 95)
    #expect(plan(h, at(2026, 12, 15, 8)).limit == 80)
}

@Test func weeklyRoutinesArePlannedTheEveningBefore() {
    let early = history(before: at(2026, 12, 7, 22), count: 28) { newYork.component(.weekday, from: $0) == 3 ? (8, 75) : (9, 20) }
    #expect(plan(early, at(2026, 12, 7, 22)) == Plan(limit: 95, reason: .busy(fromHour: 8)))
    #expect(plan(early, at(2026, 12, 8, 22)).limit == 80)
}

@Test func aQuieterWeekdayKeepsTheUsualLimit() {
    // Busy every weekday except Tuesday: stay ready rather than risk running out.
    let h = history(before: tuesdayMorning, count: 28) { weekend($0) || newYork.component(.weekday, from: $0) == 3 ? nil : (13, 75) }
    #expect(plan(h, tuesdayMorning) == Plan(limit: 95, reason: .busy(fromHour: 13)))
}

@Test func weeklyRoutinesWorkOnWeekendsToo() {
    let saturday = at(2026, 12, 12, 8)
    let h = history(before: saturday, count: 28) { newYork.component(.weekday, from: $0) == 7 ? (13, 80) : nil }
    #expect(plan(h, saturday).limit == 100)
}

@Test func explainsItsWorking() {
    let h = busyOn([at(2026, 12, 1), at(2026, 11, 17)], before: tuesdayMorning)
    let insight = LimitPlanner.explain(history: h, now: tuesdayMorning, calendar: newYork)
    #expect(insight == Insight(plan: Plan(limit: 95, reason: .busy(fromHour: 13)), stretches: 28, biggestDrop: 75,
                               weekdays: 20, weekendDays: 8, dayName: "TUESDAY", usual: 20, routine: 75))
}

@Test func explainsWhileLearning() {
    // Saturday: five weekdays and one weekend day so far.
    let insight = LimitPlanner.explain(history: history(before: at(2026, 12, 12, 9), count: 6) { _ in (14, 40) }, now: at(2026, 12, 12, 9), calendar: newYork)
    #expect(insight == Insight(plan: Plan(limit: 80, reason: .learning(recorded: 1, needed: 4)), stretches: 6, biggestDrop: 40,
                               weekdays: 5, weekendDays: 1, dayName: "SATURDAY", usual: nil, routine: nil))
    let empty = LimitPlanner.explain(history: UsageHistory(), now: at(2026, 12, 13, 22), calendar: newYork)
    // Sunday evening plans for Monday.
    #expect(empty.dayName == "MONDAY" && empty.biggestDrop == nil)
}
