import Foundation

public enum Mode: String, Codable, CaseIterable, Sendable {
    case auto, manual, off
}

public struct TopUp: Codable, Equatable, Sendable {
    /// Unplugging only ends a top up once charging has actually started.
    public var sawCharging: Bool
    public init(sawCharging: Bool = false) { self.sawCharging = sawCharging }
}

public struct Settings: Codable, Equatable, Sendable {
    public static let validLimits = Array(stride(from: 10, through: 100, by: 5))
    public static let currentVersion = 1

    public var version = Settings.currentVersion
    public var mode: Mode
    public private(set) var manualLimit: Int
    public var topUp: TopUp?
    /// Whether Apple's Optimized Battery Charging was on before PixelCap took
    /// control. `nil` means PixelCap isn't in control and has nothing to undo.
    public var savedOptimizedCharging: Bool?
    /// Optional so that settings saved before reminders existed still load.
    public var reminders: Bool?
    public var lastPlugInReminder: Date?
    /// `LearningMilestone`s already celebrated; nil until first checked. Plain
    /// text, so an older version can still load settings that name a newer one.
    public var milestones: [String]?
    /// The version that last ran, to notice an update.
    public var lastVersion: String?

    public enum Invalid: Error, Equatable { case limit(Int), version(Int) }

    public init(mode: Mode = .auto, manualLimit: Int = 80, topUp: TopUp? = nil, savedOptimizedCharging: Bool? = nil) throws {
        guard Self.validLimits.contains(manualLimit) else { throw Invalid.limit(manualLimit) }
        self.mode = mode
        self.manualLimit = manualLimit
        self.topUp = topUp
        self.savedOptimizedCharging = savedOptimizedCharging
    }

    private init() {
        mode = .auto
        manualLimit = 80
    }

    public static let defaults = Settings()

    public mutating func setManualLimit(_ limit: Int) throws {
        guard Self.validLimits.contains(limit) else { throw Invalid.limit(limit) }
        manualLimit = limit
    }

    /// Missing or corrupt data falls back to the defaults.
    public static func load(from data: Data?) -> Settings {
        guard let data,
              let decoded = try? JSONDecoder().decode(Settings.self, from: data),
              decoded.version == currentVersion,
              validLimits.contains(decoded.manualLimit)
        else { return .defaults }
        return decoded
    }
}
