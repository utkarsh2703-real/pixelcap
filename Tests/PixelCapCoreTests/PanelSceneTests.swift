import Foundation
import Testing
@testable import PixelCapCore

@Test func backdropFollowsTheClock() {
    func part(_ h: Int, _ m: Int) -> Daypart { Daypart(at: at(2026, 12, 13, h, m), calendar: newYork) }
    #expect(part(6, 59) == .night)
    #expect(part(7, 0) == .day)
    #expect(part(18, 59) == .day)
    #expect(part(19, 0) == .night)
    #expect(part(0, 0) == .night)
}

@Test func backdropUsesLocalTime() {
    var tokyo = newYork
    tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!
    let noonInNewYork = at(2026, 12, 13, 12)
    #expect(Daypart(at: noonInNewYork, calendar: newYork) == .day)
    #expect(Daypart(at: noonInNewYork, calendar: tokyo) == .night)
}

@Test func nextBackdropChange() {
    func next(_ date: Date) -> Date? { Daypart.nextChange(after: date, calendar: newYork) }
    #expect(next(at(2026, 12, 13, 6, 59)) == at(2026, 12, 13, 7))
    #expect(next(at(2026, 12, 13, 7)) == at(2026, 12, 13, 19))
    #expect(next(at(2026, 12, 13, 19)) == at(2026, 12, 14, 7))
    // Clocks go forward overnight on 14 March 2027.
    #expect(next(at(2027, 3, 13, 22)) == at(2027, 3, 14, 7))
}

@Test func poses() {
    func pose(_ percent: Int, ac: Bool, charging: Bool = false, _ temperature: Double? = 31) -> Pose {
        Pose(battery: BatteryInfo(percent: percent, onAC: ac, isCharging: charging), temperature: temperature)
    }
    #expect(pose(80, ac: true) == .holding)
    #expect(pose(60, ac: true, charging: true) == .charging)
    #expect(pose(100, ac: true, charging: true) == .holding)
    #expect(pose(21, ac: false) == .holding)
    #expect(pose(20, ac: false) == .low)
    #expect(pose(10, ac: true, charging: true) == .charging)
    #expect(pose(10, ac: true) == .holding)
    #expect(pose(60, ac: true, charging: true, 39.9) == .charging)
    #expect(pose(60, ac: true, charging: true, 40) == .hot)
    #expect(pose(10, ac: false, nil) == .low)
    #expect(Pose(battery: nil, temperature: nil) == .holding)
}
