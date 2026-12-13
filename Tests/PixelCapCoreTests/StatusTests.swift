import Testing
@testable import PixelCapCore

private func status(_ percent: Int, ac: Bool = true, charging: Bool = false, limit: Int? = 80) -> StatusLabel {
    StatusLabel(battery: BatteryInfo(percent: percent, onAC: ac, isCharging: charging), limit: limit)
}

@Test func labels() {
    #expect(status(100, ac: false) == .onBattery)
    #expect(status(100, charging: true) == .full)
    #expect(status(60, charging: true) == .charging)
    #expect(status(80) == .holding)
    #expect(status(79) == .holding)
    #expect(status(78) == .pluggedIn)
    #expect(status(85) == .holding)
    #expect(status(90, limit: nil) == .pluggedIn)
    #expect(status(99, limit: 100) == .pluggedIn)
}

@Test(arguments: [(0, 0), (1, 1), (24, 1), (25, 1), (26, 2), (50, 2), (75, 3), (99, 4), (100, 4)])
func iconBars(percent: Int, bars: Int) {
    #expect(MenuBarIconModel(percent: percent, status: .onBattery).bars == bars)
}

@Test func iconBadges() {
    #expect(MenuBarIconModel(percent: 50, status: .charging).badge == .bolt)
    #expect(MenuBarIconModel(percent: 80, status: .holding).badge == .lock)
    for s in [StatusLabel.onBattery, .full, .pluggedIn] {
        #expect(MenuBarIconModel(percent: 50, status: s).badge == .none)
    }
}
