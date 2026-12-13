public enum StatusLabel: String, Sendable {
    case onBattery = "ON BATTERY"
    case full = "FULL"
    case charging = "CHARGING"
    case holding = "HOLDING"
    case pluggedIn = "PLUGGED IN"

    /// `limit` is the cap in force, or `nil` when there is none.
    public init(battery: BatteryInfo, limit: Int?) {
        if !battery.onAC {
            self = .onBattery
        } else if battery.percent >= 100 {
            self = .full
        } else if battery.isCharging {
            self = .charging
        } else if let limit, limit < 100, battery.percent >= limit - 1 {
            self = .holding
        } else {
            self = .pluggedIn
        }
    }
}
