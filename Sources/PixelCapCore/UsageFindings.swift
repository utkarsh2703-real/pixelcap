import Foundation

/// A stretch in the coming week that AUTO would raise the limit for.
public struct HeavyPeriod: Equatable, Sendable {
    /// The hour it usually starts.
    public var start: Date
    /// Battery it usually takes, and the limit that covers it.
    public var need: Int
    public var limit: Int
}

/// What the history says about the owner's habits. Finished stretches only, and
/// anything without enough history behind it is nil or empty.
public struct UsageFindings: Equatable, Sendable {
    public struct Weekday: Equatable, Sendable {
        /// As in `Calendar`: 1 is Sunday.
        public var weekday: Int
        /// Average of the most battery one stretch used each day.
        public var averageDrop: Int
    }

    public struct DayType: Equatable, Sendable {
        /// Median battery used in a day, in points. Can pass 100 with recharging.
        public var typicalUse: Int
        /// Median time the day's biggest stretch began, in minutes after
        /// midnight. Nil unless the Mac was unplugged on at least half the days.
        public var unplugMinute: Int?
    }

    public struct Change: Equatable, Sendable {
        public enum Trend: Sendable { case more, less, steady }
        /// Average battery used in a day: the last three weeks, and the three before.
        public var before: Int
        public var now: Int
        public var trend: Trend {
            abs(now - before) < UsageFindings.notableChange ? .steady : now > before ? .more : .less
        }
    }

    public struct Week: Equatable, Sendable {
        public var start: Date
        public var daysRecorded: Int
        public var stretches: Int
        /// Battery used away from the charger, in points. Can pass 100.
        public var used: Int
        public var biggestDrop: Int
        /// Includes time asleep.
        public var unplugged: TimeInterval
    }

    /// Our own choice: smaller differences aren't worth mentioning.
    static let notableChange = 10
    static let daysForWeekday = 2
    static let changeDays = 21
    static let daysForChange = LimitPlanner.weekdaysNeeded + LimitPlanner.weekendDaysNeeded
    static let weekCount = 5

    /// Busiest first. Only days of the week recorded twice in four weeks and used unplugged.
    public var busiest: [Weekday] = []
    /// Over the last four weeks, once the planner would have enough of them.
    public var weekdays: DayType?
    public var weekendDays: DayType?
    /// Soonest first, over the next seven days.
    public var heavyPeriods: [HeavyPeriod] = []
    public var change: Change?
    /// Newest first, starting with the week in progress. Weeks with nothing
    /// recorded are left out.
    public var weeks: [Week] = []

    public init(history: UsageHistory, now: Date, calendar: Calendar) {
        let recorded = Set(history.days)
        let sessions = Dictionary(grouping: history.sessions) { UsageHistory.dayKey($0.start, calendar) }
        func day(_ date: Date) -> Day? {
            let key = UsageHistory.dayKey(date, calendar)
            return recorded.contains(key) ? Day(date: date, sessions: sessions[key] ?? []) : nil
        }
        // Today isn't over, so it would drag the averages down.
        func days(_ ago: ClosedRange<Int>) -> [Day] {
            ago.compactMap { calendar.date(byAdding: .day, value: -$0, to: now).flatMap(day) }
        }

        let recent = days(1...LimitPlanner.lookBackDays)
        busiest = Dictionary(grouping: recent) { calendar.component(.weekday, from: $0.date) }
            .filter { $0.value.count >= Self.daysForWeekday }
            .map { Weekday(weekday: $0.key, averageDrop: Self.average($0.value.map(\.drop))) }
            .filter { $0.averageDrop > 0 }
            .sorted { ($1.averageDrop, $0.weekday) < ($0.averageDrop, $1.weekday) }
        weekdays = Self.dayType(recent.filter { !calendar.isDateInWeekend($0.date) }, needed: LimitPlanner.weekdaysNeeded, calendar)
        weekendDays = Self.dayType(recent.filter { calendar.isDateInWeekend($0.date) }, needed: LimitPlanner.weekendDaysNeeded, calendar)
        heavyPeriods = LimitPlanner.heavyPeriods(history: history, now: now, calendar: calendar)

        let latest = days(1...Self.changeDays), earlier = days(Self.changeDays + 1...Self.changeDays * 2)
        if min(latest.count, earlier.count) >= Self.daysForChange {
            change = Change(before: Self.average(earlier.map(\.used)), now: Self.average(latest.map(\.used)))
        }

        for ago in 0..<Self.weekCount {
            guard let date = calendar.date(byAdding: .weekOfYear, value: -ago, to: now),
                  let start = calendar.dateInterval(of: .weekOfYear, for: date)?.start
            else { continue }
            let week = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start).flatMap(day) }
            guard !week.isEmpty else { continue }
            weeks.append(Week(start: start, daysRecorded: week.count, stretches: week.map(\.sessions.count).reduce(0, +),
                              used: week.map(\.used).reduce(0, +), biggestDrop: week.map(\.drop).max() ?? 0,
                              unplugged: week.flatMap(\.sessions).map { $0.end.timeIntervalSince($0.start) }.reduce(0, +)))
        }
    }

    private struct Day {
        var date: Date
        var sessions: [UnpluggedSession]
        var biggest: UnpluggedSession? { sessions.max { $0.drop < $1.drop } }
        var drop: Int { biggest?.drop ?? 0 }
        var used: Int { sessions.map(\.drop).reduce(0, +) }
    }

    private static func dayType(_ days: [Day], needed: Int, _ calendar: Calendar) -> DayType? {
        guard days.count >= needed else { return nil }
        // Counted from 4am, so nights either side of midnight stay together.
        let dayStart = 4 * 60
        let starts = days.compactMap(\.biggest).map { session in
            let time = calendar.dateComponents([.hour, .minute], from: session.start)
            return ((time.hour ?? 0) * 60 + (time.minute ?? 0) - dayStart + 1440) % 1440
        }
        return DayType(typicalUse: median(days.map(\.used)),
                       unplugMinute: starts.count * 2 >= days.count ? (median(starts) + dayStart) % 1440 : nil)
    }

    /// The lower middle value, so it's always one that happened.
    private static func median(_ values: [Int]) -> Int { values.sorted()[(values.count - 1) / 2] }
    private static func average(_ values: [Int]) -> Int { Int((Double(values.reduce(0, +)) / Double(values.count)).rounded()) }
}

extension LimitPlanner {
    /// Runs the planner over the next seven days, half a day at a time, and
    /// keeps the parts it would raise the limit for.
    static func heavyPeriods(history: UsageHistory, now: Date, calendar: Calendar) -> [HeavyPeriod] {
        // Today isn't over, so it can't count as a quiet day yet.
        let today = UsageHistory.dayKey(now, calendar)
        let history = UsageHistory(sessions: history.sessions, days: history.days.filter { $0 != today })
        let thisHour = calendar.dateInterval(of: .hour, for: now)?.start ?? now
        // Starting yesterday evening, whose window runs into this morning.
        let windows = (-1...7).flatMap { ahead in
            [6, 18].compactMap { hour in
                calendar.date(byAdding: .day, value: ahead, to: now).flatMap { calendar.date(bySettingHour: hour, minute: 0, second: 0, of: $0) }
            }
        }
        guard let end = calendar.date(byAdding: .day, value: 7, to: thisHour) else { return [] }
        return windows.compactMap { window in
            let insight = explain(history: history, now: window, calendar: calendar)
            guard case let .busy(hour) = insight.plan.reason,
                  let start = calendar.nextDate(after: window.addingTimeInterval(-1), matching: DateComponents(hour: hour, minute: 0, second: 0), matchingPolicy: .nextTime),
                  start >= thisHour, start < end
            else { return nil }
            return HeavyPeriod(start: start, need: max(insight.usual ?? 0, insight.routine ?? 0), limit: insight.plan.limit)
        }
    }
}
