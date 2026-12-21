import Foundation
import Testing
@testable import PixelCapCore

@Test func defaultsAreAutoAt80() {
    #expect(Settings.defaults.mode == .auto)
    #expect(Settings.defaults.manualLimit == 80)
    #expect(Settings.defaults.topUp == nil)
    #expect(Settings.defaults.savedOptimizedCharging == nil)
}

@Test(arguments: [10, 15, 50, 75, 80, 85, 90, 95, 100]) func acceptsValidLimits(limit: Int) throws {
    var s = Settings.defaults
    try s.setManualLimit(limit)
    #expect(s.manualLimit == limit)
    #expect(try Settings(manualLimit: limit).manualLimit == limit)
}

@Test(arguments: [-5, 0, 5, 12, 79, 82, 101, 105]) func rejectsInvalidLimits(limit: Int) {
    var s = Settings.defaults
    #expect(throws: Settings.Invalid.limit(limit)) { try s.setManualLimit(limit) }
    #expect(throws: Settings.Invalid.limit(limit)) { try Settings(manualLimit: limit) }
    #expect(s.manualLimit == 80)
}

@Test func settingsRoundTrip() throws {
    let s = try Settings(mode: .manual, manualLimit: 95, topUp: TopUp(sawCharging: true), savedOptimizedCharging: true)
    #expect(Settings.load(from: try JSONEncoder().encode(s)) == s)
    let low = try Settings(mode: .manual, manualLimit: 50, savedOptimizedCharging: false)
    #expect(Settings.load(from: try JSONEncoder().encode(low)) == low)
}

@Test func badSettingsFallBackToDefaults() {
    #expect(Settings.load(from: nil) == .defaults)
    #expect(Settings.load(from: Data("nope".utf8)) == .defaults)
    #expect(Settings.load(from: Data(#"{"version":1,"mode":"manual","manualLimit":42}"#.utf8)) == .defaults)
    #expect(Settings.load(from: Data(#"{"version":9,"mode":"manual","manualLimit":90}"#.utf8)) == .defaults)
}

@Test func settingsFromBeforeRemindersStillLoad() throws {
    let old = Settings.load(from: Data(#"{"version":1,"mode":"manual","manualLimit":90,"savedOptimizedCharging":true}"#.utf8))
    #expect(old.mode == .manual && old.manualLimit == 90 && old.savedOptimizedCharging == true)
    #expect(old.reminders == nil && old.lastPlugInReminder == nil)
}
