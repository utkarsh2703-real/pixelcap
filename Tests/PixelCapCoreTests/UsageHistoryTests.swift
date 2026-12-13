import Foundation
import Testing
@testable import PixelCapCore

let newYork: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "America/New_York")!
    c.locale = Locale(identifier: "en_US")
    return c
}()

func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
    newYork.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
}

private func record(_ h: inout UsageHistory, _ percent: Int, _ onAC: Bool, _ date: Date) {
    h.record(percent: percent, onAC: onAC, at: date, calendar: newYork)
}

@Test func recordsASession() {
    var h = UsageHistory()
    record(&h, 90, true, at(2026, 12, 1, 9))
    record(&h, 90, false, at(2026, 12, 1, 10))
    record(&h, 60, false, at(2026, 12, 1, 12))
    record(&h, 60, true, at(2026, 12, 1, 12, 1))
    #expect(h.sessions == [UnpluggedSession(start: at(2026, 12, 1, 10), end: at(2026, 12, 1, 12, 1), startPercent: 90, endPercent: 60)])
    #expect(h.sessions[0].drop == 30)
    #expect(h.open == nil)
    #expect(h.days == ["2026-12-01"])
}

@Test func ignoresSessionsThatUsedNothing() {
    var h = UsageHistory()
    record(&h, 80, false, at(2026, 12, 1, 10))
    record(&h, 80, true, at(2026, 12, 1, 10, 1))
    #expect(h.sessions.isEmpty)
}

@Test func sleepingUnpluggedContinuesTheSession() {
    var h = UsageHistory()
    record(&h, 80, false, at(2026, 12, 1, 10))
    record(&h, 70, false, at(2026, 12, 1, 18))
    #expect(h.sessions.isEmpty)
    #expect(h.open?.drop == 10)
}

@Test func chargingDuringAGapSplitsTheSession() {
    var h = UsageHistory()
    record(&h, 80, false, at(2026, 12, 1, 10))
    record(&h, 50, false, at(2026, 12, 1, 11))
    record(&h, 75, false, at(2026, 12, 1, 14))
    #expect(h.sessions.map(\.drop) == [30])
    #expect(h.sessions[0].end == at(2026, 12, 1, 11))
    #expect(h.open?.startPercent == 75)
}

@Test func pluggingInDuringAGapEndsAtTheLastSample() {
    var h = UsageHistory()
    record(&h, 80, false, at(2026, 12, 1, 10))
    record(&h, 50, false, at(2026, 12, 1, 11))
    record(&h, 80, true, at(2026, 12, 1, 14))
    #expect(h.sessions.map(\.end) == [at(2026, 12, 1, 11)])
}

@Test func longGapsAndClockChangesCloseTheSession() {
    for next in [at(2026, 12, 3, 10), at(2026, 12, 1, 9)] {
        var h = UsageHistory()
        record(&h, 80, false, at(2026, 12, 1, 10))
        record(&h, 60, false, at(2026, 12, 1, 11))
        record(&h, 50, false, next)
        #expect(h.sessions.map(\.drop) == [20])
        #expect(h.open?.start == next)
    }
}

@Test func prunesAfterEightWeeks() {
    var h = UsageHistory()
    record(&h, 80, false, at(2026, 1, 1, 10))
    record(&h, 60, false, at(2026, 1, 1, 11))
    record(&h, 60, true, at(2026, 1, 1, 11, 1))
    record(&h, 60, true, at(2026, 2, 20))
    #expect(h.sessions.count == 1)
    record(&h, 60, true, at(2026, 3, 15))
    #expect(h.sessions.isEmpty)
    #expect(h.days == ["2026-02-20", "2026-03-15"])
}

@Test func historyLoading() throws {
    var h = UsageHistory()
    record(&h, 80, false, at(2026, 12, 1, 10))
    #expect(UsageHistory.load(from: try JSONEncoder().encode(h)) == h)
    #expect(UsageHistory.load(from: nil) == UsageHistory())
    #expect(UsageHistory.load(from: Data("{".utf8)) == UsageHistory())
    h.version = 2
    #expect(UsageHistory.load(from: try JSONEncoder().encode(h)) == UsageHistory())
}
