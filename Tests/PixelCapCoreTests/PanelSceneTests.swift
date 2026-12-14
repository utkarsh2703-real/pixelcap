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

@Test(arguments: [(0, TimeOfDay.night), (6, .night), (7, .morning), (11, .morning), (12, .afternoon), (16, .afternoon), (17, .evening), (20, .evening), (21, .night), (23, .night)])
func timeOfDay(hour: Int, expected: TimeOfDay) {
    #expect(TimeOfDay(at: at(2026, 12, 14, hour, hour == 0 ? 0 : 59), calendar: newYork) == expected)
    #expect(TimeOfDay(at: at(2026, 12, 14, hour), calendar: newYork) == expected)
}

@Test func nextTimeOfDay() {
    func next(_ date: Date) -> Date? { TimeOfDay.nextChange(after: date, calendar: newYork) }
    #expect(next(at(2026, 12, 14, 6, 59)) == at(2026, 12, 14, 7))
    #expect(next(at(2026, 12, 14, 7)) == at(2026, 12, 14, 12))
    #expect(next(at(2026, 12, 14, 21)) == at(2026, 12, 15, 7))
    #expect(next(at(2027, 3, 13, 22)) == at(2027, 3, 14, 7))
    var tokyo = newYork
    tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!
    #expect(TimeOfDay(at: at(2026, 12, 14, 12), calendar: tokyo) == .night)
}

/// Runs a scene from one moment to the next, as the app would.
private func scene(from start: Date, to now: Date, catchingUp: Bool = false, calendar: Calendar = newYork) -> SceneTime {
    var scene = SceneTime(at: start, calendar: newYork)
    scene.update(at: now, calendar: calendar, due: TimeOfDay.nextChange(after: start, calendar: newYork), catchingUp: catchingUp)
    return scene
}

@Test(arguments: [(7, TimeOfDay.morning), (12, .afternoon), (17, .evening), (21, .night)])
func sceneFadesWhenAChangeIsOnTime(hour: Int, expected: TimeOfDay) {
    let due = at(2026, 12, 14, hour)
    let before = due.addingTimeInterval(-30)
    #expect(!SceneTime(at: due, calendar: newYork).fades)
    #expect(scene(from: before, to: due).time == expected)
    #expect(scene(from: before, to: due).fades)
    #expect(scene(from: before, to: due.addingTimeInterval(1.9)).fades)
    #expect(!scene(from: before, to: due.addingTimeInterval(2)).fades)
    #expect(scene(from: before, to: due.addingTimeInterval(-1)) == SceneTime(at: before, calendar: newYork))
}

@Test func sceneCatchesUpWithoutAFade() {
    let morning = at(2026, 12, 14, 11, 59), noon = at(2026, 12, 14, 12)
    // Slept through the afternoon and the evening.
    let night = scene(from: morning, to: at(2026, 12, 14, 23))
    #expect(night.time == .night && !night.fades)
    // Waking or setting the clock exactly on the hour.
    let woken = scene(from: morning, to: noon, catchingUp: true)
    #expect(woken.time == .afternoon && !woken.fades)
    // Setting the clock back.
    let back = scene(from: noon, to: morning)
    #expect(back.time == .morning && !back.fades)
    // Landing somewhere else.
    var tokyo = newYork
    tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!
    let abroad = scene(from: noon, to: noon.addingTimeInterval(60), catchingUp: true, calendar: tokyo)
    #expect(abroad.time == .night && !abroad.fades)
    // Nothing known about when the change was due.
    var unknown = SceneTime(at: morning, calendar: newYork)
    unknown.update(at: noon, calendar: newYork, due: nil, catchingUp: false)
    #expect(unknown.time == .afternoon && !unknown.fades)
}

@Test func catchingUpEndsAFadeButOrdinaryChecksDoNot() {
    let noon = at(2026, 12, 14, 12)
    var scene = scene(from: noon.addingTimeInterval(-30), to: noon)
    let due = TimeOfDay.nextChange(after: noon, calendar: newYork)
    scene.update(at: noon.addingTimeInterval(0.3), calendar: newYork, due: due, catchingUp: false)
    #expect(scene.fades)
    scene.update(at: noon.addingTimeInterval(0.4), calendar: newYork, due: due, catchingUp: true)
    #expect(scene.time == .afternoon && !scene.fades)
}
