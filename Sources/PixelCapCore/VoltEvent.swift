import Foundation

/// Something that just happened, for VOLT to react to.
public enum VoltEvent: Hashable, Sendable {
    case chargerConnected, chargerDisconnected
    /// Charging stopped at a limit below 100%.
    case limitReached(Int)
    /// Fell to the level at which VOLT looks exhausted.
    case batteryLow(Int)
    case topUpStarted, topUpCompleted
    /// Cancelled by the owner, by choosing OFF, or by unplugging.
    case topUpCancelled
    case learned(LearningMilestone)
    /// macOS confirmed a different limit; nil means charging was handed back to it.
    case limitApplied(Int?)
    case updated(to: String)

    /// How long it's worth reacting to. Nothing expires on a timer: old events
    /// are dropped when the next one is taken.
    var lifetime: TimeInterval {
        switch self {
        case .learned, .updated: .infinity
        case .batteryLow, .topUpCompleted, .limitReached: 12 * 3600
        case .chargerConnected, .chargerDisconnected, .topUpStarted, .topUpCancelled, .limitApplied: 10
        }
    }

    /// Lower comes first.
    var rank: Int {
        switch self {
        case .batteryLow: 0
        case .updated: 1
        case .learned: 2
        case .topUpCompleted: 3
        case .limitReached: 4
        case .topUpStarted, .topUpCancelled: 5
        case .chargerConnected, .chargerDisconnected: 6
        case .limitApplied: 7
        }
    }

    /// Whether this makes an earlier, unseen event untrue or out of date.
    func replaces(_ old: VoltEvent) -> Bool {
        switch (self, old) {
        case (.learned, _): self == old
        case (.chargerConnected, .batteryLow), (.chargerDisconnected, .limitReached), (.topUpStarted, .topUpCompleted): true
        case (.topUpCompleted, .topUpStarted), (.topUpCompleted, .topUpCancelled): true
        default: rank == old.rank
        }
    }
}

/// Events the frontend hasn't reacted to yet, so ones that happen while the
/// panel is closed can wait for it to open.
public struct EventQueue: Equatable, Sendable {
    private struct Entry: Equatable, Sendable {
        var event: VoltEvent
        var date: Date
    }

    private var entries: [Entry] = []

    public init() {}

    public var isEmpty: Bool { entries.isEmpty }

    public mutating func add(_ event: VoltEvent, at now: Date) {
        entries.removeAll { event.replaces($0.event) }
        entries.append(Entry(event: event, date: now))
    }

    /// Removes and returns the most important event still worth showing.
    public mutating func take(at now: Date) -> VoltEvent? {
        entries.removeAll { now.timeIntervalSince($0.date) > $0.event.lifetime }
        guard let next = entries.indices.min(by: { entries[$0].event.rank < entries[$1].event.rank }) else { return nil }
        return entries.remove(at: next).event
    }
}

/// Turns repeated battery readings into events, once per real change.
public struct BatteryWatch: Sendable {
    private var last: BatteryInfo?
    /// The limit the battery has been seen charging towards, and the last one
    /// reported as reached since plugging in.
    private var chargingTo: Int?
    private var reached: Int?
    private var low = false

    public init() {}

    /// The first reading only sets the scene. `limit` is the cap in force.
    public mutating func read(_ battery: BatteryInfo, limit: Int?) -> [VoltEvent] {
        var events: [VoltEvent] = []
        if let last, last.onAC != battery.onAC { events.append(battery.onAC ? .chargerConnected : .chargerDisconnected) }

        if !battery.onAC {
            (chargingTo, reached) = (nil, nil)
        } else if let limit, limit < 100 {
            if battery.isCharging, battery.percent < limit {
                chargingTo = limit
            } else if chargingTo == limit, StatusLabel(battery: battery, limit: limit) == .holding {
                // Holding a limit means small top-ups, which aren't news.
                if reached != limit { events.append(.limitReached(limit)) }
                (chargingTo, reached) = (nil, limit)
            }
        }

        if battery.onAC || battery.percent > Pose.lowPercent + UsageHistory.rebound {
            low = false
        } else if !low, battery.percent <= Pose.lowPercent {
            low = true
            if last != nil { events.append(.batteryLow(battery.percent)) }
        }
        last = battery
        return events
    }
}
