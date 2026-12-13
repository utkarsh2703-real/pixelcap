public struct MenuBarIconModel: Equatable, Sendable {
    public enum Badge: Sendable { case none, bolt, lock }

    public var bars: Int
    public var badge: Badge

    public init(percent: Int, status: StatusLabel) {
        bars = percent <= 0 ? 0 : min(4, (percent - 1) / 25 + 1)
        switch status {
        case .charging: badge = .bolt
        case .holding: badge = .lock
        default: badge = .none
        }
    }
}
