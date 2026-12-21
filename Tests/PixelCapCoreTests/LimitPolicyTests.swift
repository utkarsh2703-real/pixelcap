import Foundation
import Testing
@testable import PixelCapCore

private func settings(_ mode: Mode, _ limit: Int = 90, topUp: Bool = false) throws -> Settings {
    try Settings(mode: mode, manualLimit: limit, topUp: topUp ? TopUp() : nil)
}

@Test func targetsPerMode() throws {
    #expect(LimitPolicy.target(try settings(.auto), planned: 85) == 85)
    #expect(LimitPolicy.target(try settings(.auto, 50), planned: 80) == 80)
    #expect(LimitPolicy.target(try settings(.auto, 50), planned: 95) == 95)
    #expect(LimitPolicy.target(try settings(.manual), planned: 85) == 90)
    #expect(LimitPolicy.target(try settings(.manual, 50), planned: 85) == 50)
    #expect(LimitPolicy.target(try settings(.off), planned: 85) == nil)
    #expect(LimitPolicy.target(try settings(.off, 50), planned: 85) == nil)
    #expect(LimitPolicy.target(try settings(.auto, topUp: true), planned: 85) == 100)
    #expect(LimitPolicy.target(try settings(.auto, 50, topUp: true), planned: 85) == 100)
    #expect(LimitPolicy.target(try settings(.manual, topUp: true), planned: 85) == 100)
    #expect(LimitPolicy.target(try settings(.off, topUp: true), planned: 85) == nil)
}

@Test func quitLeavesASafeLimit() throws {
    #expect(LimitPolicy.quitTarget(try settings(.auto, topUp: true)) == 80)
    #expect(LimitPolicy.quitTarget(try settings(.auto, 50)) == 80)
    #expect(LimitPolicy.quitTarget(try settings(.auto, 50, topUp: true)) == 80)
    #expect(LimitPolicy.quitTarget(try settings(.manual, topUp: true)) == 90)
    #expect(LimitPolicy.quitTarget(try settings(.manual, 50)) == 50)
    #expect(LimitPolicy.quitTarget(try settings(.manual, 50, topUp: true)) == 50)
    #expect(LimitPolicy.quitTarget(try settings(.off)) == nil)
    #expect(LimitPolicy.quitTarget(try settings(.off, 50)) == nil)
}

@Test func topUpLifecycle() {
    let idle = BatteryInfo(percent: 80, onAC: true, isCharging: false)
    let charging = BatteryInfo(percent: 85, onAC: true, isCharging: true)
    let unplugged = BatteryInfo(percent: 85, onAC: false, isCharging: false)
    let full = BatteryInfo(percent: 100, onAC: true, isCharging: false)
    #expect(LimitPolicy.advance(nil, battery: charging) == nil)
    #expect(LimitPolicy.advance(TopUp(), battery: idle) == TopUp(sawCharging: false))
    #expect(LimitPolicy.advance(TopUp(), battery: charging) == TopUp(sawCharging: true))
    #expect(LimitPolicy.advance(TopUp(), battery: unplugged) == TopUp())
    #expect(LimitPolicy.advance(TopUp(sawCharging: true), battery: unplugged) == nil)
    #expect(LimitPolicy.advance(TopUp(sawCharging: true), battery: full) == nil)
}

private final class FakeLimiter: ChargeLimiting, @unchecked Sendable {
    struct Broken: Error {}
    var state: LimiterState
    var log: [String] = []
    var ignoresLimit = false, ignoresOptimized = false, failsLimit = false
    var readsUntilVisible = 0
    private var stale: LimiterState?

    init(limit: Int = 100, on: Bool = false, optimized: Bool = true) {
        state = LimiterState(limit: limit, limitOn: on, optimizedOn: optimized)
    }

    func read() throws -> LimiterState {
        if let stale, readsUntilVisible > 0 { readsUntilVisible -= 1; return stale }
        return state
    }
    func setLimit(_ limit: Int) throws {
        if failsLimit { throw Broken() }
        log.append("set \(limit)")
        if readsUntilVisible > 0 { stale = state }
        if !ignoresLimit { state.limit = limit; state.limitOn = true }
    }
    func clearLimit() throws {
        log.append("clear")
        if !ignoresLimit { state.limit = 100; state.limitOn = false }
    }
    func setOptimizedCharging(_ on: Bool) throws {
        log.append("optimized \(on)")
        if !ignoresOptimized { state.optimizedOn = on }
    }
}

private func apply(_ target: Int?, _ saved: inout Bool?, _ fake: FakeLimiter) throws {
    var stored = saved
    defer { saved = stored }
    try LimitApplier.apply(target: target, saved: saved, to: fake, save: { value in
        fake.log.append("save \(value.map(String.init(describing:)) ?? "nil")")
        stored = value
    }, wait: {})
}

@Test func takesControlThenRestoresEverything() throws {
    let fake = FakeLimiter()
    var saved: Bool?
    try apply(80, &saved, fake)
    #expect(fake.log == ["save true", "set 80", "optimized false"])
    #expect(saved == true)
    fake.log = []
    try apply(80, &saved, fake)
    #expect(fake.log.isEmpty)
    try apply(nil, &saved, fake)
    #expect(fake.log == ["clear", "optimized true", "save nil"])
    #expect(fake.state == LimiterState(limit: 100, limitOn: false, optimizedOn: true))
    #expect(saved == nil)
}

@Test func keepsOptimizedChargingOffIfItWasOff() throws {
    let fake = FakeLimiter(optimized: false)
    var saved: Bool?
    try apply(90, &saved, fake)
    #expect(saved == false)
    try apply(nil, &saved, fake)
    #expect(fake.state.optimizedOn == false)
}

@Test func offLeavesTheOwnersOwnLimitAlone() throws {
    let fake = FakeLimiter(limit: 85, on: true)
    var saved: Bool?
    try apply(nil, &saved, fake)
    #expect(fake.log.isEmpty)
}

@Test func forcedRestoreClearsActiveLimitEvenWithoutSavedState() throws {
    let fake = FakeLimiter(limit: 80, on: true, optimized: false)
    var saved: Bool?
    try LimitApplier.apply(target: nil, saved: saved, force: true, to: fake, save: { saved = $0 }, wait: {})
    #expect(fake.log == ["clear"])
    #expect(fake.state == LimiterState(limit: 100, limitOn: false, optimizedOn: false))
    #expect(saved == nil)
}

@Test func aTargetOf100RemovesTheCap() throws {
    let fake = FakeLimiter(limit: 80, on: true, optimized: false)
    var saved: Bool? = true
    try apply(100, &saved, fake)
    #expect(fake.log == ["clear"])
    #expect(saved == true)
}

@Test func reappliesAfterAnOutsideChange() throws {
    let fake = FakeLimiter(limit: 95, on: true, optimized: false)
    var saved: Bool? = true
    try apply(80, &saved, fake)
    #expect(fake.log == ["set 80"])
}

@Test func waitsForMacOSToCatchUp() throws {
    let fake = FakeLimiter(optimized: false)
    fake.readsUntilVisible = 3
    var saved: Bool? = false
    try apply(80, &saved, fake)
    #expect(fake.state.limit == 80)
}

@Test func reportsChangesThatDidNotStick() {
    var saved: Bool?
    let limit = FakeLimiter()
    limit.ignoresLimit = true
    #expect(throws: LimitApplier.Failure.notApplied(wanted: 80, got: 100)) { try apply(80, &saved, limit) }
    #expect(saved == true)

    let optimized = FakeLimiter()
    optimized.ignoresOptimized = true
    saved = nil
    #expect(throws: LimitApplier.Failure.optimizedCharging) { try apply(80, &saved, optimized) }

    let broken = FakeLimiter()
    broken.failsLimit = true
    saved = nil
    #expect(throws: FakeLimiter.Broken.self) { try apply(80, &saved, broken) }
    #expect(saved == true)
}

@Test func lowLimitTransitionsAndTopUpRoundTrip() throws {
    let fake = FakeLimiter(limit: 80, on: true, optimized: false)
    var saved: Bool? = true

    // 80 -> 50 -> 80 -> 50 -> top up (100) -> back to 50 -> OFF.
    try apply(50, &saved, fake)
    #expect(fake.state == LimiterState(limit: 50, limitOn: true, optimizedOn: false))
    try apply(80, &saved, fake)
    #expect(fake.state == LimiterState(limit: 80, limitOn: true, optimizedOn: false))
    try apply(50, &saved, fake)
    #expect(fake.state == LimiterState(limit: 50, limitOn: true, optimizedOn: false))
    try apply(100, &saved, fake)
    #expect(fake.state == LimiterState(limit: 100, limitOn: false, optimizedOn: false))
    #expect(saved == true)
    try apply(50, &saved, fake)
    #expect(fake.state == LimiterState(limit: 50, limitOn: true, optimizedOn: false))
    try apply(nil, &saved, fake)
    #expect(fake.state == LimiterState(limit: 100, limitOn: false, optimizedOn: true))
    #expect(saved == nil)
}
