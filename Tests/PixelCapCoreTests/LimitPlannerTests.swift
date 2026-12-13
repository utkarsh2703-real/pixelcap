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
