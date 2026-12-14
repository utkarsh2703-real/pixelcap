import Foundation

/// A notification worth interrupting the owner for.
public struct Reminder: Equatable, Sendable {
    public var title: String
    public var body: String

    /// Battery to have left after the usual use; any less earns a reminder.
    static let margin = 10
    /// Close enough to full that plugging in isn't worth a reminder.
    static let plenty = 90
    static let quietPeriod: TimeInterval = 12 * 3600

    public static let toppedUp = Reminder(title: "Topped up", body: "You're at 100%. Unplug whenever you like.")

    /// The battery has just become low, as `VoltEvent.batteryLow` judges it.
    public static func low(_ percent: Int) -> Reminder {
        Reminder(title: "Time to charge", body: "You're at \(percent)%. Plugging in now is easier on your battery than running it down.")
    }

    /// Asks for the charger when a busy stretch is coming that the battery
    /// won't cover. `target` is the limit in force, or nil when there's none.
    public static func plugIn(_ insight: Insight, battery: BatteryInfo, target: Int?, lastSent: Date?, now: Date, calendar: Calendar) -> Reminder? {
        guard case let .busy(hour) = insight.plan.reason, !battery.onAC, let target, battery.percent < target else { return nil }
        let need = max(insight.usual ?? 0, insight.routine ?? 0)
        guard battery.percent < min(need + margin, plenty) else { return nil }
        // A time in the future means the clock was moved back, so ignore it.
        if let lastSent, lastSent <= now, now.timeIntervalSince(lastSent) < quietPeriod { return nil }
        let soon = calendar.component(.hour, from: now) == hour
        return Reminder(title: soon ? "Plug in now" : "Plug in before \(Plan.clock(hour))",
                        body: "You're at \(battery.percent)%, and you usually use about \(need)% \(soon ? "around now" : "then").")
    }
}
