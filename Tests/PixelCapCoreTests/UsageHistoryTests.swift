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

@Test func historyLoadingRejectsHostileOrCorruptData() throws {
    let now = at(2026, 12, 13, 12)
    let good = UnpluggedSession(start: at(2026, 12, 12, 10), end: at(2026, 12, 12, 12), startPercent: 90, endPercent: 60)
    let exactMax = UnpluggedSession(start: at(2026, 11, 28, 10), end: at(2026, 11, 28, 10).addingTimeInterval(14 * 86400), startPercent: 100, endPercent: 0)
    let badSessions = [
        UnpluggedSession(start: at(2026, 12, 12, 10), end: at(2026, 12, 12, 11), startPercent: Int.max, endPercent: -1),
        UnpluggedSession(start: at(2026, 12, 12, 10), end: at(2026, 12, 12, 11), startPercent: -1, endPercent: 50),
        UnpluggedSession(start: at(2026, 12, 12, 10), end: at(2026, 12, 12, 11), startPercent: 101, endPercent: 50),
        UnpluggedSession(start: at(2026, 12, 12, 10), end: at(2026, 12, 12, 11), startPercent: 80, endPercent: 101),
        UnpluggedSession(start: at(2026, 12, 12, 12), end: at(2026, 12, 12, 10), startPercent: 80, endPercent: 50),
        UnpluggedSession(start: at(2026, 12, 1, 10), end: at(2026, 12, 1, 10).addingTimeInterval(14 * 86400 + 1), startPercent: 80, endPercent: 50),
        UnpluggedSession(start: Date(timeIntervalSinceReferenceDate: -1e15), end: Date(timeIntervalSinceReferenceDate: 1e15), startPercent: 80, endPercent: 50),
    ]
    let encoder = JSONEncoder()
    struct RawHistory: Encodable {
        var version = 1
        var sessions: [UnpluggedSession]
        var days: [String]
        var open: UnpluggedSession?
    }
    let mixed = try encoder.encode(RawHistory(
        sessions: [good, exactMax] + badSessions,
        days: ["2026-12-12"],
        open: UnpluggedSession(start: at(2026, 12, 13, 11), end: at(2026, 12, 13, 10), startPercent: Int.max, endPercent: -1)
    ))
    let loaded = UsageHistory.load(from: mixed)
    #expect(loaded.sessions == [good, exactMax])
    #expect(loaded.open == nil)
    #expect(loaded.days == ["2026-12-12"])
    // Planner, findings, and charts all run safely on the sanitized history.
    _ = LimitPlanner.plan(history: loaded, now: now, calendar: newYork)
    _ = UsageFindings(history: loaded, now: now, calendar: newYork)
    _ = UsageCharts(history: loaded, now: now, calendar: newYork)

    // Exceeding session or day caps falls back to empty history.
    let tooManySessions = try encoder.encode(RawHistory(
        sessions: Array(repeating: good, count: 5001),
        days: ["2026-12-12"],
        open: nil
    ))
    #expect(UsageHistory.load(from: tooManySessions) == UsageHistory())

    let tooManyDays = try encoder.encode(RawHistory(
        sessions: [good],
        days: (0..<121).map { String(format: "2026-01-%02d", $0) },
        open: nil
    ))
    #expect(UsageHistory.load(from: tooManyDays) == UsageHistory())
}

@Test func chartsTheLastFourWeeks() {
    // Sunday 13 December 2026. The 12th wasn't recorded, and 15 November is too old.
    func session(_ start: Date, _ end: Date, _ drop: Int) -> UnpluggedSession {
        UnpluggedSession(start: start, end: end, startPercent: 100, endPercent: 100 - drop)
    }
    let h = UsageHistory(sessions: [
        session(at(2026, 11, 15, 9), at(2026, 11, 15, 10), 90),
        session(at(2026, 12, 1, 9, 30), at(2026, 12, 1, 11, 5), 40),
        session(at(2026, 12, 1, 14), at(2026, 12, 1, 14, 20), 10),
        session(at(2026, 12, 8, 23, 30), at(2026, 12, 9, 0, 10), 21),
    ], days: ["2026-11-15", "2026-12-01", "2026-12-08", "2026-12-09", "2026-12-13"])
    let charts = UsageCharts(history: h, now: at(2026, 12, 13, 12), calendar: newYork)

    #expect(charts.days.count == 28)
    #expect(charts.days.first == .init(label: "MON 16", drop: nil))
    #expect(charts.days.last == .init(label: "SUN 13", drop: 0))
    #expect(charts.days[26] == .init(label: "SAT 12", drop: nil))
    // The biggest stretch, not the sum, on the day it started.
    #expect(charts.days[15] == .init(label: "TUE 1", drop: 40))
    #expect(charts.days[22].drop == 21 && charts.days[23].drop == 0)
    #expect(charts.weekdays == [nil, 30, 0, nil, nil, nil, 0])
    // Four recorded days, so one day is 25%. Midnight belongs to the next day.
    let busy = [0, 9, 10, 11, 14, 23]
    #expect(charts.hours == (0..<24).map { busy.contains($0) ? 25 : 0 })
}

@Test func chartsWithoutHistory() {
    let charts = UsageCharts(history: UsageHistory(), now: at(2026, 12, 13), calendar: newYork)
    #expect(charts.days.allSatisfy { $0.drop == nil })
    #expect(charts.weekdays == [Int?](repeating: nil, count: 7) && charts.hours == [Int](repeating: 0, count: 24))
}

@Test func graphsOnlyWalkTheDaysTheyShow() {
    let now = at(2026, 12, 13, 12)
    let days = (0..<28).map { UsageHistory.dayKey(now.addingTimeInterval(-Double($0) * 86400), newYork) }
    func hours(_ start: Date, _ end: Date) -> [Int] {
        UsageCharts(history: UsageHistory(sessions: [UnpluggedSession(start: start, end: end, startPercent: 90, endPercent: 50)], days: days), now: now, calendar: newYork).hours
    }
    // A damaged file: unplugged for two thousand years. Walking it all would take half a minute.
    let began = Date.now
    #expect(hours(now.addingTimeInterval(-1000 * 365 * 86400), now.addingTimeInterval(1000 * 365 * 86400)) == [Int](repeating: 100, count: 24))
    #expect(Date.now.timeIntervalSince(began) < 5)
    // Starting before the first day shown still counts from that day on.
    #expect(hours(at(2026, 11, 15, 22), at(2026, 11, 16, 2)) == [3, 3] + [Int](repeating: 0, count: 22))
}
