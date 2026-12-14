import Foundation
import Testing
@testable import PixelCapCore

// Monday 14 December 2026.
private let monday = at(2026, 12, 14, 10)

/// One recorded day for each of the `count` days before `end`, with stretches of two hours.
private func history(before end: Date = monday, count: Int, calendar: Calendar = newYork, _ stretches: (Date) -> [(hour: Int, drop: Int)]) -> UsageHistory {
    var days: [String] = [], sessions: [UnpluggedSession] = []
    for ago in (1...count).reversed() {
        let day = calendar.startOfDay(for: calendar.date(byAdding: .day, value: -ago, to: end)!)
        days.append(UsageHistory.dayKey(day, calendar))
        for stretch in stretches(day) {
            let start = calendar.date(bySettingHour: stretch.hour, minute: 30, second: 0, of: day)!
            sessions.append(UnpluggedSession(start: start, end: start.addingTimeInterval(7200), startPercent: 100, endPercent: 100 - stretch.drop))
        }
    }
    return UsageHistory(sessions: sessions, days: days)
}

private func findings(_ history: UsageHistory, _ now: Date = monday, _ calendar: Calendar = newYork) -> UsageFindings {
    UsageFindings(history: history, now: now, calendar: calendar)
}

private func weekday(_ date: Date) -> Int { newYork.component(.weekday, from: date) }
private func ago(_ date: Date) -> Int { newYork.dateComponents([.day], from: date, to: newYork.startOfDay(for: monday)).day! }

@Suite struct UsageFindingsTests {
    @Test func nothingRecorded() {
        let empty = findings(UsageHistory())
        #expect(empty.busiest.isEmpty && empty.heavyPeriods.isEmpty && empty.weeks.isEmpty)
        #expect(empty.weekdays == nil && empty.weekendDays == nil && empty.change == nil)
    }

    @Test func ranksBusyWeekdays() {
        let h = history(count: 28) { [2: [(9, 60)], 4: [(9, 80), (13, 30)], 6: [(9, 60)]][weekday($0)] ?? [] }
        #expect(findings(h).busiest == [.init(weekday: 4, averageDrop: 80), .init(weekday: 2, averageDrop: 60), .init(weekday: 6, averageDrop: 60)])
        // One Wednesday isn't a pattern.
        #expect(findings(history(count: 7) { _ in [(9, 50)] }).busiest.isEmpty)
    }

    @Test func typicalDayNeedsAsManyDaysAsThePlanner() {
        // 13 days back holds 9 weekdays; 14 holds 10. Both hold 4 weekend days.
        #expect(findings(history(count: 13) { _ in [(9, 50)] }).weekdays == nil)
        #expect(findings(history(count: 14) { _ in [(9, 50)] }).weekdays == .init(typicalUse: 50, unplugMinute: 9 * 60 + 30))
        #expect(findings(history(count: 7) { _ in [(9, 50)] }).weekendDays == nil)
        #expect(findings(history(count: 14) { _ in [(9, 50)] }).weekendDays?.typicalUse == 50)
    }

    @Test func typicalUseAddsStretchesAndTimesTheBiggest() {
        let h = history(count: 28) { newYork.isDateInWeekend($0) ? [] : [(8, 5), (13, 60), (18, 45)] }
        #expect(findings(h).weekdays == .init(typicalUse: 110, unplugMinute: 13 * 60 + 30))
        // Never unplugged at weekends: a real zero, but no time to report.
        #expect(findings(h).weekendDays == .init(typicalUse: 0, unplugMinute: nil))
    }

    @Test func unplugTimeNeedsHalfTheDays() {
        func minute(_ every: Int) -> Int? {
            findings(history(count: 28) { ago($0) % every == 0 ? [(9, 50)] : [] }).weekdays?.unplugMinute
        }
        #expect(minute(2) != nil)
        #expect(minute(3) == nil)
    }

    @Test func lateNightsDontAverageToNoon() {
        // Half start at 11.30pm and half at 12.30am: the answer is one of those.
        let h = history(count: 28) { [(ago($0) % 2 == 0 ? 23 : 0, 40)] }
        let minute = findings(h).weekdays?.unplugMinute
        #expect(minute == 23 * 60 + 30 || minute == 30)
    }

    @Test func todayIsLeftOutOfAverages() {
        var h = history(count: 28) { _ in [(9, 50)] }
        let before = findings(h)
        h = UsageHistory(sessions: h.sessions + [UnpluggedSession(start: at(2026, 12, 14, 8), end: at(2026, 12, 14, 9), startPercent: 100, endPercent: 1)], days: h.days + ["2026-12-14"])
        let after = findings(h)
        #expect(after.busiest == before.busiest && after.weekdays == before.weekdays && after.change == before.change)
        #expect(after.heavyPeriods == before.heavyPeriods)
        // The week in progress does include it.
        #expect(after.weeks.first?.used == (before.weeks.first?.used ?? 0) + 99)
    }

    @Test func changeComparesThreeWeeks() {
        func change(_ old: Int, _ new: Int, count: Int = 42) -> UsageFindings.Change? {
            findings(history(count: count) { [(9, ago($0) <= 21 ? new : old)] }).change
        }
        #expect(change(30, 60) == .init(before: 30, now: 60))
        #expect(change(30, 60)?.trend == .more)
        #expect(change(60, 30)?.trend == .less)
        #expect(change(30, 39)?.trend == .steady)
        #expect(change(30, 40)?.trend == .more)
        #expect(change(40, 30)?.trend == .less)
        // 14 recorded days are needed on each side.
        #expect(change(30, 60, count: 34) == nil)
        #expect(change(30, 60, count: 35) != nil)
    }

    @Test func weeklySummaries() {
        let h = history(count: 20) { newYork.isDateInWeekend($0) ? [] : [(9, 40), (14, 20)] }
        let weeks = findings(h, at(2026, 12, 16, 10)).weeks
        // Sunday-first weeks: 13 Dec (in progress), 6 Dec, 29 Nov and 22 Nov.
        #expect(weeks.map(\.start) == [at(2026, 12, 13), at(2026, 12, 6), at(2026, 11, 29), at(2026, 11, 22)])
        #expect(weeks[1] == .init(start: at(2026, 12, 6), daysRecorded: 7, stretches: 10, used: 300, biggestDrop: 40, unplugged: 10 * 7200))
        #expect(weeks[0].daysRecorded == 1 && weeks[0].used == 0)
        #expect(weeks.map(\.used).reduce(0, +) == h.sessions.map(\.drop).reduce(0, +))
    }

    @Test func weeksFollowTheOwnersCalendar() {
        var mondayFirst = newYork
        mondayFirst.firstWeekday = 2
        let h = history(count: 10) { _ in [(9, 10)] }
        #expect(findings(h, monday, mondayFirst).weeks.map(\.start) == [at(2026, 12, 7), at(2026, 11, 30)])
    }

    @Test func weeksSkipGapsAndStopAtFive() {
        #expect(findings(history(count: 56) { _ in [(9, 10)] }).weeks.count == 5)
        let gap = history(count: 28) { (8...14).contains(ago($0)) ? [] : [(9, 10)] }
        let kept = UsageHistory(sessions: gap.sessions, days: gap.days.filter { !("2026-11-29"..."2026-12-05" ~= $0) })
        #expect(!findings(kept).weeks.contains { $0.start == at(2026, 11, 29) })
    }

    // MARK: Heavy periods

    @Test func findsTheWeeksHeavyPeriods() {
        let h = history(count: 28) { [3: [(14, 75)], 7: [(10, 65)]][weekday($0)] ?? [(9, 20)] }
        // Tuesday at 2pm. Half of weekend days are heavy, so Sunday counts too.
        #expect(findings(h).heavyPeriods == [
            HeavyPeriod(start: at(2026, 12, 15, 14), need: 75, limit: 95),
            HeavyPeriod(start: at(2026, 12, 19, 10), need: 65, limit: 85),
            HeavyPeriod(start: at(2026, 12, 20, 10), need: 65, limit: 85),
        ])
        // Two weekdays in five are enough for AUTO to expect it on any of them.
        let often = history(count: 28) { [3, 5].contains(weekday($0)) ? [(14, 75)] : [(9, 20)] }
        #expect(findings(often).heavyPeriods.count == 5)
    }

    @Test func heavyPeriodsAgreeWithThePlanner() {
        let h = history(count: 28) { [3, 5].contains(weekday($0)) ? [(14, 75)] : weekday($0) == 7 ? [(20, 85)] : [(9, 20)] }
        let periods = findings(h).heavyPeriods
        #expect(!periods.isEmpty)
        for period in periods {
            // What AUTO will say once that stretch is an hour away.
            let plan = LimitPlanner.plan(history: h, now: period.start.addingTimeInterval(-3600), calendar: newYork)
            #expect(plan.limit == period.limit, "\(period)")
            #expect(plan.reason == .busy(fromHour: newYork.component(.hour, from: period.start)), "\(period)")
        }
    }

    @Test func lightOrNewOwnersHaveNoHeavyPeriods() {
        #expect(findings(history(count: 28) { _ in [(9, 60)] }).heavyPeriods.isEmpty)
        #expect(!findings(history(count: 28) { _ in [(9, 61)] }).heavyPeriods.isEmpty)
        #expect(findings(history(count: 5) { _ in [(9, 90)] }).heavyPeriods.isEmpty)
    }

    @Test func heavyPeriodsStayInTheNextSevenDays() {
        let h = history(count: 28) { _ in [(2, 70), (10, 70), (20, 70)] }
        for hour in 0..<24 {
            let now = at(2026, 12, 14, hour, 45)
            let starts = findings(h, now).heavyPeriods.map(\.start)
            #expect(starts == starts.sorted() && Set(starts).count == starts.count)
            #expect(starts.allSatisfy { $0 >= at(2026, 12, 14, hour) && $0 < at(2026, 12, 21, hour) })
            // A day and a night window each, seven times over.
            #expect((13...15).contains(starts.count), "at \(hour): \(starts.count)")
        }
    }

    @Test func clockChangesKeepTheHour() {
        // Clocks go forward on 14 March 2027.
        let now = at(2027, 3, 12, 10)
        let periods = findings(history(before: now, count: 28) { _ in [(14, 75)] }, now).heavyPeriods
        #expect(periods.count == 7)
        #expect(periods.allSatisfy { newYork.component(.hour, from: $0.start) == 14 })
    }

    @Test func randomHistoriesAreSafeAndQuick() {
        var random = SeededRandom(seed: 7)
        for _ in 0..<15 {
            let h = history(count: Int.random(in: 1...56, using: &random)) { _ in
                (0..<Int.random(in: 0...8, using: &random)).map { _ in (Int.random(in: 0...23, using: &random), Int.random(in: 0...100, using: &random)) }
            }
            let found = findings(h)
            #expect(found.heavyPeriods.allSatisfy { Settings.validLimits.contains($0.limit) && $0.limit > 80 && $0.need > 60 })
            #expect(found.busiest.allSatisfy { (1...7).contains($0.weekday) && (1...100).contains($0.averageDrop) })
            #expect([found.weekdays, found.weekendDays].compactMap { $0?.unplugMinute }.allSatisfy { (0..<1440).contains($0) })
        }
    }
}

private struct SeededRandom: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state ^ (state >> 29)
    }
}

@Suite struct LearningProgressTests {
    private func progress(_ count: Int, drop: Int = 20) -> LearningProgress {
        let h = history(count: count) { _ in [(14, drop)] }
        return LearningProgress(LimitPlanner.explain(history: h, now: monday, calendar: newYork), heavyPeriods: findings(h).heavyPeriods)
    }

    @Test func matchesThePlanner() {
        for count in 1...28 {
            let h = history(count: count) { _ in [(14, 20)] }
            let plan = LimitPlanner.plan(history: h, now: monday, calendar: newYork), learning = progress(count)
            if case let .learning(recorded, needed) = plan.reason {
                #expect(learning.weekdays == .init(recorded: recorded, needed: needed) && !learning.weekdays.isReady)
            } else {
                #expect(learning.weekdays.isReady)
            }
        }
        #expect(progress(28).weekdays == .init(recorded: 20, needed: 10))
        #expect(progress(28).weekendDays == .init(recorded: 8, needed: 4))
    }

    @Test func milestonesInOrder() {
        // Counting back from a Monday: the weekend comes first.
        #expect(progress(1).milestones == [])
        #expect(progress(2).milestones == [.weekendHalfway])
        #expect(progress(7).milestones == [.weekdaysHalfway, .weekendHalfway])
        #expect(progress(9).milestones == [.weekdaysHalfway, .weekendHalfway, .weekendReady])
        #expect(progress(14).milestones == [.weekdaysHalfway, .weekdaysReady, .weekendHalfway, .weekendReady])
        #expect(progress(14, drop: 75).milestones.last == .routineFound)
    }

    @Test func routineMeansTheLimitWillRise() {
        #expect(!progress(28, drop: 60).hasRoutine)
        #expect(progress(28, drop: 61).hasRoutine)
        #expect(!progress(6, drop: 90).hasRoutine)
    }
}
