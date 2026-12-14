/// How far AUTO has got, in the planner's own terms.
public struct LearningProgress: Equatable, Sendable {
    public struct Count: Equatable, Sendable {
        /// Recorded days the planner can use now. Can exceed `needed`, and can
        /// fall again, because it only looks back four weeks.
        public var recorded: Int
        public var needed: Int
        public var isReady: Bool { recorded >= needed }
    }

    public var weekdays: Count
    public var weekendDays: Count
    /// Whether heavy use has repeated often enough for AUTO to plan a limit
    /// above 80% for it in the coming week.
    public var hasRoutine: Bool

    public init(_ insight: Insight, heavyPeriods: [HeavyPeriod]) {
        weekdays = Count(recorded: insight.weekdays, needed: LimitPlanner.weekdaysNeeded)
        weekendDays = Count(recorded: insight.weekendDays, needed: LimitPlanner.weekendDaysNeeded)
        hasRoutine = !heavyPeriods.isEmpty
    }

    /// Everything reached so far, in `LearningMilestone` order.
    public var milestones: [LearningMilestone] {
        LearningMilestone.allCases.filter {
            switch $0 {
            case .weekdaysHalfway: weekdays.recorded * 2 >= weekdays.needed
            case .weekdaysReady: weekdays.isReady
            case .weekendHalfway: weekendDays.recorded * 2 >= weekendDays.needed
            case .weekendReady: weekendDays.isReady
            case .routineFound: hasRoutine
            }
        }
    }
}

public enum LearningMilestone: String, CaseIterable, Sendable {
    case weekdaysHalfway, weekdaysReady, weekendHalfway, weekendReady, routineFound
}
