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
            let charged = percent > session.endPercent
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

    public static func load(from data: Data?) -> UsageHistory {
        guard let data,
              let decoded = try? JSONDecoder().decode(UsageHistory.self, from: data),
              decoded.version == currentVersion
        else { return UsageHistory() }
        return decoded
    }
}
