import Foundation
import Testing
@testable import PixelCapCore

// Tuesday 8 December 2026, 9am, with a routine that uses 75% from 2pm.
private let morning = at(2026, 12, 8, 9)

private func remind(_ percent: Int, onAC: Bool = false, reason: Plan.Reason = .busy(fromHour: 14), usual: Int? = 35, routine: Int? = 75,
                    target: Int? = 95, lastSent: Date? = nil, now: Date = morning) -> Reminder? {
    let insight = Insight(plan: Plan(limit: 95, reason: reason), stretches: 20, biggestDrop: 80, weekdays: 20, weekendDays: 8,
                          dayName: "TUESDAY", usual: usual, routine: routine)
    return Reminder.plugIn(insight, battery: BatteryInfo(percent: percent, onAC: onAC, isCharging: onAC), target: target,
                           lastSent: lastSent, now: now, calendar: newYork)
}

@Test func remindsBeforeABusyStretch() {
    #expect(remind(54) == Reminder(title: "Plug in before 2PM", body: "You're at 54%, and you usually use about 75% then."))
    #expect(remind(54, now: at(2026, 12, 8, 14, 5)) == Reminder(title: "Plug in now", body: "You're at 54%, and you usually use about 75% around now."))
    #expect(remind(30, usual: 70, routine: 10)?.body.contains("about 70%") == true)
}

@Test func staysQuietWhenThereIsNoNeed() {
    #expect(remind(54, onAC: true) == nil)
    #expect(remind(54, reason: .enough) == nil)
    #expect(remind(54, reason: .learning(recorded: 3, needed: 10), usual: nil, routine: nil) == nil)
    // OFF has no limit, and leaves everything to macOS.
    #expect(remind(54, target: nil) == nil)
}

@Test func remindsOnlyWhenTheBatteryWontLast() {
    #expect(remind(84) != nil)
    #expect(remind(85) == nil)
    // A nearly full battery is as good as it gets.
    #expect(remind(89, routine: 98, target: 100) != nil)
    #expect(remind(90, routine: 98, target: 100) == nil)
    // Plugging in wouldn't charge past a manual limit.
    #expect(remind(79, target: 80) != nil)
    #expect(remind(80, target: 80) == nil)
    #expect(remind(49, target: 50) != nil)
    #expect(remind(50, target: 50) == nil)
    #expect(remind(9, target: 10) != nil)
    #expect(remind(10, target: 10) == nil)
}

@Test func remindsAtMostOnceInTwelveHours() {
    #expect(remind(54, lastSent: at(2026, 12, 7, 21, 1)) == nil)
    #expect(remind(54, lastSent: at(2026, 12, 7, 21)) != nil)
    // The clock was moved back.
    #expect(remind(54, lastSent: at(2026, 12, 9)) != nil)
}

@Test func remindsFromRealHistory() {
    var days: [String] = [], sessions: [UnpluggedSession] = []
    for ago in 1...28 {
        let day = newYork.startOfDay(for: newYork.date(byAdding: .day, value: -ago, to: morning)!)
        days.append(UsageHistory.dayKey(day, newYork))
        guard newYork.component(.weekday, from: day) == 3 else { continue }
        let start = newYork.date(bySettingHour: 14, minute: 0, second: 0, of: day)!
        sessions.append(UnpluggedSession(start: start, end: start.addingTimeInterval(14400), startPercent: 95, endPercent: 20))
    }
    let history = UsageHistory(sessions: sessions, days: days)
    func reminder(_ now: Date) -> Reminder? {
        let insight = LimitPlanner.explain(history: history, now: now, calendar: newYork)
        return Reminder.plugIn(insight, battery: BatteryInfo(percent: 54, onAC: false, isCharging: false), target: insight.plan.limit,
                               lastSent: nil, now: now, calendar: newYork)
    }
    #expect(reminder(morning)?.title == "Plug in before 2PM")
    #expect(reminder(at(2026, 12, 9, 9)) == nil)
}

@Test func lowBatteryReminderSaysHowLow() {
    #expect(Reminder.low(20).title == "Time to charge")
    #expect(Reminder.low(17).body.hasPrefix("You're at 17%."))
}
