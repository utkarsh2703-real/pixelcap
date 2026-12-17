import Foundation

/// One stretch of running on battery.
public struct UnpluggedSession: Codable, Equatable, Sendable {
    public var start: Date
    public var end: Date
    public var startPercent: Int
    public var endPercent: Int

    public init(start: Date, end: Date, startPercent: Int, endPercent: Int) {
        self.start = start
        self.end = end
        self.startPercent = startPercent
        self.endPercent = endPercent
    }

    public var drop: Int { max(0, startPercent - endPercent) }
}

public struct UsageHistory: Codable, Equatable, Sendable {
    public static let currentVersion = 1
    static let keepDays = 56
    /// Past this gap between samples we can't tell whether the Mac was charged.
    static let maxGap: TimeInterval = 12 * 3600
    /// Samples arrive every minute, so a longer gap means sleep or not running.
    static let continuousGap: TimeInterval = 5 * 60
    /// A resting battery can read slightly higher without being charged.
    static let rebound = 2

    public var version = UsageHistory.currentVersion
    public private(set) var sessions: [UnpluggedSession] = []
    /// Calendar days ("2026-12-12") on which the app was running.
    public private(set) var days: [String] = []
    /// The stretch in progress; its `end` is the last sample seen.
    public private(set) var open: UnpluggedSession?

    public init() {}

    public init(sessions: [UnpluggedSession], days: [String]) {
        self.sessions = sessions
        self.days = days
    }

    public mutating func record(percent: Int, onAC: Bool, at now: Date, calendar: Calendar) {
        let today = Self.dayKey(now, calendar)
        if !days.contains(today) {
            days.append(today)
            prune(now: now, calendar: calendar)
        }

        if var session = open {
            let gap = now.timeIntervalSince(session.end)
            let charged = percent > session.endPercent + Self.rebound
            if onAC {
                if gap >= 0, gap <= Self.continuousGap { session.end = now }
                close(session)
            } else if gap < 0 || gap > Self.maxGap || charged {
                close(session)
            } else {
                session.end = now
                session.endPercent = percent
                open = session
            }
        }
        if !onAC, open == nil {
            open = UnpluggedSession(start: now, end: now, startPercent: percent, endPercent: percent)
        }
    }

    private mutating func close(_ session: UnpluggedSession) {
        if session.drop > 0 { sessions.append(session) }
        open = nil
    }

    private mutating func prune(now: Date, calendar: Calendar) {
        let cutoff = now.addingTimeInterval(-Double(Self.keepDays) * 86400)
        let cutoffKey = Self.dayKey(cutoff, calendar)
        sessions.removeAll { $0.end < cutoff }
        days.removeAll { $0 < cutoffKey }
    }

    static func dayKey(_ date: Date, _ calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static let maxSessionDuration: TimeInterval = 14 * 86400
    static let maxSessions = 5000
    static let maxDays = 120

    private static func isValid(_ session: UnpluggedSession) -> Bool {
        (0...100).contains(session.startPercent)
            && (0...100).contains(session.endPercent)
            && session.end >= session.start
            && session.end.timeIntervalSince(session.start) <= maxSessionDuration
    }

    public static func load(from data: Data?) -> UsageHistory {
        guard let data,
              var decoded = try? JSONDecoder().decode(UsageHistory.self, from: data),
              decoded.version == currentVersion,
              decoded.sessions.count <= maxSessions,
              decoded.days.count <= maxDays
        else { return UsageHistory() }
        decoded.sessions.removeAll { !isValid($0) }
        if let open = decoded.open, !isValid(open) { decoded.open = nil }
        return decoded
    }
}

/// The last four weeks of history, shaped for the graphs. Finished stretches only.
public struct UsageCharts: Equatable, Sendable {
    public struct Day: Equatable, Sendable {
        /// Such as "TUE 9".
        public var label: String
        /// The most battery one stretch used that day; nil if PixelCap wasn't running.
        public var drop: Int?
    }

    static let dayCount = 28

    /// Oldest first, ending today.
    public var days: [Day] = []
    /// Average of `drop` for each day of the week, Monday first.
    public var weekdays: [Int?] = []
    /// For each hour, the percentage of recorded days with unplugged time in it.
    public var hours: [Int] = []

    public init(history: UsageHistory, now: Date, calendar: Calendar) {
        let recorded = Set(history.days)
        // Only the days shown, so a damaged file can't keep this busy for long.
        let today = calendar.startOfDay(for: now)
        let first = calendar.date(byAdding: .day, value: 1 - Self.dayCount, to: today) ?? today
        let last = calendar.date(byAdding: .day, value: 1, to: today) ?? now
        var drops: [String: Int] = [:]
        var unplugged: [String: Set<Int>] = [:]
        for session in history.sessions {
            drops[UsageHistory.dayKey(session.start, calendar), default: 0].raise(to: session.drop)
            var time = max(session.start, first)
            while time < min(session.end, last) {
                unplugged[UsageHistory.dayKey(time, calendar), default: []].insert(calendar.component(.hour, from: time))
                guard let hour = calendar.dateInterval(of: .hour, for: time) else { break }
                time = hour.end
            }
        }

        var byWeekday = [[Int]](repeating: [], count: 7)
        var hourCounts = [Int](repeating: 0, count: 24)
        var recordedCount = 0
        for ago in (0..<Self.dayCount).reversed() {
            guard let date = calendar.date(byAdding: .day, value: -ago, to: now) else { continue }
            let key = UsageHistory.dayKey(date, calendar)
            let weekday = calendar.component(.weekday, from: date)
            let drop = recorded.contains(key) ? drops[key] ?? 0 : nil
            days.append(Day(label: "\(LimitPlanner.dayNames[weekday - 1].prefix(3)) \(calendar.component(.day, from: date))", drop: drop))
            guard let drop else { continue }
            recordedCount += 1
            byWeekday[(weekday + 5) % 7].append(drop)
            for hour in unplugged[key] ?? [] { hourCounts[hour] += 1 }
        }
        weekdays = byWeekday.map { $0.isEmpty ? nil : $0.reduce(0, +) / $0.count }
        hours = hourCounts.map { recordedCount == 0 ? 0 : $0 * 100 / recordedCount }
    }
}

private extension Int {
    mutating func raise(to other: Int) { self = Swift.max(self, other) }
}
