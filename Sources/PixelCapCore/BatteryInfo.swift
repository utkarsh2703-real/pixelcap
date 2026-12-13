import Foundation

public struct BatteryInfo: Equatable, Sendable {
    public var percent: Int
    public var onAC: Bool
    public var isCharging: Bool

    public init(percent: Int, onAC: Bool, isCharging: Bool) {
        self.percent = percent
        self.onAC = onAC
        self.isCharging = isCharging
    }

    /// Parses an IOPowerSources description. Keys are the `kIOPS…` values.
    public init?(powerSource: [String: Any]) {
        guard powerSource["Type"] as? String == "InternalBattery",
              let current = powerSource["Current Capacity"] as? Int,
              let maximum = powerSource["Max Capacity"] as? Int, maximum > 0,
              let state = powerSource["Power Source State"] as? String
        else { return nil }
        percent = min(100, max(0, Int((Double(current) / Double(maximum) * 100).rounded())))
        onAC = state == "AC Power"
        isCharging = powerSource["Is Charging"] as? Bool ?? false
    }
}

public enum BatteryHealth {
    /// Maximum Capacity from `system_profiler SPPowerDataType -json`.
    public static func parse(_ data: Data) -> Int? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = root["SPPowerDataType"] as? [[String: Any]]
        else { return nil }
        for item in items {
            if let health = item["sppower_battery_health_info"] as? [String: Any],
               let text = health["sppower_battery_health_maximum_capacity"] as? String,
               let value = Int(text.filter(\.isNumber)), (1...100).contains(value) {
                return value
            }
        }
        return nil
    }
}
