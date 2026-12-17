import AppKit
import PixelCapCore
import SwiftUI

/// Pure presentation logic for Findings (Routine & Habits) and milestone banners.
/// Every string and condition comes from Design/Phase2/copy.md.
enum FindingsCopy {
    static let weekdayNames = ["SUNDAY", "MONDAY", "TUESDAY", "WEDNESDAY", "THURSDAY", "FRIDAY", "SATURDAY"]

    static func weekdayName(_ weekday: Int) -> String {
        guard weekday >= 1 && weekday <= 7 else { return "" }
        return weekdayNames[weekday - 1]
    }

    static func hourText(_ hour: Int) -> String {
        let normalized = ((hour % 24) + 24) % 24
        return Plan.clock(normalized)
    }

    static func unplugTimeText(_ minute: Int) -> String {
        let normalized = ((minute % 1440) + 1440) % 1440
        let hour = normalized / 60
        let min = normalized % 60
        let h12 = hour % 12 == 0 ? 12 : hour % 12
        let meridiem = hour < 12 ? "AM" : "PM"
        return String(format: "%d:%02d%@", h12, min, meridiem)
    }

    static func unpluggedDurationText(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0" }
        let rounded = floor(seconds / 60.0 + 0.5)
        guard rounded < Double(Int.max) else { return "0" }
        let totalMinutes = Int(rounded)
        if totalMinutes == 0 { return "0" }
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        return String(format: "%dH %02dM", hours, minutes)
    }

    static func pointsLabel(_ points: Int) -> String {
        points == 1 ? "1 POINT" : "\(points) POINTS"
    }

    static func trendText(_ trend: UsageFindings.Change.Trend) -> String {
        switch trend {
        case .more: "MORE"
        case .less: "LESS"
        case .steady: "STEADY"
        }
    }

    static func milestoneText(_ milestone: LearningMilestone) -> String {
        switch milestone {
        case .weekdaysHalfway: "WEEKDAYS HALFWAY"
        case .weekdaysReady: "WEEKDAYS LEARNED"
        case .weekendHalfway: "WEEKENDS HALFWAY"
        case .weekendReady: "WEEKENDS LEARNED"
        case .routineFound: "ROUTINE FOUND"
        }
    }

    /// Measures exact rendered width using Silkscreen at `size` pt.
    static func measureWidth(_ text: String, size: CGFloat = 12, bold: Bool = false) -> CGFloat {
        let name = bold ? "Silkscreen-Bold" : "Silkscreen-Regular"
        let font = NSFont(name: name, size: size) ?? NSFont.monospacedSystemFont(ofSize: size, weight: bold ? .bold : .regular)
        return ceil((text as NSString).size(withAttributes: [.font: font]).width * 2) / 2
    }

    // MARK: - Routine

    enum AutoReason: Equatable {
        case learning(String, String)
        case single(String)
    }

    struct ProgressRow: Equatable {
        var title: String
        var earned: Int
        var needed: Int
        var isReady: Bool
        var label: String
    }

    enum NextHeavy: Equatable {
        case period(when: String, need: String)
        case covered
        case learning
    }

    enum Busiest: Equatable {
        case days([String])
        case mostlyPluggedIn
        case needMoreDays
    }

    struct Routine: Equatable {
        var limitText: String
        var reason: AutoReason
        var weekdays: ProgressRow
        var weekends: ProgressRow
        var nextHeavy: NextHeavy
        var busiest: Busiest
    }

    static func routine(insight: Insight, findings: UsageFindings, learning: LearningProgress, now: Date, calendar: Calendar) -> Routine {
        let reason: AutoReason = switch insight.plan.reason {
        case .learning: .learning("STILL LEARNING", "YOUR ROUTINE")
        case .enough: .single("IS ENOUGH TODAY")
        case let .busy(hour): .single("BUSY FROM \(hourText(hour))")
        }

        let weekdays = progressRow(title: "WEEKDAYS", count: learning.weekdays)
        let weekends = progressRow(title: "WEEKENDS", count: learning.weekendDays)
        let bothReady = learning.weekdays.isReady && learning.weekendDays.isReady

        let nextHeavy: NextHeavy
        if let first = findings.heavyPeriods.first {
            let day = relativeDayName(for: first.start, now: now, calendar: calendar)
            let hour = hourText(calendar.component(.hour, from: first.start))
            nextHeavy = .period(when: "\(day) \(hour)", need: "NEEDS ABOUT \(first.need)%")
        } else if bothReady {
            nextHeavy = .covered
        } else {
            nextHeavy = .learning
        }

        let busiest: Busiest
        if !findings.busiest.isEmpty {
            busiest = .days(findings.busiest.prefix(3).map { weekdayName($0.weekday) })
        } else if bothReady {
            busiest = .mostlyPluggedIn
        } else {
            busiest = .needMoreDays
        }

        return Routine(
            limitText: "\(insight.plan.limit)%",
            reason: reason,
            weekdays: weekdays,
            weekends: weekends,
            nextHeavy: nextHeavy,
            busiest: busiest
        )
    }

    static func progressRow(title: String, count: LearningProgress.Count) -> ProgressRow {
        let earned = min(max(count.recorded, 0), count.needed)
        let label = count.isReady ? "READY" : "\(count.recorded)/\(count.needed)"
        return ProgressRow(title: title, earned: earned, needed: count.needed, isReady: count.isReady, label: label)
    }

    static func relativeDayName(for date: Date, now: Date, calendar: Calendar) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "TODAY" }
        let startOfToday = calendar.startOfDay(for: now)
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: startOfToday),
           calendar.isDate(date, inSameDayAs: tomorrow) {
            return "TOMORROW"
        }
        return weekdayName(calendar.component(.weekday, from: date))
    }

    // MARK: - Habits

    enum TypicalRow: Equatable {
        case stillLearning
        case mostlyPluggedIn
        case timeAndMostlyPluggedIn(time: String)
        case values(unplug: String, unplugMuted: Bool, points: String)
    }

    struct AverageDay: Equatable {
        var heading: String
        var values: Values?

        struct Values: Equatable {
            var before: String
            var now: String
            var trend: String
        }
    }

    struct WeekColumn: Equatable {
        var isMissing: Bool
        var pointsUsed: String
        var stretches: String
        var unplugged: String

        static let missing = WeekColumn(isMissing: true, pointsUsed: "--", stretches: "--", unplugged: "--")
    }

    struct Habits: Equatable {
        var weekdays: TypicalRow
        var weekends: TypicalRow
        var averageDay: AverageDay
        var thisWeek: WeekColumn
        var lastWeek: WeekColumn
    }

    static func typicalRow(_ dayType: UsageFindings.DayType?) -> TypicalRow {
        guard let dayType else { return .stillLearning }
        if dayType.typicalUse <= 0 {
            if let minute = dayType.unplugMinute {
                return .timeAndMostlyPluggedIn(time: unplugTimeText(minute))
            }
            return .mostlyPluggedIn
        }
        if let minute = dayType.unplugMinute {
            return .values(unplug: unplugTimeText(minute), unplugMuted: false, points: "\(dayType.typicalUse)")
        }
        return .values(unplug: "NO USUAL TIME", unplugMuted: true, points: "\(dayType.typicalUse)")
    }

    static func averageDay(_ change: UsageFindings.Change?, measure: (String) -> CGFloat = { measureWidth($0) }) -> AverageDay {
        guard let change else {
            return AverageDay(heading: "AVERAGE A DAY", values: nil)
        }
        let beforeWithUnit = pointsLabel(change.before)
        let nowWithUnit = pointsLabel(change.now)
        let overflows = measure(beforeWithUnit) > 92 || measure(nowWithUnit) > 92
        return AverageDay(
            heading: overflows ? "AVERAGE A DAY (POINTS)" : "AVERAGE A DAY",
            values: AverageDay.Values(
                before: overflows ? "\(change.before)" : beforeWithUnit,
                now: overflows ? "\(change.now)" : nowWithUnit,
                trend: trendText(change.trend)
            )
        )
    }

    static func matchedWeeks(_ weeks: [UsageFindings.Week], now: Date, calendar: Calendar) -> (thisWeek: UsageFindings.Week?, lastWeek: UsageFindings.Week?) {
        let thisStart = calendar.dateInterval(of: .weekOfYear, for: now)?.start
        let lastStart = calendar.date(byAdding: .weekOfYear, value: -1, to: now)
            .flatMap { calendar.dateInterval(of: .weekOfYear, for: $0)?.start }
        let thisWeek = thisStart.flatMap { start in weeks.first { $0.start == start } }
        let lastWeek = lastStart.flatMap { start in weeks.first { $0.start == start } }
        return (thisWeek, lastWeek)
    }

    static func weekColumn(_ week: UsageFindings.Week?) -> WeekColumn {
        guard let week else { return .missing }
        return WeekColumn(
            isMissing: false,
            pointsUsed: "\(week.used)",
            stretches: "\(week.stretches)",
            unplugged: unpluggedDurationText(week.unplugged)
        )
    }

    static func habits(findings: UsageFindings, now: Date, calendar: Calendar,
                       measure: (String) -> CGFloat = { measureWidth($0) }) -> Habits {
        let matched = matchedWeeks(findings.weeks, now: now, calendar: calendar)
        return Habits(
            weekdays: typicalRow(findings.weekdays),
            weekends: typicalRow(findings.weekendDays),
            averageDay: averageDay(findings.change, measure: measure),
            thisWeek: weekColumn(matched.thisWeek),
            lastWeek: weekColumn(matched.lastWeek)
        )
    }
}
