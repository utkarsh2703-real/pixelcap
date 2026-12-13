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

    static func clock(_ hour: Int) -> String {
        "\(hour % 12 == 0 ? 12 : hour % 12)\(hour < 12 ? "AM" : "PM")"
    }
}

/// Picks a limit from how much battery was used away from the charger at this
/// time on similar days.
public enum LimitPlanner {
    static let baseLimit = 80
    static let reserve = 20
    static let lookBackDays = 28
    static let window: TimeInterval = 12 * 3600
    /// Evenings plan for the next morning, so they count as the next day.
    static let dayTypeShift: TimeInterval = 6 * 3600
    static let weekdaysNeeded = 10
    static let weekendDaysNeeded = 4

    public static func plan(history: UsageHistory, now: Date, calendar: Calendar) -> Plan {
        let weekend = isWeekend(now, calendar)
        let needed = weekend ? weekendDaysNeeded : weekdaysNeeded
        let recorded = Set(history.days)

        let windows = (1...lookBackDays)
            .compactMap { calendar.date(byAdding: .day, value: -$0, to: now) }
            .filter { isWeekend($0, calendar) == weekend && recorded.contains(UsageHistory.dayKey($0, calendar)) }
        guard windows.count >= needed else {
            return Plan(limit: baseLimit, reason: .learning(recorded: windows.count, needed: needed))
        }

        // The biggest single stretch in each day's window; recharging between
        // stretches means they don't add up.
        let biggest = windows.map { start in
            history.sessions
                .filter { $0.start >= start && $0.start < start.addingTimeInterval(window) }
                .max { $0.drop < $1.drop }
                .map { (drop: $0.drop, offset: $0.start.timeIntervalSince(start)) } ?? (drop: 0, offset: 0)
        }
        let drops = biggest.map(\.drop).sorted()
        let typical = drops[Int((Double(drops.count) * 0.75).rounded(.up)) - 1]
        let limit = min(100, max(baseLimit, (typical + reserve + 4) / 5 * 5))
        guard limit > baseLimit else { return Plan(limit: limit, reason: .enough) }

        let offsets = biggest.filter { $0.drop >= typical }.map(\.offset).sorted()
        let start = now.addingTimeInterval(offsets[(offsets.count - 1) / 2])
        return Plan(limit: limit, reason: .busy(fromHour: calendar.component(.hour, from: start)))
    }

    static func isWeekend(_ date: Date, _ calendar: Calendar) -> Bool {
        calendar.isDateInWeekend(date.addingTimeInterval(dayTypeShift))
    }
}
