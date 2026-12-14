import Foundation

/// Day or night backdrop, from the Mac's own clock.
public enum Daypart: Sendable {
    case day, night

    static let dayStarts = 7
    static let nightStarts = 19

    public init(at date: Date, calendar: Calendar) {
        self = (Self.dayStarts..<Self.nightStarts).contains(calendar.component(.hour, from: date)) ? .day : .night
    }

    /// When the backdrop next changes.
    public static func nextChange(after date: Date, calendar: Calendar) -> Date? {
        [dayStarts, nightStarts]
            .compactMap { calendar.nextDate(after: date, matching: DateComponents(hour: $0, minute: 0, second: 0), matchingPolicy: .nextTime) }
            .min()
    }
}

/// A finer clock than `Daypart`, at fixed hours: real sunrise times would need
/// the owner's location.
public enum TimeOfDay: Int, CaseIterable, Sendable {
    /// Each case's value is the hour it starts.
    case morning = 7, afternoon = 12, evening = 17, night = 21

    public init(at date: Date, calendar: Calendar) {
        let hour = calendar.component(.hour, from: date)
        self = Self.allCases.last { $0.rawValue <= hour } ?? .night
    }

    public static func nextChange(after date: Date, calendar: Calendar) -> Date? {
        allCases
            .compactMap { calendar.nextDate(after: date, matching: DateComponents(hour: $0.rawValue, minute: 0, second: 0), matchingPolicy: .nextTime) }
            .min()
    }
}

/// The rooftop's time of day, and whether it arrived as the owner would expect
/// (a fade) or has to be caught up with (no fade).
public struct SceneTime: Equatable, Sendable {
    public private(set) var time: TimeOfDay
    public private(set) var fades = false

    /// A change noticed later than this was slept through, not watched.
    static let onTime = 2.0

    public init(at date: Date, calendar: Calendar) {
        time = TimeOfDay(at: date, calendar: calendar)
    }

    /// `due` is when the next change was expected. `catchingUp` is for waking
    /// and for clock and time zone changes: it also ends a fade in progress.
    public mutating func update(at now: Date, calendar: Calendar, due: Date?, catchingUp: Bool) {
        let current = TimeOfDay(at: now, calendar: calendar)
        if catchingUp {
            fades = false
        } else if current != time {
            fades = due.map { (0..<Self.onTime).contains(now.timeIntervalSince($0)) } ?? false
        }
        time = current
    }
}

/// VOLT's pose. It sets the mood and the panel's glow colour; `StatusLabel`
/// remains the precise description of what the battery is doing.
public enum Pose: String, CaseIterable, Sendable {
    case charging, holding, hot, low

    /// Our own choice, not an Apple figure: warm charging normally sits in the
    /// 30s, and lithium cells age noticeably faster from about 40 °C.
    static let hotCelsius = 40.0
    /// Matches the level at which the battery was already drawn red.
    static let lowPercent = 20

    public init(battery: BatteryInfo?, temperature: Double?) {
        if let temperature, temperature >= Self.hotCelsius {
            self = .hot
        } else if let battery, battery.onAC, battery.isCharging, battery.percent < 100 {
            self = .charging
        } else if let battery, !battery.onAC, battery.percent <= Self.lowPercent {
            self = .low
        } else {
            self = .holding
        }
    }
}
