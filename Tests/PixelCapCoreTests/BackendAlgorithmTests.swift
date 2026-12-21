import CryptoKit
import Foundation
import Testing
@testable import PixelCapCore

/// Deterministic pseudo-random generator for reproducible fuzz / property tests.
private struct SplitMix64: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9e3779b97f4a7c15
        var z = state
        z = (z ^ (z >> 30)) &* 0xbf58476d1ce4e5b9
        z = (z ^ (z >> 27)) &* 0x94d049bb133111eb
        return z ^ (z >> 31)
    }
}

private func makeCalendar(tz: String, locale: String = "en_US") -> Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: tz)!
    c.locale = Locale(identifier: locale)
    return c
}

private func date(_ cal: Calendar, _ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0, _ sec: Int = 0) -> Date {
    cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min, second: sec))!
}

private func buildHistory(
    before end: Date,
    count: Int,
    calendar: Calendar = newYork,
    sessions: (Date) -> [(hour: Int, minute: Int, durationMin: Int, drop: Int)]
) -> UsageHistory {
    var days: [String] = []
    var allSessions: [UnpluggedSession] = []
    for n in 1...count {
        let day = calendar.startOfDay(for: calendar.date(byAdding: .day, value: -n, to: end)!)
        days.append(UsageHistory.dayKey(day, calendar))
        for s in sessions(day) {
            let start = calendar.date(bySettingHour: s.hour, minute: s.minute, second: 0, of: day)!
            let finish = start.addingTimeInterval(TimeInterval(s.durationMin * 60))
            allSessions.append(UnpluggedSession(start: start, end: finish, startPercent: 100, endPercent: 100 - s.drop))
        }
    }
    return UsageHistory(sessions: allSessions, days: days)
}

@Suite("Backend Algorithm & Core Extensive Tests")
struct BackendAlgorithmTests {

    // MARK: - 1. LimitPlanner Exhaustive Math & Boundaries

    @Test func exhaustiveDropToLimitRoundingAndClamping() {
        let wed = at(2026, 12, 9, 9)
        for drop in 0...100 {
            let h = buildHistory(before: wed, count: 28) { _ in [(14, 0, 120, drop)] }
            let insight = LimitPlanner.explain(history: h, now: wed, calendar: newYork)
            let expectedLimit: Int
            if drop <= 60 {
                expectedLimit = 80
            } else {
                let raw = drop + 20
                expectedLimit = min(100, ((raw + 4) / 5) * 5)
            }
            #expect((80...100).contains(insight.plan.limit) && insight.plan.limit % 5 == 0, "Invalid AUTO limit \(insight.plan.limit) for drop \(drop)")
            #expect(insight.plan.limit == expectedLimit, "Drop \(drop): expected \(expectedLimit), got \(insight.plan.limit)")
            #expect(insight.usual == drop)
            #expect(insight.routine == drop)
            if expectedLimit == 80 {
                #expect(insight.plan.reason == .enough)
            } else {
                #expect(insight.plan.reason == .busy(fromHour: 14))
            }
        }
    }

    @Test func seventyFifthPercentileExactThresholdAcross20Weekdays() {
        let wed = at(2026, 12, 9, 9)
        // Collect the 20 weekdays in the 28-day lookback, avoiding putting 2 on Wednesdays
        // so that `routine` (2nd highest Wednesday) stays at 20 and isolates `usual` (75th pct).
        var candidateDays: [Date] = []
        for n in 1...28 {
            let d = newYork.startOfDay(for: newYork.date(byAdding: .day, value: -n, to: wed)!)
            if !newYork.isDateInWeekend(d), newYork.component(.weekday, from: d) != 4 {
                candidateDays.append(d)
            }
        }
        // With 20 weekdays, ceil(20 * 0.75) - 1 = 14 (15th smallest = 6th largest).
        // 5 heavy days out of 20 -> 75th percentile is still light (20%).
        let fiveHeavy = Set(candidateDays.prefix(5))
        let h5 = buildHistory(before: wed, count: 28) { d in [(14, 0, 120, fiveHeavy.contains(d) ? 75 : 20)] }
        let i5 = LimitPlanner.explain(history: h5, now: wed, calendar: newYork)
        #expect(i5.usual == 20 && i5.routine == 20 && i5.plan.limit == 80)

        // 6 heavy days out of 20 -> 75th percentile crosses to 75% -> limit 95%.
        let sixHeavy = Set(candidateDays.prefix(6))
        let h6 = buildHistory(before: wed, count: 28) { d in [(14, 0, 120, sixHeavy.contains(d) ? 75 : 20)] }
        let i6 = LimitPlanner.explain(history: h6, now: wed, calendar: newYork)
        #expect(i6.usual == 75 && i6.routine == 20 && i6.plan.limit == 95)
    }

    @Test func routineTakesSecondHighestOfSameWeekday() {
        let tue = at(2026, 12, 8, 8)
        let tuesdays = [at(2026, 12, 1), at(2026, 11, 24), at(2026, 11, 17), at(2026, 11, 10)]
        let dropsByDay: [Date: Int] = [
            tuesdays[0]: 90,
            tuesdays[1]: 72,
            tuesdays[2]: 65,
            tuesdays[3]: 20,
        ]
        let h = buildHistory(before: tue, count: 28) { d in
            [(13, 0, 120, dropsByDay[d] ?? 15)]
        }
        let insight = LimitPlanner.explain(history: h, now: tue, calendar: newYork)
        #expect(insight.usual == 15)
        #expect(insight.routine == 72)
        // 72 + 20 = 92 -> rounded up to 95
        #expect(insight.plan == Plan(limit: 95, reason: .busy(fromHour: 13)))
    }

    @Test func medianBusyHourWithVariedStartTimesAndTieBreaker() {
        let tue = at(2026, 12, 8, 8)
        // Three heavy Tuesdays starting at 10:00, 13:00, 17:00 -> 2nd highest drop is 75,
        // qualifying Tuesdays (drop >= 75) have offsets +2h (10am), +5h (1pm), +9h (5pm) -> median is 13:00 (1PM).
        let tuesdays: [Date: (Int, Int)] = [
            at(2026, 12, 1): (10, 80),
            at(2026, 11, 24): (13, 75),
            at(2026, 11, 17): (17, 75),
            at(2026, 11, 10): (9, 20),
        ]
        let h = buildHistory(before: tue, count: 28) { d in
            let s = tuesdays[d] ?? (9, 15)
            return [(s.0, 0, 120, s.1)]
        }
        let insight = LimitPlanner.explain(history: h, now: tue, calendar: newYork)
        #expect(insight.routine == 75)
        #expect(insight.plan == Plan(limit: 95, reason: .busy(fromHour: 13)))

        // Even count of qualifying days (2 days: 11:00 and 16:00): index (2 - 1) / 2 = 0 -> lower median (11AM).
        let twoTuesdays: [Date: (Int, Int)] = [
            at(2026, 12, 1): (11, 80),
            at(2026, 11, 24): (16, 75),
        ]
        let h2 = buildHistory(before: tue, count: 28) { d in
            let s = twoTuesdays[d] ?? (9, 15)
            return [(s.0, 0, 120, s.1)]
        }
        #expect(LimitPlanner.plan(history: h2, now: tue, calendar: newYork) == Plan(limit: 95, reason: .busy(fromHour: 11)))
    }

    @Test func twelveHourWindowExactStartAndEndBoundaries() {
        let wed = at(2026, 12, 9, 9, 0)
        // Session at exact window start (09:00:00) -> INCLUDED.
        let atStart = buildHistory(before: wed, count: 28) { _ in [(9, 0, 60, 75)] }
        #expect(LimitPlanner.plan(history: atStart, now: wed, calendar: newYork) == Plan(limit: 95, reason: .busy(fromHour: 9)))

        // Session 1 minute BEFORE window start (08:59:00, even though it runs until 14:59!) -> EXCLUDED.
        let beforeStart = buildHistory(before: wed, count: 28) { _ in [(8, 59, 360, 75)] }
        #expect(LimitPlanner.plan(history: beforeStart, now: wed, calendar: newYork) == Plan(limit: 80, reason: .enough))

        // Still plugged in, so running late: the last hour keeps counting, and no more than that.
        func pluggedIn(_ hour: Int, _ minute: Int) -> Plan {
            LimitPlanner.plan(history: beforeStart, now: at(2026, 12, 9, hour, minute), calendar: newYork, pluggedIn: true)
        }
        #expect(pluggedIn(9, 0) == Plan(limit: 95, reason: .busy(fromHour: 8)))
        #expect(pluggedIn(9, 59) == Plan(limit: 95, reason: .busy(fromHour: 8)))
        #expect(pluggedIn(10, 0) == Plan(limit: 80, reason: .enough))

        // Session 1 minute BEFORE window end (20:59:00, offset 11h59m) -> INCLUDED.
        let beforeEnd = buildHistory(before: wed, count: 28) { _ in [(20, 59, 60, 75)] }
        #expect(LimitPlanner.plan(history: beforeEnd, now: wed, calendar: newYork) == Plan(limit: 95, reason: .busy(fromHour: 20)))

        // Session at exact window end (21:00:00, offset 12h00m) -> EXCLUDED.
        let atEnd = buildHistory(before: wed, count: 28) { _ in [(21, 0, 60, 75)] }
        #expect(LimitPlanner.plan(history: atEnd, now: wed, calendar: newYork) == Plan(limit: 80, reason: .enough))
    }

    @Test func lookbackWindowExact28DayBoundaryAndExcludesToday() {
        let wed = at(2026, 12, 9, 9)
        // Session recorded on TODAY (ago = 0) must not count toward lookback.
        let todayOnly = UsageHistory(
            sessions: [UnpluggedSession(start: at(2026, 12, 9, 10), end: at(2026, 12, 9, 12), startPercent: 100, endPercent: 10)],
            days: ["2026-12-09"]
        )
        let todayInsight = LimitPlanner.explain(history: todayOnly, now: wed, calendar: newYork)
        #expect(todayInsight.weekdays == 0 && todayInsight.weekendDays == 0)
        #expect(todayInsight.plan.reason == .learning(recorded: 0, needed: 10))

        // Day ago = 28 (Wed 2026-11-11) IS included; ago = 29 (Tue 2026-11-10) is NOT included.
        let h29 = buildHistory(before: wed, count: 29) { _ in [] }
        let insight29 = LimitPlanner.explain(history: h29, now: wed, calendar: newYork)
        #expect(insight29.weekdays == 20 && insight29.weekendDays == 8)

        // Heavy session on ago = 28 + ago = 21 (two Wednesdays) triggers routine;
        // moving one day forward makes ago = 28 become ago = 29 and drops the routine.
        let day28 = at(2026, 11, 11) // Wed
        let day21 = at(2026, 11, 18) // Wed
        let hEdge = buildHistory(before: wed, count: 35) { d in
            (d == day28 || d == day21) ? [(13, 0, 120, 75)] : [(13, 0, 60, 10)]
        }
        #expect(LimitPlanner.plan(history: hEdge, now: wed, calendar: newYork).limit == 95)
        // One week later, day28 is 35 days ago -> only 1 heavy Wed remains in last 28 days -> back to 80.
        #expect(LimitPlanner.plan(history: hEdge, now: at(2026, 12, 16, 9), calendar: newYork).limit == 80)
    }

    @Test func dayTypeShiftAll168HoursOfWeek() {
        // Week starting Monday 2026-12-07 00:00 through Sunday 2026-12-13 23:00.
        let expectedNames = ["MONDAY", "TUESDAY", "WEDNESDAY", "THURSDAY", "FRIDAY", "SATURDAY", "SUNDAY"]
        for dayOffset in 0..<7 {
            for hour in 0..<24 {
                let d = at(2026, 12, 7 + dayOffset, hour, 0)
                let insight = LimitPlanner.explain(history: UsageHistory(), now: d, calendar: newYork)
                // From 18:00 onwards, +6h crosses midnight into the next day.
                let shiftedDay = (dayOffset + (hour >= 18 ? 1 : 0)) % 7
                #expect(insight.dayName == expectedNames[shiftedDay], "Mismatch at dayOffset=\(dayOffset) hour=\(hour)")
                let expectWeekend = shiftedDay == 5 || shiftedDay == 6
                let expectedNeeded = expectWeekend ? 4 : 10
                #expect(insight.plan.reason == .learning(recorded: 0, needed: expectedNeeded))
            }
        }
    }

    @Test func sundayEveningPlansForMondayWithoutSundayUse() {
        // A Mac used only Monday to Friday still has to be ready on Sunday evening for a busy Monday.
        let sundayNight = at(2026, 12, 13, 22, 0)
        var days: [String] = []
        var sessions: [UnpluggedSession] = []
        for n in 1...28 {
            let day = newYork.startOfDay(for: newYork.date(byAdding: .day, value: -n, to: sundayNight)!)
            if !newYork.isDateInWeekend(day) {
                days.append(UsageHistory.dayKey(day, newYork))
                let morning = newYork.date(bySettingHour: 8, minute: 0, second: 0, of: day)!
                sessions.append(UnpluggedSession(start: morning, end: morning.addingTimeInterval(14400), startPercent: 100, endPercent: 20))
            }
        }
        let history = UsageHistory(sessions: sessions, days: days)
        let insight = LimitPlanner.explain(history: history, now: sundayNight, calendar: newYork)
        #expect(insight.dayName == "MONDAY")
        #expect(insight.weekdays == 20 && insight.weekendDays == 0)
        #expect(insight.usual == 80 && insight.routine == 80)
        let mondayOnlySessions = sessions.filter { newYork.component(.weekday, from: $0.start) == 2 }
        let mondayOnlyHistory = UsageHistory(sessions: mondayOnlySessions, days: days)
        let mondayOnlyInsight = LimitPlanner.explain(history: mondayOnlyHistory, now: sundayNight, calendar: newYork)
        #expect(mondayOnlyInsight.usual == 0 && mondayOnlyInsight.routine == 80)
        #expect(mondayOnlyInsight.plan == Plan(limit: 100, reason: .busy(fromHour: 8)))
        // Monday evening plans for a quiet Tuesday.
        #expect(LimitPlanner.plan(history: mondayOnlyHistory, now: at(2026, 12, 14, 22), calendar: newYork).limit == 80)
    }

    @Test func survivesBothSpringForwardAndFallBackDST() {
        // Spring Forward: Sunday 2026-03-08 02:00 -> 03:00 in America/New_York.
        let afterSpring = at(2026, 3, 11, 9, 0) // Wed
        let hSpring = buildHistory(before: afterSpring, count: 28) { _ in [(14, 0, 120, 75)] }
        #expect(LimitPlanner.plan(history: hSpring, now: afterSpring, calendar: newYork) == Plan(limit: 95, reason: .busy(fromHour: 14)))

        // Planning on Spring Forward eve (Sat 2026-03-07 22:00 EST) for Sunday 08:00 EDT.
        let springEve = at(2026, 3, 7, 22, 0)
        let hSpringEve = buildHistory(before: springEve, count: 28) { d in
            newYork.isDateInWeekend(d) ? [(8, 0, 120, 75)] : []
        }
        #expect(LimitPlanner.plan(history: hSpringEve, now: springEve, calendar: newYork) == Plan(limit: 95, reason: .busy(fromHour: 8)))

        // Fall Back: Sunday 2026-11-01 02:00 -> 01:00 in America/New_York.
        let fallBackEve = at(2026, 10, 31, 22, 0)
        let hFallEve = buildHistory(before: fallBackEve, count: 28) { d in
            newYork.isDateInWeekend(d) ? [(8, 0, 120, 75)] : []
        }
        #expect(LimitPlanner.plan(history: hFallEve, now: fallBackEve, calendar: newYork) == Plan(limit: 95, reason: .busy(fromHour: 8)))
    }

    @Test func worksAcrossTimeZonesAndNonUSWeekends() {
        // UTC, India (UTC+5:30 half-hour offset), Tokyo (UTC+9), Auckland (Southern Hemisphere DST).
        for tz in ["UTC", "Asia/Kolkata", "Asia/Tokyo", "Pacific/Auckland"] {
            let cal = makeCalendar(tz: tz)
            let now = date(cal, 2026, 12, 9, 9) // Wednesday
            let h = buildHistory(before: now, count: 28, calendar: cal) { _ in [(14, 0, 120, 75)] }
            let p = LimitPlanner.plan(history: h, now: now, calendar: cal)
            #expect(p == Plan(limit: 95, reason: .busy(fromHour: 14)), "Failed in timezone \(tz)")
        }

        // Israel locale: weekend is Friday & Saturday; Sunday is a weekday.
        let israel = makeCalendar(tz: "Asia/Jerusalem", locale: "he_IL")
        let friday = date(israel, 2026, 12, 11, 9)
        let sunday = date(israel, 2026, 12, 13, 9)
        #expect(israel.isDateInWeekend(friday))
        #expect(!israel.isDateInWeekend(sunday))
        let h = buildHistory(before: sunday, count: 30, calendar: israel) { d in
            israel.isDateInWeekend(d) ? [(13, 0, 120, 80)] : [(13, 0, 120, 20)]
        }
        #expect(LimitPlanner.plan(history: h, now: friday, calendar: israel).limit == 100)
        #expect(LimitPlanner.plan(history: h, now: sunday, calendar: israel).limit == 80)
    }

    @Test func randomizedFuzzInvariantsOver500Histories() {
        var rng = SplitMix64(state: 0xDEADBEEF_CAFEBABE)
        let baseNow = at(2026, 12, 14, 0, 0)
        for trial in 0..<500 {
            let now = baseNow.addingTimeInterval(TimeInterval(Int.random(in: 0..<(7 * 24 * 60), using: &rng) * 60))
            let dayCount = Int.random(in: 0...60, using: &rng)
            var days: [String] = []
            var sessions: [UnpluggedSession] = []
            for _ in 0..<dayCount {
                let ago = Int.random(in: 0...65, using: &rng)
                let d = newYork.startOfDay(for: newYork.date(byAdding: .day, value: -ago, to: now)!)
                days.append(UsageHistory.dayKey(d, newYork))
                let sCount = Int.random(in: 0...4, using: &rng)
                for _ in 0..<sCount {
                    let startMin = Int.random(in: 0..<1440, using: &rng)
                    let durMin = Int.random(in: 0...720, using: &rng)
                    let startPct = Int.random(in: 0...100, using: &rng)
                    let endPct = Int.random(in: 0...100, using: &rng) // intentionally allows endPct > startPct
                    let start = d.addingTimeInterval(TimeInterval(startMin * 60))
                    sessions.append(UnpluggedSession(start: start, end: start.addingTimeInterval(TimeInterval(durMin * 60)),
                                                     startPercent: startPct, endPercent: endPct))
                }
            }
            let history = UsageHistory(sessions: sessions, days: days)
            let insight = LimitPlanner.explain(history: history, now: now, calendar: newYork)

            // Core invariants: AUTO is always 80...100 in steps of 5, never below 80.
            #expect((80...100).contains(insight.plan.limit) && insight.plan.limit % 5 == 0, "Trial \(trial): invalid AUTO limit \(insight.plan.limit)")
            #expect(insight.weekdays + insight.weekendDays <= 28)
            #expect(insight.stretches == sessions.count)

            switch insight.plan.reason {
            case let .learning(recorded, needed):
                #expect(recorded < needed)
                #expect(insight.plan.limit == 80)
                #expect(insight.usual == nil && insight.routine == nil)
            case .enough:
                #expect(insight.plan.limit == 80)
                #expect(insight.usual != nil && insight.routine != nil)
                #expect(max(insight.usual!, insight.routine!) <= 60)
            case let .busy(hour):
                #expect(insight.plan.limit > 80)
                #expect((0...23).contains(hour))
                #expect(insight.usual != nil && insight.routine != nil)
                #expect(max(insight.usual!, insight.routine!) > 60)
                #expect(!Plan.clock(hour).isEmpty)
            }

            // Reminder invariant on every fuzzed insight
            let pct = Int.random(in: 0...100, using: &rng)
            let onAC = Bool.random(using: &rng)
            let rem = Reminder.plugIn(insight, battery: BatteryInfo(percent: pct, onAC: onAC, isCharging: onAC),
                                      target: insight.plan.limit, lastSent: nil, now: now, calendar: newYork)
            if onAC || pct >= 90 || pct >= insight.plan.limit || insight.plan.limit == 80 {
                #expect(rem == nil, "Trial \(trial): unexpected reminder")
            }

            // UsageCharts invariant
            let charts = UsageCharts(history: history, now: now, calendar: newYork)
            #expect(charts.days.count == 28)
            #expect(charts.weekdays.count == 7)
            #expect(charts.hours.count == 24)
            #expect(charts.hours.allSatisfy { (0...100).contains($0) })
        }
    }

    // MARK: - 2. UsageHistory & UsageCharts Deep Edge Cases

    @Test func continuousGapAndMaxGapExactBoundaries() {
        // continuousGap == 300s (5 min): onAC extends session.end to now; 301s keeps last sample.
        var h300 = UsageHistory()
        h300.record(percent: 80, onAC: false, at: at(2026, 12, 1, 10, 0), calendar: newYork)
        h300.record(percent: 60, onAC: false, at: at(2026, 12, 1, 11, 0), calendar: newYork)
        h300.record(percent: 60, onAC: true, at: at(2026, 12, 1, 11, 5), calendar: newYork)
        #expect(h300.sessions.first?.end == at(2026, 12, 1, 11, 5))

        var h301 = UsageHistory()
        h301.record(percent: 80, onAC: false, at: at(2026, 12, 1, 10, 0), calendar: newYork)
        h301.record(percent: 60, onAC: false, at: at(2026, 12, 1, 11, 0), calendar: newYork)
        h301.record(percent: 60, onAC: true, at: at(2026, 12, 1, 11, 5).addingTimeInterval(1), calendar: newYork)
        #expect(h301.sessions.first?.end == at(2026, 12, 1, 11, 0))

        // maxGap == 12h (43200s): continues session; 12h + 1s splits session.
        var h12h = UsageHistory()
        h12h.record(percent: 90, onAC: false, at: at(2026, 12, 1, 8, 0), calendar: newYork)
        h12h.record(percent: 50, onAC: false, at: at(2026, 12, 1, 20, 0), calendar: newYork)
        #expect(h12h.sessions.isEmpty)
        #expect(h12h.open?.drop == 40)

        var h12hPlus1 = UsageHistory()
        h12hPlus1.record(percent: 90, onAC: false, at: at(2026, 12, 1, 8, 0), calendar: newYork)
        h12hPlus1.record(percent: 70, onAC: false, at: at(2026, 12, 1, 9, 0), calendar: newYork)
        h12hPlus1.record(percent: 50, onAC: false, at: at(2026, 12, 1, 21, 0).addingTimeInterval(1), calendar: newYork)
        #expect(h12hPlus1.sessions.map(\.drop) == [20])
        #expect(h12hPlus1.open?.startPercent == 50)
    }

    @Test func aSmallReboundStaysInTheSameStretch() {
        // A resting battery can read a point or two higher; a bigger rise means it was charged.
        func drops(reboundTo percent: Int, after minutes: Int) -> [Int] {
            var h = UsageHistory()
            h.record(percent: 100, onAC: false, at: at(2026, 12, 1, 9, 0), calendar: newYork)
            h.record(percent: 60, onAC: false, at: at(2026, 12, 1, 11, 0), calendar: newYork)
            h.record(percent: percent, onAC: false, at: at(2026, 12, 1, 11, minutes), calendar: newYork)
            h.record(percent: 20, onAC: false, at: at(2026, 12, 1, 14, 0), calendar: newYork)
            h.record(percent: 20, onAC: true, at: at(2026, 12, 1, 14, 1), calendar: newYork)
            return h.sessions.map(\.drop)
        }
        for minutes in [1, 50] {
            #expect(drops(reboundTo: 61, after: minutes) == [80])
            #expect(drops(reboundTo: 62, after: minutes) == [80])
            #expect(drops(reboundTo: 63, after: minutes) == [40, 43])
        }
    }

    @Test func usageChartsExactHourBoundaryAndDSTTransitions() {
        // Ending exactly at 12:00 doesn't count as unplugged in the 12 o'clock hour.
        let s = UnpluggedSession(start: at(2026, 12, 10, 10, 0), end: at(2026, 12, 10, 12, 0), startPercent: 90, endPercent: 60)
        let h = UsageHistory(sessions: [s], days: ["2026-12-10"])
        let charts = UsageCharts(history: h, now: at(2026, 12, 10, 15), calendar: newYork)
        #expect(charts.hours[10] == 100 && charts.hours[11] == 100)
        #expect(charts.hours[9] == 0 && charts.hours[12] == 0)

        // DST Fall Back night (2026-11-01 00:30 EDT -> 03:30 EST, 4 real hours) terminates cleanly.
        let fallStart = date(newYork, 2026, 11, 1, 0, 30)
        let fallSession = UnpluggedSession(start: fallStart, end: fallStart.addingTimeInterval(4 * 3600), startPercent: 90, endPercent: 60)
        let fallCharts = UsageCharts(history: UsageHistory(sessions: [fallSession], days: ["2026-11-01"]),
                                     now: date(newYork, 2026, 11, 1, 12), calendar: newYork)
        #expect(fallCharts.hours[0] == 100 && fallCharts.hours[1] == 100 && fallCharts.hours[2] == 100 && fallCharts.hours[3] == 100)

        // DST Spring Forward night (2026-03-08 01:30 EST -> 03:30 EDT, 1 real hour; hour 2 doesn't exist).
        let springStart = date(newYork, 2026, 3, 8, 1, 30)
        let springSession = UnpluggedSession(start: springStart, end: springStart.addingTimeInterval(3600), startPercent: 90, endPercent: 70)
        let springCharts = UsageCharts(history: UsageHistory(sessions: [springSession], days: ["2026-03-08"]),
                                       now: date(newYork, 2026, 3, 8, 12), calendar: newYork)
        #expect(springCharts.hours[1] == 100 && springCharts.hours[2] == 0 && springCharts.hours[3] == 100)

        // Malformed inverted session (end < start) doesn't hang or crash.
        let bad = UnpluggedSession(start: at(2026, 12, 10, 12, 0), end: at(2026, 12, 10, 10, 0), startPercent: 50, endPercent: 80)
        #expect(bad.drop == 0)
        let badCharts = UsageCharts(history: UsageHistory(sessions: [bad], days: ["2026-12-10"]),
                                    now: at(2026, 12, 10, 15), calendar: newYork)
        #expect(badCharts.hours.allSatisfy { $0 == 0 })
    }

    @Test func twoHeavyWeekdaysPerWeekElevatesUsualAcrossAllWeekdays() {
        // When 2 out of 5 weekdays (40% > 25%) are heavy (e.g., Tue & Thu), the 75th percentile
        // (`usual`) rises for every weekday so even quieter weekdays stay prepared.
        let wed = at(2026, 12, 9, 8)
        let h = buildHistory(before: wed, count: 28) { d in
            let w = newYork.component(.weekday, from: d)
            return (w == 3 || w == 5) ? [(13, 0, 240, 75)] : [(10, 0, 120, 20)]
        }
        let insight = LimitPlanner.explain(history: h, now: wed, calendar: newYork)
        #expect(insight.usual == 75)
        #expect(insight.routine == 20)
        #expect(insight.plan == Plan(limit: 95, reason: .busy(fromHour: 13)))
    }

    @Test func twelveWeekDynamicRoutineShiftSimulation() throws {
        // 84-day (12-week) simulation starting Monday 2026-11-02:
        // Weeks 1–6 (days 0..<42): Tue afternoon heavy (75% drop 13:00–18:00), Sat morning heavy (80% drop 08:00–13:00), others light (25%).
        // Weeks 7–10 (days 42..<70): Routine shifts -> Mon afternoon heavy (70% drop 14:00–18:00), Tue/Sat become light (20%).
        // Weeks 11–12 (days 70..<84): Vacation -> plugged in all day (0% drop).
        var history = UsageHistory()
        var percent = 100
        let startDay = at(2026, 11, 2, 0, 0)

        func planAt(_ dayOffset: Int, hour: Int) -> Plan {
            let d = newYork.date(byAdding: .day, value: dayOffset, to: startDay)!
            let probe = newYork.date(bySettingHour: hour, minute: 0, second: 0, of: d)!
            return LimitPlanner.plan(history: history, now: probe, calendar: newYork)
        }

        var checkpoints: [String: Plan] = [:]

        for dayOffset in 0..<84 {
            let day = newYork.date(byAdding: .day, value: dayOffset, to: startDay)!
            let weekday = newYork.component(.weekday, from: day) // 1=Sun, 2=Mon, 3=Tue, 7=Sat

            if dayOffset == 12 { checkpoints["w2-sat-learning"] = planAt(dayOffset, hour: 8) }
            if dayOffset == 14 { checkpoints["w3-mon-learned"] = planAt(dayOffset, hour: 8) }
            if dayOffset == 22 { checkpoints["w4-tue-routine"] = planAt(dayOffset, hour: 8) }
            if dayOffset == 23 { checkpoints["w4-wed-light"] = planAt(dayOffset, hour: 8) }
            if dayOffset == 25 { checkpoints["w4-fri-eve-for-sat"] = planAt(dayOffset, hour: 22) }
            if dayOffset == 56 { checkpoints["w9-mon-shifted"] = planAt(dayOffset, hour: 8) }
            if dayOffset == 64 { checkpoints["w10-tue-forgotten"] = planAt(dayOffset, hour: 8) }
            if dayOffset == 83 { checkpoints["w12-sun-vacation"] = planAt(dayOffset, hour: 8) }

            let stretch: (startMin: Int, endMin: Int, drop: Int)?
            if dayOffset < 42 {
                switch weekday {
                case 3: stretch = (13 * 60, 18 * 60, 75)
                case 7: stretch = (8 * 60, 13 * 60, 80)
                default: stretch = (10 * 60, 12 * 60, 25)
                }
            } else if dayOffset < 70 {
                switch weekday {
                case 2: stretch = (14 * 60, 18 * 60, 70)
                default: stretch = (10 * 60, 12 * 60, 20)
                }
            } else {
                stretch = nil
            }

            // Sample every 5 minutes (24,192 samples across 84 days)
            for minuteOfDay in stride(from: 0, to: 1440, by: 5) {
                let ts = day.addingTimeInterval(TimeInterval(minuteOfDay * 60))
                if let s = stretch, minuteOfDay >= s.startMin && minuteOfDay < s.endMin {
                    let elapsed = minuteOfDay - s.startMin
                    let duration = max(1, s.endMin - s.startMin - 5)
                    let drained = Int((Double(s.drop) * Double(elapsed) / Double(duration)).rounded())
                    percent = 100 - min(s.drop, drained)
                    history.record(percent: percent, onAC: false, at: ts, calendar: newYork)
                } else {
                    percent = min(100, percent + 5)
                    history.record(percent: percent, onAC: true, at: ts, calendar: newYork)
                }
            }
        }

        // Verify phase transitions
        #expect(checkpoints["w2-sat-learning"]?.reason == .learning(recorded: 2, needed: 4))
        #expect(checkpoints["w3-mon-learned"] == Plan(limit: 80, reason: .enough))
        #expect(checkpoints["w4-tue-routine"] == Plan(limit: 95, reason: .busy(fromHour: 13)))
        #expect(checkpoints["w4-wed-light"] == Plan(limit: 80, reason: .enough))
        #expect(checkpoints["w4-fri-eve-for-sat"] == Plan(limit: 100, reason: .busy(fromHour: 8)))
        // After routine shift: Monday adopts 90% (70 + 20) from 2PM; Tuesday drops back to 80% once old Tuesdays age out.
        #expect(checkpoints["w9-mon-shifted"] == Plan(limit: 90, reason: .busy(fromHour: 14)))
        #expect(checkpoints["w10-tue-forgotten"] == Plan(limit: 80, reason: .enough))
        #expect(checkpoints["w12-sun-vacation"] == Plan(limit: 80, reason: .enough))

        // Verify 8-week pruning kept history strictly bounded (~56–57 days) and serializable cleanly.
        #expect(history.days.count <= 57)
        let encoded = try JSONEncoder().encode(history)
        #expect(encoded.count < 20_000, "8-week history JSON unexpectedly large: \(encoded.count) bytes")
        #expect(UsageHistory.load(from: encoded) == history)
    }

    // MARK: - 3. LimitApplier & LimitPolicy Exhaustive State & Failure Tests

    private final class ScriptedLimiter: ChargeLimiting, @unchecked Sendable {
        struct IOError: Error, Equatable {}
        var state: LimiterState
        var log: [String] = []
        var failReadOnCall: Int?
        var failClear = false
        var failOptimized = false
        var limitDelayReads = 0
        var optimizedDelayReads = 0
        private var readCalls = 0
        private var staleLimit: (Int, Bool)?
        private var staleOptimized: Bool?

        init(_ state: LimiterState) { self.state = state }

        func read() throws -> LimiterState {
            readCalls += 1
            if failReadOnCall == readCalls { throw IOError() }
            var out = state
            if let staleLimit, limitDelayReads > 0 {
                limitDelayReads -= 1
                out.limit = staleLimit.0
                out.limitOn = staleLimit.1
            }
            if let staleOptimized, optimizedDelayReads > 0 {
                optimizedDelayReads -= 1
                out.optimizedOn = staleOptimized
            }
            return out
        }

        func setLimit(_ limit: Int) throws {
            log.append("set \(limit)")
            if limitDelayReads > 0 { staleLimit = (state.limit, state.limitOn) }
            state.limit = limit
            state.limitOn = true
        }

        func clearLimit() throws {
            log.append("clear")
            if failClear { throw IOError() }
            if limitDelayReads > 0 { staleLimit = (state.limit, state.limitOn) }
            state.limit = 100
            state.limitOn = false
        }

        func setOptimizedCharging(_ on: Bool) throws {
            log.append("optimized \(on)")
            if failOptimized { throw IOError() }
            if optimizedDelayReads > 0 { staleOptimized = state.optimizedOn }
            state.optimizedOn = on
        }
    }

    @Test func limitApplierExactRetryBoundaryAndFailureAtomicity() throws {
        // Exactly 6 stale reads succeeds (initial read + 6 retries = 7 reads total).
        do {
            let l = ScriptedLimiter(LimiterState(limit: 100, limitOn: false, optimizedOn: false))
            l.limitDelayReads = 6
            var saved: Bool? = false
            try LimitApplier.apply(target: 85, saved: saved, to: l, save: { saved = $0 }, wait: {})
            #expect(l.state.limit == 85)
        }
        // 7 stale reads fails with .notApplied.
        do {
            let l = ScriptedLimiter(LimiterState(limit: 100, limitOn: false, optimizedOn: false))
            l.limitDelayReads = 7
            #expect(throws: LimitApplier.Failure.notApplied(wanted: 85, got: 100)) {
                try LimitApplier.apply(target: 85, saved: false, to: l, save: { _ in }, wait: {})
            }
        }
        // 6 stale optimized reads succeeds; 7 fails with .optimizedCharging.
        do {
            let l = ScriptedLimiter(LimiterState(limit: 80, limitOn: true, optimizedOn: true))
            l.optimizedDelayReads = 6
            var saved: Bool?
            try LimitApplier.apply(target: 80, saved: saved, to: l, save: { saved = $0 }, wait: {})
            #expect(saved == true && l.log == ["optimized false"]) // No redundant setLimit!
        }
        do {
            let l = ScriptedLimiter(LimiterState(limit: 80, limitOn: true, optimizedOn: true))
            l.optimizedDelayReads = 7
            #expect(throws: LimitApplier.Failure.optimizedCharging) {
                try LimitApplier.apply(target: 80, saved: true, to: l, save: { _ in }, wait: {})
            }
        }
        // If `save` throws before turning off Optimized Charging, NO hardware writes occur.
        do {
            struct DiskFull: Error {}
            let l = ScriptedLimiter(LimiterState(limit: 100, limitOn: false, optimizedOn: true))
            #expect(throws: DiskFull.self) {
                try LimitApplier.apply(target: 80, saved: nil, to: l, save: { _ in throw DiskFull() }, wait: {})
            }
            #expect(l.log.isEmpty)
            #expect(l.state == LimiterState(limit: 100, limitOn: false, optimizedOn: true))
        }
        // If `clearLimit` throws during OFF restore, `saved` is NOT wiped so retry still restores optimized charging.
        do {
            let l = ScriptedLimiter(LimiterState(limit: 80, limitOn: true, optimizedOn: false))
            l.failClear = true
            var saved: Bool? = true
            #expect(throws: ScriptedLimiter.IOError.self) {
                try LimitApplier.apply(target: nil, saved: saved, to: l, save: { saved = $0 }, wait: {})
            }
            #expect(saved == true)
            // Retry succeeds once error clears
            l.failClear = false
            try LimitApplier.apply(target: nil, saved: saved, to: l, save: { saved = $0 }, wait: {})
            #expect(saved == nil && l.state == LimiterState(limit: 100, limitOn: false, optimizedOn: true))
        }
        // Initial read failure and verification read failure both propagate cleanly.
        do {
            let l1 = ScriptedLimiter(LimiterState(limit: 100, limitOn: false, optimizedOn: true))
            l1.failReadOnCall = 1
            #expect(throws: ScriptedLimiter.IOError.self) {
                try LimitApplier.apply(target: 80, saved: nil, to: l1, save: { _ in }, wait: {})
            }
            let l2 = ScriptedLimiter(LimiterState(limit: 100, limitOn: false, optimizedOn: true))
            l2.failReadOnCall = 2
            #expect(throws: ScriptedLimiter.IOError.self) {
                try LimitApplier.apply(target: 80, saved: true, to: l2, save: { _ in }, wait: {})
            }
        }
    }

    @Test func topUpAdvanceFullTransitionMatrix() {
        // Test edge cases: 100% on battery (does NOT complete unless sawCharging), 100% on AC (always completes),
        // plugged in not charging yet keeps sawCharging=false, charging flips sawCharging=true.
        #expect(LimitPolicy.advance(TopUp(sawCharging: false), battery: BatteryInfo(percent: 100, onAC: false, isCharging: false)) == TopUp(sawCharging: false))
        #expect(LimitPolicy.advance(TopUp(sawCharging: true), battery: BatteryInfo(percent: 100, onAC: false, isCharging: false)) == nil)
        #expect(LimitPolicy.advance(TopUp(sawCharging: false), battery: BatteryInfo(percent: 100, onAC: true, isCharging: false)) == nil)
        #expect(LimitPolicy.advance(TopUp(sawCharging: false), battery: BatteryInfo(percent: 99, onAC: true, isCharging: true)) == TopUp(sawCharging: true))
        #expect(LimitPolicy.advance(TopUp(sawCharging: true), battery: BatteryInfo(percent: 99, onAC: true, isCharging: false)) == TopUp(sawCharging: true))
    }

    // MARK: - 4. Reminder, Settings, BatteryInfo, StatusLabel, Update Edge Cases

    @Test func reminderMidnightWrapAndToppedUpText() {
        #expect(Reminder.toppedUp.title == "Topped up")
        #expect(Reminder.toppedUp.body.contains("100%"))

        let insight = Insight(
            plan: Plan(limit: 95, reason: .busy(fromHour: 0)),
            stretches: 20, biggestDrop: 75, weekdays: 20, weekendDays: 8,
            dayName: "TUESDAY", usual: 75, routine: 75
        )
        let rBefore = Reminder.plugIn(insight, battery: BatteryInfo(percent: 50, onAC: false, isCharging: false),
                                      target: 95, lastSent: nil, now: at(2026, 12, 7, 23, 30), calendar: newYork)
        #expect(rBefore?.title == "Plug in before 12AM")

        let rNow = Reminder.plugIn(insight, battery: BatteryInfo(percent: 50, onAC: false, isCharging: false),
                                   target: 95, lastSent: nil, now: at(2026, 12, 8, 0, 15), calendar: newYork)
        #expect(rNow?.title == "Plug in now")

        // Exact quietPeriod boundary: 12h - 1s blocked, exact 12h allowed, exact same timestamp blocked.
        let now = at(2026, 12, 8, 12, 0)
        let insight2 = Insight(plan: Plan(limit: 95, reason: .busy(fromHour: 15)), stretches: 20, biggestDrop: 75,
                               weekdays: 20, weekendDays: 8, dayName: "TUESDAY", usual: 75, routine: 75)
        #expect(Reminder.plugIn(insight2, battery: BatteryInfo(percent: 40, onAC: false, isCharging: false),
                                target: 95, lastSent: now, now: now, calendar: newYork) == nil)
        #expect(Reminder.plugIn(insight2, battery: BatteryInfo(percent: 40, onAC: false, isCharging: false),
                                target: 95, lastSent: now.addingTimeInterval(-12 * 3600 + 1), now: now, calendar: newYork) == nil)
        #expect(Reminder.plugIn(insight2, battery: BatteryInfo(percent: 40, onAC: false, isCharging: false),
                                target: 95, lastSent: now.addingTimeInterval(-12 * 3600), now: now, calendar: newYork) != nil)
    }

    @Test func settingsForwardCompatibilityAndExtremeValues() throws {
        // Extra unknown keys in JSON should still decode cleanly (forward compatibility).
        let extra = Data(#"{"version":1,"mode":"auto","manualLimit":85,"reminders":true,"futureField":"ignored"}"#.utf8)
        let loaded = Settings.load(from: extra)
        #expect(loaded.mode == .auto && loaded.manualLimit == 85 && loaded.reminders == true)

        // Unknown mode string falls back to defaults.
        let badMode = Data(#"{"version":1,"mode":"turbo","manualLimit":85}"#.utf8)
        #expect(Settings.load(from: badMode) == .defaults)

        // Extreme invalid limits rejected.
        for bad in [Int.min, -1, 79, 81, 84, 86, 99, 101, Int.max] {
            #expect(throws: Settings.Invalid.limit(bad)) { try Settings(manualLimit: bad) }
        }
    }

    @Test func batteryInfoRoundingAndHealthBoundaries() {
        func ps(current: Int, max: Int, state: String = "AC Power", charging: Bool = false) -> [String: Any] {
            ["Type": "InternalBattery", "Current Capacity": current, "Max Capacity": max,
             "Power Source State": state, "Is Charging": charging]
        }
        #expect(BatteryInfo(powerSource: ps(current: 1, max: 3))?.percent == 33)
        #expect(BatteryInfo(powerSource: ps(current: 2, max: 3))?.percent == 67)
        #expect(BatteryInfo(powerSource: ps(current: -10, max: 100))?.percent == 0)
        #expect(BatteryInfo(powerSource: ps(current: 50, max: -100)) == nil)

        func health(_ text: String) -> Int? {
            BatteryHealth.parse(Data(#"{"SPPowerDataType":[{"sppower_battery_health_info":{"sppower_battery_health_maximum_capacity":"\#(text)"}}]}"#.utf8))
        }
        #expect(health("0%") == nil)
        #expect(health("1%") == 1)
        #expect(health("100%") == 100)
        #expect(health("101%") == nil)
        #expect(health("N/A") == nil)
    }

    @Test func autoPlanIsAlways80To100AcrossExtremeHistories() {
        let wed = at(2026, 12, 9, 9)
        let sat = at(2026, 12, 12, 9)
        let histories: [UsageHistory] = [
            UsageHistory(),
            buildHistory(before: wed, count: 9) { _ in [(10, 0, 60, 0)] },                  // learning weekdays
            buildHistory(before: sat, count: 10) { d in newYork.isDateInWeekend(d) ? [(10, 0, 60, 0)] : [] }, // learning weekend
            buildHistory(before: wed, count: 28) { _ in [] },                               // recorded, zero unplugged use
            buildHistory(before: wed, count: 28) { _ in [(12, 0, 60, 1)] },                 // tiny drops
            buildHistory(before: wed, count: 28) { _ in [(12, 0, 180, 100)] },              // extreme 100% drops
            // Negative / rebounding sessions (endPercent > startPercent).
            UsageHistory(
                sessions: (1...28).map { ago in
                    let start = newYork.date(byAdding: .day, value: -ago, to: wed)!
                    return UnpluggedSession(start: start, end: start.addingTimeInterval(3600), startPercent: 20, endPercent: 95)
                },
                days: (1...28).map { UsageHistory.dayKey(newYork.date(byAdding: .day, value: -$0, to: wed)!, newYork) }
            ),
        ]
        for history in histories {
            for day in [wed, sat] {
                for hour in stride(from: 0, to: 24, by: 3) {
                    let now = newYork.date(bySettingHour: hour, minute: 0, second: 0, of: day)!
                    for pluggedIn in [false, true] {
                        let plan = LimitPlanner.plan(history: history, now: now, calendar: newYork, pluggedIn: pluggedIn)
                        #expect((80...100).contains(plan.limit) && plan.limit % 5 == 0,
                                "AUTO limit \(plan.limit) out of 80...100 at hour \(hour)")
                    }
                }
            }
        }
    }

    @Test func updateVersionAndSignatureEdgeCases() throws {
        // Multi-digit numeric comparison (not lexicographical string comparison).
        let v9 = try #require(AppVersion("0.9.99"))
        let v10 = try #require(AppVersion("0.10.0"))
        #expect(v9 < v10)
        #expect(AppVersion("vv1.0.0") == nil)
        #expect(AppVersion(" 1.0.0") == nil)
        #expect(AppVersion("1.0.0 ") == nil)

        // File URLs rejected in GitHub release JSON (must be https).
        let feed = URL(string: "https://api.github.com/repos/owner/pixelcap/releases/latest")!
        let fileReply = Data(#"{"tag_name":"v2.0.0","assets":[{"name":"PixelCap-2.0.0.zip","browser_download_url":"file:///tmp/a.zip"},{"name":"PixelCap-2.0.0.zip.sig","browser_download_url":"file:///tmp/a.zip.sig"}]}"#.utf8)
        #expect(Release(github: fileReply, feed: feed) == nil)

        // Valid signature over empty archive vs wrong-length public key.
        let key = Curve25519.Signing.PrivateKey()
        let pub = key.publicKey.rawRepresentation.base64EncodedString()
        let emptySig = Data(try key.signature(for: Data()).base64EncodedString().utf8)
        #expect(UpdateSignature.isValid(emptySig, for: Data(), publicKey: pub))
        let shortPub = Data(repeating: 0, count: 16).base64EncodedString()
        #expect(!UpdateSignature.isValid(emptySig, for: Data(), publicKey: shortPub))
    }
}
