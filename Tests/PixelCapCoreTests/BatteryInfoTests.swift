import Foundation
import Testing
@testable import PixelCapCore

private var fixture: [String: Any] { [
    "Type": "InternalBattery", "Current Capacity": 89, "Max Capacity": 100,
    "Power Source State": "AC Power", "Is Charging": true,
] }

@Test func parsesPowerSource() {
    #expect(BatteryInfo(powerSource: fixture) == BatteryInfo(percent: 89, onAC: true, isCharging: true))
    let battery = fixture.merging(["Power Source State": "Battery Power", "Is Charging": false]) { $1 }
    #expect(BatteryInfo(powerSource: battery) == BatteryInfo(percent: 89, onAC: false, isCharging: false))
}

@Test(arguments: ["Type", "Current Capacity", "Max Capacity", "Power Source State"])
func rejectsMissingKeys(key: String) {
    #expect(BatteryInfo(powerSource: fixture.filter { $0.key != key }) == nil)
}

@Test func handlesOddValues() {
    #expect(BatteryInfo(powerSource: fixture.merging(["Max Capacity": 0]) { $1 }) == nil)
    #expect(BatteryInfo(powerSource: fixture.merging(["Type": "UPS"]) { $1 }) == nil)
    #expect(BatteryInfo(powerSource: fixture.merging(["Current Capacity": 140]) { $1 })?.percent == 100)
    #expect(BatteryInfo(powerSource: fixture.filter { $0.key != "Is Charging" })?.isCharging == false)
}

@Test func parsesHealth() {
    func parse(_ s: String) -> Int? { BatteryHealth.parse(Data(s.utf8)) }
    #expect(parse(#"{"SPPowerDataType":[{"_name":"x"},{"sppower_battery_health_info":{"sppower_battery_health_maximum_capacity":"89%"}}]}"#) == 89)
    #expect(parse(#"{"SPPowerDataType":[{"sppower_battery_health_info":{}}]}"#) == nil)
    #expect(parse(#"{"SPPowerDataType":[{"sppower_battery_health_info":{"sppower_battery_health_maximum_capacity":"900%"}}]}"#) == nil)
    #expect(parse("[]") == nil)
    #expect(parse("") == nil)
}
