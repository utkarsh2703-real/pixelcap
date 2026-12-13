import Foundation
import PixelCapCore

/// `PixelCap --restore`: hands charging back to macOS, for uninstalling.
enum Restore {
    static func run(stores: Stores = .standard, limiter: ChargeLimiting = PowerUILimiter()) -> Int32 {
        var settings = stores.loadSettings()
        settings.mode = .off
        settings.topUp = nil
        do {
            try LimitApplier.apply(target: nil, saved: settings.savedOptimizedCharging, to: limiter, save: {
                settings.savedOptimizedCharging = $0
            })
            if !stores.isFirstRun { try stores.save(settings) }
            print("Normal charging restored.")
            return 0
        } catch {
            print("Couldn't restore normal charging: \(error.localizedDescription)")
            print("Turn the limit off in System Settings > Battery > (i) next to Charging.")
            return 1
        }
    }
}
