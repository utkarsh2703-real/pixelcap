import Foundation
import PixelCapBridge
import PixelCapCore

/// Sets the charge limit that macOS itself enforces.
struct PowerUILimiter: ChargeLimiting {
    struct Failure: LocalizedError {
        let errorDescription: String?
    }

    struct Backend: Sendable {
        var isAvailable: @Sendable () throws -> Void
        var isEnableAvailable: @Sendable () -> Bool
        var macOSMajorVersion: @Sendable () -> Int
        var read: @Sendable () throws -> LimiterState
        var setLimitHigh: @Sendable (Int) throws -> Void
        var enableLimit: @Sendable () throws -> Void
        var clearLimit: @Sendable () throws -> Void
        var setOptimized: @Sendable (Bool) throws -> Void

        static let live = Backend(
            isAvailable: { try PowerUILimiter.call { pixelcap_limit_available($0, $1) } },
            isEnableAvailable: { pixelcap_limit_enable_available() },
            macOSMajorVersion: { Int(pixelcap_macos_major_version()) },
            read: {
                var limit: Int32 = 0
                var limitOn = false, optimizedOn = false
                try PowerUILimiter.call { pixelcap_limit_read(&limit, &limitOn, &optimizedOn, $0, $1) }
                return LimiterState(limit: Int(limit), limitOn: limitOn, optimizedOn: optimizedOn)
            },
            setLimitHigh: { limit in try PowerUILimiter.call { pixelcap_limit_set(Int32(limit), $0, $1) } },
            enableLimit: { try PowerUILimiter.call { pixelcap_limit_enable($0, $1) } },
            clearLimit: { try PowerUILimiter.call { pixelcap_limit_clear($0, $1) } },
            setOptimized: { on in try PowerUILimiter.call { pixelcap_optimized_set(on, $0, $1) } }
        )
    }

    let backend: Backend
    let helper: HelperClient

    init(backend: Backend = .live, helper: HelperClient = .live) {
        self.backend = backend
        self.helper = helper
    }

    /// `nil` when the interface is present and unchanged.
    static func unsupportedReason(_ backend: Backend = .live) -> String? {
        do {
            try backend.isAvailable()
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// Limits below 80% require macOS 27 and PowerUI's `enableMCL:`.
    static var lowLimitsSupported: Bool {
        Backend.live.macOSMajorVersion() == 27 && Backend.live.isEnableAvailable()
    }

    var lowLimitsSupported: Bool {
        backend.macOSMajorVersion() == 27 && backend.isEnableAvailable()
    }

    func read() throws -> LimiterState { try backend.read() }

    func setLimit(_ limit: Int) throws {
        guard (10...100).contains(limit) else {
            throw Failure(errorDescription: "limit must be 10 to 100")
        }
        if limit >= LimitPlanner.baseLimit {
            try backend.setLimitHigh(limit)
            return
        }
        guard backend.macOSMajorVersion() == 27 else {
            throw Failure(errorDescription: "limits below 80 require macOS 27")
        }
        guard backend.isEnableAvailable() else {
            throw Failure(errorDescription: "enableMCL: is missing or has changed")
        }
        // Check helper readiness before turning MCL on, so a missing or dead helper doesn't change macOS state.
        switch helper.status() {
        case .ready:
            break
        case .missing:
            throw Failure(errorDescription: "helper is not installed")
        case .wrongVersion(let version):
            throw Failure(errorDescription: "helper version \(version) does not match expected \(HelperClient.expectedVersion)")
        case .failed(let message):
            throw Failure(errorDescription: message)
        }
        if !(try backend.read().limitOn) {
            try backend.enableLimit()
        }
        try helper.setLimit(limit)
    }

    func clearLimit() throws { try backend.clearLimit() }
    func setOptimizedCharging(_ on: Bool) throws { try backend.setOptimized(on) }

    fileprivate static func call(_ body: (UnsafeMutablePointer<CChar>, Int) -> Bool) throws {
        var message = [CChar](repeating: 0, count: 512)
        let ok = message.withUnsafeMutableBufferPointer { body($0.baseAddress!, $0.count) }
        if !ok { throw Failure(errorDescription: String(cString: message)) }
    }
}
