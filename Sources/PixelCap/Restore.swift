import Foundation
import PixelCapCore

/// `PixelCap --restore`: hands charging back to macOS, for uninstalling.
enum Restore {
    static func run(
        stores: Stores = .standard,
        limiter: ChargeLimiting = PowerUILimiter(),
        helperInstalled: (() -> Bool)? = nil,
        removeHelper: (() throws -> Void)? = nil,
        write: (String) -> Void = { print($0) }
    ) -> Int32 {
        let isInstalled = helperInstalled ?? (limiter is PowerUILimiter ? { HelperClient.isInstalledOnDisk() } : { false })
        let remove = removeHelper ?? (limiter is PowerUILimiter ? { try HelperClient.live.remove() } : {})

        var settings = stores.loadSettings()
        let hadSaved = settings.savedOptimizedCharging != nil
        settings.mode = .off
        settings.topUp = nil
        do {
            try LimitApplier.apply(target: nil, saved: settings.savedOptimizedCharging, force: true, to: limiter, save: {
                settings.savedOptimizedCharging = $0
            })
            if !stores.isFirstRun { try stores.save(settings) }
            write("Normal charging restored.")
            if !hadSaved {
                write("PixelCap couldn't read your earlier Optimized Battery Charging setting; check it in System Settings > Battery > (i) next to Charging.")
            }
        } catch {
            write("Couldn't restore normal charging: \(error.localizedDescription)")
            write("Turn the limit off in System Settings > Battery > (i) next to Charging.")
            if isInstalled() {
                write("The helper is still installed. Remove it by running:")
                write("  \(HelperClient.manualRemovalCommand)")
            }
            return 1
        }

        if isInstalled() {
            do {
                try remove()
                write("Helper removed.")
            } catch {
                write("Couldn't remove helper: \(error.localizedDescription)")
                write("Remove it yourself by running:")
                write("  \(HelperClient.manualRemovalCommand)")
                return 1
            }
        }
        return 0
    }
}
