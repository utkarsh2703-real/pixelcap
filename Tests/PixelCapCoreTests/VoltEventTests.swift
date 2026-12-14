import Foundation
import Testing
@testable import PixelCapCore

private func battery(_ percent: Int, ac: Bool = true, charging: Bool = false) -> BatteryInfo {
    BatteryInfo(percent: percent, onAC: ac, isCharging: charging)
}

/// Every event from a run of readings, all with the same limit.
private func events(limit: Int? = 80, _ readings: [BatteryInfo]) -> [VoltEvent] {
    var watch = BatteryWatch()
    return readings.flatMap { watch.read($0, limit: limit) }
}

@Suite struct BatteryWatchTests {
    @Test(arguments: [battery(50, charging: true), battery(80), battery(10, ac: false), battery(100)])
    func firstReadingAndRepeatsAreQuiet(reading: BatteryInfo) {
        #expect(events(Array(repeating: reading, count: 50)) == [])
    }

    @Test func pluggingAndUnplugging() {
        let readings = [battery(70, ac: false), battery(70, ac: false), battery(70), battery(70, charging: true), battery(71, ac: false)]
        #expect(events(readings) == [.chargerConnected, .chargerDisconnected])
    }

    @Test func limitIsReachedOncePerPlugIn() {
        let full = [battery(78, charging: true), battery(79, charging: true), battery(80, charging: true), battery(80)]
        // Holding means an occasional small charge, which isn't news.
        let trickle = [battery(79), battery(79, charging: true), battery(80), battery(78, charging: true), battery(80)]
        #expect(events(full + trickle + trickle) == [.limitReached(80)])
        let again = full + [battery(60, ac: false), battery(60, charging: true), battery(80)]
        #expect(events(again) == [.limitReached(80), .chargerDisconnected, .chargerConnected, .limitReached(80)])
    }

    @Test func limitNeedsChargingToHaveBeenSeen() {
        #expect(events([battery(80), battery(80)]) == [])
        #expect(events([battery(75), battery(80)]) == [])
        #expect(events([battery(75, ac: false), battery(80)]) == [.chargerConnected])
        // Paused well short of the limit.
        #expect(events([battery(60, charging: true), battery(61)]) == [])
    }

    @Test func noLimitMeansNoLimitReached() {
        let readings = [battery(98, charging: true), battery(99, charging: true), battery(100)]
        #expect(events(limit: nil, readings) == [])
        #expect(events(limit: 100, readings) == [])
    }

    @Test func eachNewLimitCountsWhenReached() {
        var watch = BatteryWatch()
        #expect(watch.read(battery(79, charging: true), limit: 80) == [])
        #expect(watch.read(battery(80), limit: 80) == [.limitReached(80)])
        #expect(watch.read(battery(80, charging: true), limit: 90) == [])
        // Lowered mid-charge: the battery is past 80 without having charged to it.
        #expect(watch.read(battery(85), limit: 80) == [])
        #expect(watch.read(battery(86, charging: true), limit: 90) == [])
        #expect(watch.read(battery(90), limit: 90) == [.limitReached(90)])
    }

    @Test func lowBatteryBoundaryAndHysteresis() {
        func on(_ percents: Int...) -> [VoltEvent] { events(percents.map { battery($0, ac: false) }) }
        #expect(on(22, 21) == [])
        #expect(on(21, 20, 19, 5) == [.batteryLow(20)])
        // A resting battery bounces a little; that isn't recovering.
        #expect(on(21, 20, 21, 20, 22, 20) == [.batteryLow(20)])
        #expect(on(21, 20, 23, 20) == [.batteryLow(20), .batteryLow(20)])
        // Asleep through the crossing.
        #expect(on(60, 12) == [.batteryLow(12)])
    }

    @Test func lowBatteryAroundTheCharger() {
        #expect(events([battery(15), battery(15, ac: false)]) == [.chargerDisconnected, .batteryLow(15)])
        #expect(events([battery(21, ac: false), battery(19, ac: false), battery(19), battery(19, ac: false)])
            == [.batteryLow(19), .chargerConnected, .chargerDisconnected, .batteryLow(19)])
        #expect(events([battery(15), battery(14)]) == [])
    }
}

@Suite struct EventQueueTests {
    private let now = at(2026, 12, 14, 9)

    private func drain(_ queue: EventQueue, after seconds: TimeInterval = 0) -> [VoltEvent] {
        var queue = queue, taken: [VoltEvent] = []
        while let event = queue.take(at: now.addingTimeInterval(seconds)) { taken.append(event) }
        #expect(queue.isEmpty)
        return taken
    }

    private func queue(_ events: VoltEvent...) -> EventQueue {
        var queue = EventQueue()
        events.forEach { queue.add($0, at: now) }
        return queue
    }

    @Test func mostImportantFirst() {
        let all = queue(.limitApplied(80), .chargerConnected, .topUpStarted, .limitReached(80), .learned(.weekdaysReady), .updated(to: "0.7.0"), .batteryLow(9))
        #expect(drain(all) == [.batteryLow(9), .updated(to: "0.7.0"), .learned(.weekdaysReady), .limitReached(80), .topUpStarted, .chargerConnected, .limitApplied(80)])
        #expect(drain(queue()) == [])
    }

    @Test func latestReplacesWhatItMakesUntrue() {
        #expect(drain(queue(.chargerConnected, .chargerDisconnected)) == [.chargerDisconnected])
        #expect(drain(queue(.batteryLow(20), .chargerConnected)) == [.chargerConnected])
        #expect(drain(queue(.limitReached(80), .chargerDisconnected)) == [.chargerDisconnected])
        #expect(drain(queue(.topUpStarted, .topUpCancelled)) == [.topUpCancelled])
        #expect(drain(queue(.topUpStarted, .topUpCompleted)) == [.topUpCompleted])
        #expect(drain(queue(.topUpCompleted, .topUpStarted)) == [.topUpStarted])
        #expect(drain(queue(.limitApplied(80), .limitApplied(nil))) == [.limitApplied(nil)])
        // Topped up, then unplugged: still worth saying.
        #expect(drain(queue(.topUpCompleted, .chargerDisconnected)) == [.topUpCompleted, .chargerDisconnected])
    }

    @Test func milestonesWaitTheirTurnWithoutRepeating() {
        #expect(drain(queue(.learned(.weekdaysReady), .learned(.routineFound), .learned(.weekdaysReady)))
            == [.learned(.routineFound), .learned(.weekdaysReady)])
    }

    @Test func momentsExpireButNewsWaits() {
        let all = queue(.chargerConnected, .limitApplied(80), .topUpStarted, .limitReached(80), .learned(.weekendReady), .updated(to: "1.0.0"))
        #expect(drain(all, after: 10).count == 6)
        #expect(drain(all, after: 11) == [.updated(to: "1.0.0"), .learned(.weekendReady), .limitReached(80)])
        #expect(drain(all, after: 13 * 3600) == [.updated(to: "1.0.0"), .learned(.weekendReady)])
        #expect(drain(all, after: 90 * 86400).count == 2)
        // The clock was moved back.
        #expect(drain(all, after: -3600).count == 6)
    }

    @Test func staysSmall() {
        var queue = EventQueue()
        for n in 0..<10_000 {
            for event in [VoltEvent.chargerConnected, .chargerDisconnected, .limitApplied(n), .limitReached(n), .batteryLow(n % 20), .topUpStarted, .topUpCancelled,
                          .updated(to: "\(n)"), .learned(LearningMilestone.allCases[n % 5])] { queue.add(event, at: now) }
        }
        #expect(drain(queue).count <= 11)
    }
}
