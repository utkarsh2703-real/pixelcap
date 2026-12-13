import Foundation
import PixelCapBridge
import PixelCapCore

/// Sets the charge limit that macOS itself enforces.
struct PowerUILimiter: ChargeLimiting {
    struct Failure: LocalizedError {
        let errorDescription: String?
    }

    /// `nil` when the interface is present and unchanged.
    static func unsupportedReason() -> String? {
        do {
            try call { pixelcap_limit_available($0, $1) }
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    func read() throws -> LimiterState {
        var limit: Int32 = 0
        var limitOn = false, optimizedOn = false
        try Self.call { pixelcap_limit_read(&limit, &limitOn, &optimizedOn, $0, $1) }
        return LimiterState(limit: Int(limit), limitOn: limitOn, optimizedOn: optimizedOn)
    }

    func setLimit(_ limit: Int) throws { try Self.call { pixelcap_limit_set(Int32(limit), $0, $1) } }
    func clearLimit() throws { try Self.call { pixelcap_limit_clear($0, $1) } }
    func setOptimizedCharging(_ on: Bool) throws { try Self.call { pixelcap_optimized_set(on, $0, $1) } }

    private static func call(_ body: (UnsafeMutablePointer<CChar>, Int) -> Bool) throws {
        var message = [CChar](repeating: 0, count: 512)
        let ok = message.withUnsafeMutableBufferPointer { body($0.baseAddress!, $0.count) }
        if !ok { throw Failure(errorDescription: String(cString: message)) }
    }
}
