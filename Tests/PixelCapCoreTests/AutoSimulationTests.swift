import Foundation
import Testing
@testable import PixelCapCore

private final class SimulationLimiter: ChargeLimiting, @unchecked Sendable {
    var state: LimiterState
    var recordedLimits: [Int] = []
    var clearedCount = 0

    init(limit: Int = 100, limitOn: Bool = false, optimizedOn: Bool = true) {
        state = LimiterState(limit: limit, limitOn: limitOn, optimizedOn: optimizedOn)
    }

    func read() throws -> LimiterState { state }

    func setLimit(_ limit: Int) throws {
        recordedLimits.append(limit)
        state.limit = limit
        state.limitOn = true
    }

    func clearLimit() throws {
        clearedCount += 1
        state.limit = 100
        state.limitOn = false
    }

    func setOptimizedCharging(_ on: Bool) throws {
        state.optimizedOn = on
    }
}

/// One scheduled unplugged stretch on a calendar day, in minutes from midnight.
private struct Stretch {
    let startMinute: Int
    let endMinute: Int
    let drop: Int

    var duration: Int { endMinute - startMinute }
}

private func stretches(forWeekday weekday: Int) -> [Stretch] {
    switch weekday {
    case 1, 7: // Sun, Sat: unplugged 2-4pm, using 30%
        [Stretch(startMinute: 14 * 60, endMinute: 16 * 60, drop: 30)]
    case 3: // Tue: unplugged 9-11am (20%) and 1-7pm (75%)
        [
            Stretch(startMinute: 9 * 60, endMinute: 11 * 60, drop: 20),
            Stretch(startMinute: 13 * 60, endMinute: 19 * 60, drop: 75),
        ]
    default: // Mon, Wed, Thu, Fri: unplugged 9-11am (20%)
        [Stretch(startMinute: 9 * 60, endMinute: 11 * 60, drop: 20)]
    }
}

/// Simulates 6 weeks of minute-by-minute battery samples starting on Monday 2026-11-02
/// (after the 2026-11-01 DST fallback) through Sunday 2026-12-13.
private func simulateSixWeeks() -> UsageHistory {
    var history = UsageHistory()
    var percent = 100
    let startDay = at(2026, 11, 2, 0, 0)

    for dayOffset in 0..<42 {
        let day = newYork.date(byAdding: .day, value: dayOffset, to: startDay)!
        let weekday = newYork.component(.weekday, from: day)
        let dayStretches = stretches(forWeekday: weekday)

        for minuteOfDay in 0..<1440 {
            let timestamp = day.addingTimeInterval(TimeInterval(minuteOfDay * 60))
            if let stretch = dayStretches.first(where: { minuteOfDay >= $0.startMinute && minuteOfDay < $0.endMinute }) {
                let elapsed = minuteOfDay - stretch.startMinute
                let drained = Int((Double(stretch.drop) * Double(elapsed) / Double(stretch.duration - 1)).rounded())
                percent = 100 - drained
                history.record(percent: percent, onAC: false, at: timestamp, calendar: newYork)
            } else {
                // Recharges back to 100% at 1%/min between stretches.
                percent = min(100, percent + 1)
                history.record(percent: percent, onAC: true, at: timestamp, calendar: newYork)
            }
        }
    }
    return history
}

@Test func sixWeekAutoSimulationEndToEnd() throws {
    let history = simulateSixWeeks()

    // 42 days recorded (2026-11-02 through 2026-12-13); 30 weekday mornings + 6 Tuesday afternoons + 12 weekends = 48 sessions.
    #expect(history.days.count == 42)
    #expect(history.days.first == "2026-11-02")
    #expect(history.days.last == "2026-12-13")
    #expect(history.open == nil)
    #expect(history.sessions.count == 48)
    #expect(history.sessions.filter { $0.drop == 20 }.count == 30)
    #expect(history.sessions.filter { $0.drop == 75 }.count == 6)
    #expect(history.sessions.filter { $0.drop == 30 }.count == 12)

    // Probe mornings and evenings across Week 6 (each with a full 28-day lookback)
    // plus Monday morning right after the 6-week recording window ends.
    let probes: [(label: String, date: Date, expected: Plan)] = [
        ("Mon 2026-12-07 08:00", at(2026, 12, 7, 8, 0), Plan(limit: 80, reason: .enough)),
        ("Mon 2026-12-07 22:00", at(2026, 12, 7, 22, 0), Plan(limit: 80, reason: .enough)),
        ("Tue 2026-12-08 08:00", at(2026, 12, 8, 8, 0), Plan(limit: 95, reason: .busy(fromHour: 13))),
        ("Tue 2026-12-08 11:30", at(2026, 12, 8, 11, 30), Plan(limit: 95, reason: .busy(fromHour: 13))),
        ("Tue 2026-12-08 22:00", at(2026, 12, 8, 22, 0), Plan(limit: 80, reason: .enough)),
        ("Wed 2026-12-09 08:00", at(2026, 12, 9, 8, 0), Plan(limit: 80, reason: .enough)),
        ("Thu 2026-12-10 08:00", at(2026, 12, 10, 8, 0), Plan(limit: 80, reason: .enough)),
        ("Fri 2026-12-11 08:00", at(2026, 12, 11, 8, 0), Plan(limit: 80, reason: .enough)),
        ("Fri 2026-12-11 22:00", at(2026, 12, 11, 22, 0), Plan(limit: 80, reason: .enough)),
        ("Sat 2026-12-12 08:00", at(2026, 12, 12, 8, 0), Plan(limit: 80, reason: .enough)),
        ("Sat 2026-12-12 22:00", at(2026, 12, 12, 22, 0), Plan(limit: 80, reason: .enough)),
        ("Sun 2026-12-13 08:00", at(2026, 12, 13, 8, 0), Plan(limit: 80, reason: .enough)),
        ("Sun 2026-12-13 22:00", at(2026, 12, 13, 22, 0), Plan(limit: 80, reason: .enough)),
        ("Mon 2026-12-14 08:00", at(2026, 12, 14, 8, 0), Plan(limit: 80, reason: .enough)),
    ]

    for probe in probes {
        let plan = LimitPlanner.plan(history: history, now: probe.date, calendar: newYork)
        #expect(plan == probe.expected, "Unexpected plan at \(probe.label): \(plan.text)")

        var settings = try Settings()
        let target = LimitPolicy.target(settings, planned: plan.limit)
        #expect(target == plan.limit)

        let fake = SimulationLimiter()
        try LimitApplier.apply(
            target: target,
            saved: settings.savedOptimizedCharging,
            to: fake,
            save: { settings.savedOptimizedCharging = $0 },
            wait: {}
        )

        #expect(fake.state.effectiveLimit == plan.limit)
        #expect(fake.state.optimizedOn == false)
        #expect(settings.savedOptimizedCharging == true)
        if plan.limit == 100 {
            #expect(fake.recordedLimits.isEmpty)
        } else {
            #expect(fake.recordedLimits == [plan.limit])
        }
    }
}
