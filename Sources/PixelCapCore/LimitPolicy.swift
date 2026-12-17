import Foundation

/// What macOS currently reports.
public struct LimiterState: Equatable, Sendable {
    public var limit: Int
    public var limitOn: Bool
    public var optimizedOn: Bool

    public init(limit: Int, limitOn: Bool, optimizedOn: Bool) {
        self.limit = limit
        self.limitOn = limitOn
        self.optimizedOn = optimizedOn
    }

    /// 100 means uncapped, whichever way macOS expresses it.
    public var effectiveLimit: Int { limitOn ? limit : 100 }
}

public protocol ChargeLimiting: Sendable {
    func read() throws -> LimiterState
    func setLimit(_ limit: Int) throws
    func clearLimit() throws
    func setOptimizedCharging(_ on: Bool) throws
}

public enum LimitPolicy {
    /// The limit to enforce, or `nil` to hand charging back to macOS.
    public static func target(_ settings: Settings, planned: Int) -> Int? {
        switch settings.mode {
        case .off: nil
        case .auto: settings.topUp != nil ? 100 : planned
        case .manual: settings.topUp != nil ? 100 : settings.manualLimit
        }
    }

    /// What to leave behind when nothing will be managing the limit.
    public static func quitTarget(_ settings: Settings) -> Int? {
        switch settings.mode {
        case .off: nil
        case .auto: LimitPlanner.baseLimit
        case .manual: settings.manualLimit
        }
    }

    public static func advance(_ topUp: TopUp?, battery: BatteryInfo) -> TopUp? {
        guard var topUp else { return nil }
        if battery.onAC && battery.percent >= 100 { return nil }
        if !battery.onAC && topUp.sawCharging { return nil }
        if battery.isCharging { topUp.sawCharging = true }
        return topUp
    }
}

public enum LimitApplier {
    public enum Failure: Error, Equatable { case notApplied(wanted: Int, got: Int), optimizedCharging }

    /// Brings macOS in line with `target` and confirms it took effect.
    /// `saved` is `Settings.savedOptimizedCharging`; `save` persists changes to
    /// it *before* anything is switched off, so a crash can't lose it.
    public static func apply(
        target: Int?,
        saved: Bool?,
        force: Bool = false,
        to limiter: ChargeLimiting,
        save: (Bool?) throws -> Void,
        wait: () -> Void = { Thread.sleep(forTimeInterval: 0.5) }
    ) throws {
        // Not in control: leave any limit the owner set in System Settings alone.
        if target == nil && saved == nil && !force { return }

        let before = try limiter.read()
        let wantOptimized: Bool
        if target == nil {
            wantOptimized = saved ?? before.optimizedOn
        } else {
            if saved == nil { try save(before.optimizedOn) }
            wantOptimized = false
        }

        let wanted = target ?? 100
        if before.effectiveLimit != wanted {
            if wanted == 100 { try limiter.clearLimit() } else { try limiter.setLimit(wanted) }
        }
        if before.optimizedOn != wantOptimized { try limiter.setOptimizedCharging(wantOptimized) }

        var after = try limiter.read()
        for _ in 0..<6 where after.effectiveLimit != wanted || after.optimizedOn != wantOptimized {
            wait()
            after = try limiter.read()
        }
        guard after.effectiveLimit == wanted else {
            throw Failure.notApplied(wanted: wanted, got: after.effectiveLimit)
        }
        guard after.optimizedOn == wantOptimized else { throw Failure.optimizedCharging }
        if target == nil { try save(nil) }
    }
}
