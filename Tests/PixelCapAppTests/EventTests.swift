import Foundation
import PixelCapCore
import Testing
@testable import PixelCap

/// `AppModel` with a pretend battery and limiter: what the frontend would see.
@Suite @MainActor struct EventTests {
    private final class FakeLimiter: ChargeLimiting, @unchecked Sendable {
        struct Broken: Error {}
        private let lock = NSLock()
        private var state = LimiterState(limit: 100, limitOn: false, optimizedOn: true)
        private var isBroken = false

        var broken: Bool { get { lock.withLock { isBroken } } set { lock.withLock { isBroken = newValue } } }
        func read() throws -> LimiterState { try lock.withLock { if isBroken { throw Broken() }; return state } }
        func setLimit(_ limit: Int) { lock.withLock { (state.limit, state.limitOn) = (limit, true) } }
        func clearLimit() { lock.withLock { (state.limit, state.limitOn) = (100, false) } }
        func setOptimizedCharging(_ on: Bool) { lock.withLock { state.optimizedOn = on } }
    }

    private final class Rig {
        let stores = Stores(folder: FileManager.default.temporaryDirectory.appending(path: "PixelCapEvents-\(UUID().uuidString)"))
        let limiter = FakeLimiter()
        var battery: BatteryInfo? = BatteryInfo(percent: 70, onAC: true, isCharging: true)
        var reminders: [Reminder] = []
        deinit { try? FileManager.default.removeItem(at: stores.folder) }

        @MainActor func model(version: String? = nil) -> AppModel {
            AppModel(stores: stores, limiter: limiter, readBattery: { self.battery }, version: version.flatMap(AppVersion.init), notify: { self.reminders.append($0) })
        }
    }

    private func set(_ rig: Rig, _ model: AppModel, _ percent: Int, ac: Bool = true, charging: Bool = false) {
        rig.battery = BatteryInfo(percent: percent, onAC: ac, isCharging: charging)
        model.sample()
    }

    /// Waits for the limiter's queue and what it reports back, then takes everything.
    private func events(_ model: AppModel, _ rig: Rig) async -> [VoltEvent] {
        await withCheckedContinuation { done in
            model.queue.async { DispatchQueue.main.async { done.resume() } }
        }
        var taken: [VoltEvent] = []
        while let event = model.takeEvent() { taken.append(event) }
        return taken
    }

    @Test func launchAndPollingAreQuiet() async {
        let rig = Rig(), model = rig.model()
        model.sample(recheck: true)
        #expect(await events(model, rig) == [])
        for _ in 0..<60 { model.sample() }
        for _ in 0..<5 { model.sample(recheck: true) }
        #expect(await events(model, rig) == [])
    }

    @Test func pluggingInChargingAndUnplugging() async {
        let rig = Rig(), model = rig.model()
        set(rig, model, 78, ac: false)
        _ = await events(model, rig)
        set(rig, model, 78, charging: true)
        #expect(await events(model, rig) == [.chargerConnected])
        set(rig, model, 80)
        set(rig, model, 80)
        #expect(await events(model, rig) == [.limitReached(80)])
        set(rig, model, 19, ac: false)
        #expect(await events(model, rig) == [.batteryLow(19), .chargerDisconnected])
    }

    @Test func topUpCompletes() async {
        let rig = Rig(), model = rig.model()
        model.sample(recheck: true)
        _ = await events(model, rig)
        model.toggleTopUp()
        #expect(await events(model, rig) == [.topUpStarted, .limitApplied(100)])
        set(rig, model, 99, charging: true)
        #expect(await events(model, rig) == [])
        set(rig, model, 100)
        // Finished, and back at AUTO's limit.
        #expect(await events(model, rig) == [.topUpCompleted, .limitApplied(80)])
        #expect(model.settings.topUp == nil)
    }

    @Test func topUpCancelledThreeWays() async {
        for way in ["button", "off", "unplug"] {
            let rig = Rig(), model = rig.model()
            model.sample(recheck: true)
            model.toggleTopUp()
            model.sample()
            _ = await events(model, rig)
            switch way {
            case "button": model.toggleTopUp()
            case "off": model.select(.off)
            default: set(rig, model, 90, ac: false)
            }
            let seen = await events(model, rig)
            #expect(seen.filter { $0 == .topUpCancelled }.count == 1, "\(way): \(seen)")
            #expect(!seen.contains(.topUpCompleted), "\(way)")
        }
        // OFF without a top up has nothing to cancel.
        let rig = Rig(), model = rig.model()
        model.sample(recheck: true)
        _ = await events(model, rig)
        model.select(.off)
        #expect(await events(model, rig) == [.limitApplied(nil)])
    }

    @Test func limitAppliedOnlyWhenConfirmedAndChanged() async {
        let rig = Rig(), model = rig.model()
        model.sample(recheck: true)
        _ = await events(model, rig)
        // MANUAL at 80 is the limit AUTO already had.
        model.select(.manual)
        #expect(await events(model, rig) == [])
        model.stepManualLimit(1)
        #expect(await events(model, rig) == [.limitApplied(85)])

        rig.limiter.broken = true
        model.stepManualLimit(1)
        #expect(await events(model, rig) == [])
        #expect(model.problem == .limitNotSet)
        rig.limiter.broken = false
        model.retry()
        #expect(await events(model, rig) == [.limitApplied(90)])

        // Quick taps settle on one event.
        model.stepManualLimit(1)
        model.stepManualLimit(1)
        #expect(await events(model, rig) == [.limitApplied(100)])
    }

    @Test func updateIsNoticedOnce() async {
        let rig = Rig()
        // A new owner hasn't updated anything.
        let first = rig.model(version: "0.7.0")
        first.start()
        #expect(await events(first, rig) == [])
        let same = rig.model(version: "0.7.0")
        same.start()
        #expect(await events(same, rig) == [])
        let newer = rig.model(version: "0.8.0")
        newer.start()
        #expect(await events(newer, rig) == [.updated(to: "0.8.0")])
        let older = rig.model(version: "0.7.0")
        older.start()
        #expect(await events(older, rig) == [])
        #expect(rig.stores.loadSettings().lastVersion == "0.7.0")
    }

    @Test func updatingFromBeforeVersionsWereKept() async throws {
        let rig = Rig()
        try rig.stores.save(Settings.defaults)
        let model = rig.model(version: "0.7.0")
        model.start()
        #expect(await events(model, rig) == [.updated(to: "0.7.0")])
    }

    private func saveDays(_ count: Int, to rig: Rig) throws {
        let parts = (1...count).map { Calendar.current.dateComponents([.year, .month, .day], from: Calendar.current.date(byAdding: .day, value: -$0, to: .now)!) }
        try rig.stores.save(UsageHistory(sessions: [], days: parts.map { String(format: "%04d-%02d-%02d", $0.year!, $0.month!, $0.day!) }))
    }

    @Test func milestonesAreCelebratedOnce() async throws {
        let rig = Rig()
        var model = rig.model()
        model.sample(recheck: true)
        #expect(rig.stores.loadSettings().milestones == [])
        _ = await events(model, rig)

        try saveDays(28, to: rig)
        model = rig.model()
        model.sample(recheck: true)
        let seen = await events(model, rig)
        #expect(Set(seen) == [.learned(.weekdaysHalfway), .learned(.weekdaysReady), .learned(.weekendHalfway), .learned(.weekendReady)])
        model.sample(recheck: true)
        #expect(await events(model, rig) == [])
        // Not after a relaunch, nor if the days expire and are earned again.
        try rig.stores.save(UsageHistory())
        model = rig.model()
        model.sample(recheck: true)
        try saveDays(28, to: rig)
        model = rig.model()
        model.sample(recheck: true)
        #expect(await events(model, rig) == [])
    }

    @Test func existingOwnersArentCongratulatedForOldMilestones() async throws {
        let rig = Rig()
        try saveDays(28, to: rig)
        let model = rig.model()
        model.sample(recheck: true)
        #expect(await events(model, rig) == [])
        #expect(rig.stores.loadSettings().milestones?.count == 4)
    }

    @Test func settingsSurviveUnknownMilestones() throws {
        var settings = Settings.defaults
        settings.savedOptimizedCharging = true
        settings.milestones = ["weekdaysReady", "somethingNewer"]
        let data = try JSONEncoder().encode(settings)
        #expect(Settings.load(from: data) == settings)
        // Settings from 0.6 have neither field.
        let old = Settings.load(from: Data(#"{"version":1,"mode":"manual","manualLimit":90,"savedOptimizedCharging":true,"reminders":true}"#.utf8))
        #expect(old.manualLimit == 90 && old.reminders == true && old.milestones == nil && old.lastVersion == nil)
    }

    @Test func quittingIsQuiet() async {
        let rig = Rig(), model = rig.model()
        model.sample(recheck: true)
        model.toggleTopUp()
        _ = await events(model, rig)
        await withCheckedContinuation { done in model.prepareToQuit { done.resume() } }
        #expect(await events(model, rig) == [])
    }

    @Test(arguments: [Mode.auto, .manual, .off]) func remindsOnceWhenTheBatteryGetsLow(mode: Mode) throws {
        let rig = Rig()
        var settings = Settings.defaults
        (settings.mode, settings.reminders) = (mode, true)
        try rig.stores.save(settings)
        let model = rig.model()
        for percent in [30, 21] { set(rig, model, percent, ac: false) }
        #expect(rig.reminders.isEmpty)
        // Bouncing around 20% is still the same low battery.
        for percent in [20, 19, 21, 20, 12, 5] { set(rig, model, percent, ac: false) }
        #expect(rig.reminders == [.low(20)])
        // Charging and running down again is a new one, even after sleeping past 20%.
        set(rig, model, 18, charging: true)
        set(rig, model, 60, ac: false)
        set(rig, model, 14, ac: false)
        #expect(rig.reminders == [.low(20), .low(14)])
    }

    @Test func noLowBatteryReminderUnlessTurnedOn() {
        let rig = Rig(), model = rig.model()
        for percent in [30, 20, 10] { set(rig, model, percent, ac: false) }
        #expect(rig.reminders.isEmpty)
    }

    @Test func noBatteryMeansNoEvents() async {
        let rig = Rig(), model = rig.model()
        rig.battery = nil
        model.sample(recheck: true)
        #expect(await events(model, rig) == [])
    }

    @Test func insightsAreReadyBeforeTheFirstSample() throws {
        let rig = Rig()
        try saveDays(28, to: rig)
        let model = rig.model()
        #expect(model.learning.weekdays.isReady && model.learning.weekendDays.isReady && !model.learning.hasRoutine)
        #expect(model.findings.weekdays?.typicalUse == 0)
        #expect(model.lowPowerMode == ProcessInfo.processInfo.isLowPowerModeEnabled)
        #expect(model.sceneTime == SceneTime(at: .now, calendar: .current))
    }
}
