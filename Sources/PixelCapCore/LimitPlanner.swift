import Foundation

public struct Plan: Equatable, Sendable {
    public enum Reason: Equatable, Sendable {
        case learning(recorded: Int, needed: Int)
        case enough
        case busy(fromHour: Int)
    }

    public var limit: Int
    public var reason: Reason

    public init(limit: Int, reason: Reason) {
        self.limit = limit
        self.reason = reason
    }

    public var text: String {
        switch reason {
        case let .learning(recorded, needed): "LEARNING \(recorded)/\(needed) DAYS"
        case .enough: "\(limit)% IS ENOUGH TODAY"
        case let .busy(hour): "\(limit)% - BUSY FROM \(Self.clock(hour))"
        }
    }

    public static func clock(_ hour: Int) -> String {
        "\(hour % 12 == 0 ? 12 : hour % 12)\(hour < 12 ? "AM" : "PM")"
    }
}

/// The working behind a plan, shown on the For the Nerds page.
public struct Insight: Equatable, Sendable {
    public var plan: Plan
    /// Unplugged stretches in the history, and the most battery one of them used.
    public var stretches: Int
    public var biggestDrop: Int?
    /// Recorded days the planner can compare with, by type.
    public var weekdays: Int
    public var weekendDays: Int
    /// The day being planned for, such as "SUNDAY".
    public var dayName: String
    /// Battery needed on most days like this one, and on this day of the week.
    /// Missing while still learning.
    public var usual: Int?
    public var routine: Int?
}

/// Picks a limit from how much battery was used away from the charger at this
/// time on similar days.
public enum LimitPlanner {
    public static let baseLimit = 80
    /// A stretch that uses more than this needs a limit above 80%.
    public static let comfortableDrop = baseLimit - reserve
    public static let reserve = 20
    static let lookBackDays = 28
    static let window: TimeInterval = 12 * 3600
    /// How late the owner can be for a usual stretch before it stops counting.
    static let grace: TimeInterval = 3600
    /// Evenings plan for the next morning, so they count as the next day.
    static let dayTypeShift: TimeInterval = 6 * 3600
    public static let weekdaysNeeded = 10
    public static let weekendDaysNeeded = 4
    static let dayNames = ["SUNDAY", "MONDAY", "TUESDAY", "WEDNESDAY", "THURSDAY", "FRIDAY", "SATURDAY"]

    public static func plan(history: UsageHistory, now: Date, calendar: Calendar, pluggedIn: Bool = false) -> Plan {
        explain(history: history, now: now, calendar: calendar, pluggedIn: pluggedIn).plan
    }

    /// While plugged in, a stretch that usually began up to an hour ago may
    /// still be about to happen, so it keeps counting.
    public static func explain(history: UsageHistory, now: Date, calendar: Calendar, pluggedIn: Bool = false) -> Insight {
        let weekend = isWeekend(now, calendar)
        let needed = weekend ? weekendDaysNeeded : weekdaysNeeded
        let recorded = Set(history.days)

        // Days are compared from this same time of day. An evening belongs to the
        // day it plans for, so that's the day PixelCap must have been running.
        let allWindows = (1...lookBackDays)
            .compactMap { ago in calendar.date(byAdding: .day, value: -ago, to: now).map { (ago: ago, start: $0) } }
            .filter { recorded.contains(UsageHistory.dayKey($0.start.addingTimeInterval(dayTypeShift), calendar)) }
        let windows = allWindows.filter { isWeekend($0.start, calendar) == weekend }
        let others = allWindows.count - windows.count
        var insight = Insight(
            plan: Plan(limit: baseLimit, reason: .learning(recorded: windows.count, needed: needed)),
            stretches: history.sessions.count,
            biggestDrop: history.sessions.map(\.drop).max(),
            weekdays: weekend ? others : windows.count,
            weekendDays: weekend ? windows.count : others,
            dayName: dayNames[calendar.component(.weekday, from: now.addingTimeInterval(dayTypeShift)) - 1])
        guard windows.count >= needed else { return insight }

        // The biggest single stretch in each day's window; recharging between
        // stretches means they don't add up.
        let grace = pluggedIn ? grace : 0
        let days = windows.map { day in
            let stretch = history.sessions
                .filter { $0.start >= day.start.addingTimeInterval(-grace) && $0.start < day.start.addingTimeInterval(window) }
                .max { $0.drop < $1.drop }
            return Day(
                sameWeekday: day.ago % 7 == 0,
                drop: stretch?.drop ?? 0,
                offset: stretch?.start.timeIntervalSince(day.start) ?? 0,
                hour: calendar.component(.hour, from: stretch?.start ?? day.start))
        }

        // Most days' need, or this weekday's own routine if that asks for more.
        let drops = days.map(\.drop).sorted()
        let usual = drops[Int((Double(drops.count) * 0.75).rounded(.up)) - 1]
        let sameWeekday = days.filter(\.sameWeekday)
        // Second highest: it has to have happened at least twice.
        let routine = sameWeekday.map(\.drop).sorted(by: >).dropFirst().first ?? 0
        insight.usual = usual
        insight.routine = routine
        let need = max(usual, routine)
        let limit = min(100, max(baseLimit, (need + reserve + 4) / 5 * 5))
        insight.plan = Plan(limit: limit, reason: .enough)
        guard limit > baseLimit else { return insight }

        // The hour on the clock that day, so a clock change tonight can't shift it.
        let busy = (routine > usual ? sameWeekday : days).filter { $0.drop >= need }.sorted { $0.offset < $1.offset }
        insight.plan.reason = .busy(fromHour: busy[(busy.count - 1) / 2].hour)
        return insight
    }

    private struct Day {
        var sameWeekday: Bool
        var drop: Int
        var offset: TimeInterval
        var hour: Int
    }

    static func isWeekend(_ date: Date, _ calendar: Calendar) -> Bool {
        calendar.isDateInWeekend(date.addingTimeInterval(dayTypeShift))
    }
}
