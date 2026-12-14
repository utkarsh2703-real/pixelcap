import PixelCapCore
import SwiftUI

enum FindingsPage: String, CaseIterable, Equatable {
    case routine, habits

    var footerLabel: String {
        switch self {
        case .routine: "ROUTINE  1/2"
        case .habits: "HABITS  2/2"
        }
    }
}

/// FINDINGS tab: ROUTINE and HABITS pages with a 180 ms slide/blend and stationary footer.
struct FindingsView: View {
    var insight: Insight
    var findings: UsageFindings
    var learning: LearningProgress
    var now: Date
    var calendar: Calendar
    var lowPowerMode: Bool
    var isActiveTab: Bool
    var shouldAnimateProgress: Bool
    var onProgressStarted: () -> Void = {}
    @Binding var subpage: FindingsPage
    var pageSlideOverride: CGFloat? = nil
    var progressRevealOverride: CGFloat? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pageProgress: CGFloat
    @State private var pageTrack: Motion.Track?
    @State private var progressReveal: CGFloat
    @State private var progressAnimating = false
    @State private var progressStartedHere = false

    private let glow = Glow(.holding)

    init(
        insight: Insight,
        findings: UsageFindings,
        learning: LearningProgress,
        now: Date = .now,
        calendar: Calendar = .current,
        lowPowerMode: Bool = false,
        isActiveTab: Bool = true,
        shouldAnimateProgress: Bool = false,
        onProgressStarted: @escaping () -> Void = {},
        subpage: Binding<FindingsPage>,
        pageSlideOverride: CGFloat? = nil,
        progressRevealOverride: CGFloat? = nil
    ) {
        self.insight = insight
        self.findings = findings
        self.learning = learning
        self.now = now
        self.calendar = calendar
        self.lowPowerMode = lowPowerMode
        self.isActiveTab = isActiveTab
        self.shouldAnimateProgress = shouldAnimateProgress
        self.onProgressStarted = onProgressStarted
        self._subpage = subpage
        self.pageSlideOverride = pageSlideOverride
        self.progressRevealOverride = progressRevealOverride
        _pageProgress = State(initialValue: pageSlideOverride ?? (subpage.wrappedValue == .habits ? 1 : 0))
        _progressReveal = State(initialValue: progressRevealOverride ?? (shouldAnimateProgress && !lowPowerMode ? 0 : 1))
    }

    private var activeProgressReveal: CGFloat {
        if let progressRevealOverride { return progressRevealOverride }
        return progressAnimating ? progressReveal : 1
    }

    var body: some View {
        let routineModel = FindingsCopy.routine(insight: insight, findings: findings, learning: learning, now: now, calendar: calendar)
        let habitsModel = FindingsCopy.habits(findings: findings, now: now, calendar: calendar)
        let activeSlide = pageSlideOverride ?? pageProgress

        VStack(alignment: .leading, spacing: 0) {
            FindingsPageTransition(progress: activeSlide, habitsActive: subpage == .habits) {
                FindingsRoutineBody(model: routineModel, reveal: activeProgressReveal, glow: glow)
            } habits: {
                FindingsHabitsBody(model: habitsModel, glow: glow)
            }
            .padding(.horizontal, 18)

            Theme.line
                .frame(width: 284, height: 1.5)
                .padding(.horizontal, 18)

            FindingsFooter(
                page: subpage,
                glow: glow,
                onPrevious: { switchSubpage(to: .routine) },
                onNext: { switchSubpage(to: .habits) }
            )
            .padding(.horizontal, 18)
            .padding(.top, 3.5)
            .padding(.bottom, 6)
        }
        .frame(width: 320, height: 359, alignment: .topLeading)
        .onAppear {
            startProgressRevealIfNeeded()
        }
        .onChange(of: isActiveTab) { _, active in
            if !active {
                resolveProgressImmediately()
                freezePageTransition()
            } else {
                snapPageToTarget()
            }
        }
        .onChange(of: learning) { _, _ in
            resolveProgressImmediately()
        }
        .onChange(of: lowPowerMode) { _, lowPower in
            if lowPower { resolveProgressImmediately() }
        }
        .onChange(of: reduceMotion) { _, reduced in
            guard reduced else { return }
            resolveProgressImmediately()
            snapPageToTarget()
        }
    }

    private func startProgressRevealIfNeeded() {
        guard progressRevealOverride == nil, shouldAnimateProgress, !progressStartedHere else { return }
        progressStartedHere = true
        onProgressStarted()
        if reduceMotion || lowPowerMode || !isActiveTab || subpage != .routine {
            resolveProgressImmediately()
            return
        }
        progressAnimating = true
        progressReveal = 0
        withAnimation(Motion.linear(Motion.progressFillMs)) {
            progressReveal = 1
        } completion: {
            progressAnimating = false
        }
    }

    private func resolveProgressImmediately() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            progressAnimating = false
            progressReveal = 1
        }
    }

    private func freezePageTransition() {
        let frozen = pageTrack?.value() ?? Double(pageProgress)
        pageTrack = nil
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            pageProgress = CGFloat(frozen)
        }
    }

    private func snapPageToTarget() {
        pageTrack = nil
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            pageProgress = subpage == .habits ? 1 : 0
        }
    }

    private func switchSubpage(to target: FindingsPage) {
        guard target != subpage else { return }
        resolveProgressImmediately()
        subpage = target
        let dest = target == .habits ? 1.0 : 0.0
        if reduceMotion {
            snapPageToTarget()
            return
        }
        let now = Date()
        let full = Motion.seconds(Motion.findingsPageMs)
        let current: Double
        let duration: Double
        if let track = pageTrack {
            current = track.value(at: now)
            let oldRemaining = max(0, track.duration - now.timeIntervalSince(track.startedAt))
            duration = max(0, full - oldRemaining)
        } else {
            current = Double(pageProgress)
            duration = full
        }
        pageTrack = Motion.Track(from: current, to: dest, startedAt: now, duration: duration)
        withAnimation(Motion.curve(seconds: duration)) {
            pageProgress = CGFloat(dest)
        } completion: {
            if (subpage == .habits && pageProgress == 1) || (subpage == .routine && pageProgress == 0) {
                pageTrack = nil
            }
        }
    }
}

private struct FindingsPageTransition<Routine: View, Habits: View>: View, Animatable {
    var progress: CGFloat
    var habitsActive: Bool
    @ViewBuilder var routine: () -> Routine
    @ViewBuilder var habits: () -> Habits

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let p = min(max(Double(progress), 0), 1)
        let slide = Motion.findingsPageSlide(progress: p)
        ZStack(alignment: .topLeading) {
            if p < 1 || !habitsActive {
                routine()
                    .frame(width: 284, height: 316, alignment: .topLeading)
                    .offset(x: slide.routineX)
                    .frame(width: 284, height: 316, alignment: .topLeading)
                    .background(Theme.bg)
                    .clipped()
                    .allowsHitTesting(!habitsActive)
                    .accessibilityHidden(habitsActive)
            }
            if p > 0 || habitsActive {
                habits()
                    .frame(width: 284, height: 316, alignment: .topLeading)
                    .offset(x: slide.habitsX)
                    .frame(width: 284, height: 316, alignment: .topLeading)
                    .background(Theme.bg)
                    .clipped()
                    .compositingGroup()
                    .opacity(habitsActive ? max(slide.habitsOpacity, 0.002) : slide.habitsOpacity)
                    .allowsHitTesting(habitsActive)
                    .accessibilityHidden(!habitsActive)
            }
        }
        .frame(width: 284, height: 316, alignment: .topLeading)
        .clipped()
    }
}

/// Stationary footer for Findings pages (y 478...510).
struct FindingsFooter: View {
    var page: FindingsPage
    var glow: Glow
    var onPrevious: () -> Void
    var onNext: () -> Void

    static let prevChevron = ["...##", "..##.", ".##..", "##...", ".##..", "..##.", "...##"]
    static let nextChevron = ["##...", ".##..", "..##.", "...##", "..##.", ".##..", "##..."]

    var body: some View {
        ZStack(alignment: .topLeading) {
            PagerArrowButton(rows: Self.prevChevron, label: "Previous page", glow: glow, action: onPrevious)
                .disabled(page == .routine)
                .offset(x: 0, y: 0)
            Text(page.footerLabel)
                .font(Theme.font(12))
                .foregroundStyle(Theme.textMuted)
                .lineLimit(1)
                .frame(width: 220, height: 32, alignment: .center)
                .offset(x: 32, y: -0.5)
            PagerArrowButton(rows: Self.nextChevron, label: "Next page", glow: glow, action: onNext)
                .disabled(page == .habits)
                .offset(x: 252, y: 0)
        }
        .frame(width: 284, height: 32, alignment: .topLeading)
        .background(Theme.bg)
    }
}

private struct PagerArrowButton: View {
    var rows: [String]
    var label: String
    var glow: Glow
    var action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) { EmptyView() }
            .buttonStyle(FeedbackStyle { hover, press, reduceMotion in
                let dy = reduceMotion ? 0 : Motion.snap(2 * press)
                let hovered = Motion.RGB.blend(glow.mainRGB, Theme.textRGB, t: hover)
                let activeColor = Motion.RGB.mix(hovered, glow.shadeRGB, t: press)
                PixelGridShape(rows: rows, cell: 2)
                    .fill(isEnabled ? activeColor : Theme.line)
                    .frame(width: 10, height: 14)
                    .offset(y: dy)
                    .frame(width: 32, height: 32, alignment: .center)
            })
            .accessibilityLabel(label)
    }
}

// MARK: - Routine page (viewport local coords: panel x - 18, panel y - 157)

struct FindingsRoutineBody: View {
    var model: FindingsCopy.Routine
    var reveal: CGFloat
    var glow: Glow

    var body: some View {
        ZStack(alignment: .topLeading) {
            sectionHeader("AUTO'S PICK TODAY", markY: 11, textY: 8)
            PixelNumber(text: model.limitText, cell: 3)
                .foregroundStyle(Theme.text)
                .frame(width: 78, height: 27, alignment: .bottomLeading)
                .offset(x: 0, y: 33)
            switch model.reason {
            case let .learning(line1, line2):
                placedText(line1, x: 84, y: 30, w: 200, h: 16, color: Theme.text, align: .trailing)
                placedText(line2, x: 84, y: 46, w: 200, h: 16, color: Theme.text, align: .trailing)
            case let .single(text):
                placedText(text, x: 84, y: 38, w: 200, h: 16, color: Theme.text, align: .trailing)
            }

            divider(y: 71)

            sectionHeader("LEARNING PROGRESS", markY: 83, textY: 80)
            progressRow(model.weekdays, rowY: 104, blocksY: 106)
            progressRow(model.weekends, rowY: 128, blocksY: 130)

            divider(y: 154)

            sectionHeader("NEXT HEAVY PERIOD", markY: 167, textY: 164)
            switch model.nextHeavy {
            case let .period(when, need):
                placedText(when, x: 0, y: 189, w: 137, h: 18, color: Theme.text, align: .leading)
                placedText(need, x: 141, y: 189, w: 143, h: 18, color: Theme.text, align: .trailing)
            case .covered:
                placedText("80% COVERS YOU", x: 0, y: 189, w: 284, h: 18, color: glow.main, align: .leading)
            case .learning:
                placedText("LEARNING YOUR PATTERNS", x: 0, y: 189, w: 284, h: 18, color: Theme.textMuted, align: .leading)
            }

            divider(y: 220)

            sectionHeader("BUSIEST DAYS", markY: 234, textY: 231)
            switch model.busiest {
            case let .days(days):
                ForEach(Array(days.prefix(3).enumerated()), id: \.offset) { index, day in
                    ZStack {
                        Theme.well
                        Text(day)
                            .font(Theme.font(12))
                            .foregroundStyle(Theme.text)
                            .lineLimit(1)
                            .offset(y: -0.5)
                    }
                    .frame(width: 92, height: 32)
                    .offset(x: CGFloat(index) * 96, y: 256)
                }
            case .mostlyPluggedIn:
                placedText("MOSTLY PLUGGED IN", x: 0, y: 256, w: 284, h: 32, color: Theme.textMuted, align: .leading)
            case .needMoreDays:
                placedText("NEED A FEW MORE DAYS", x: 0, y: 256, w: 284, h: 32, color: Theme.textMuted, align: .leading)
            }
        }
        .frame(width: 284, height: 316, alignment: .topLeading)
    }

    @ViewBuilder
    private func sectionHeader(_ title: String, markY: CGFloat, textY: CGFloat) -> some View {
        glow.main
            .frame(width: 3, height: 10)
            .offset(x: 0, y: markY)
        Text(title)
            .font(Theme.font(12, bold: true))
            .foregroundStyle(glow.main)
            .lineLimit(1)
            .frame(width: 275, height: 16, alignment: .leading)
            .offset(x: 9, y: textY - 0.5)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private func progressRow(_ row: FindingsCopy.ProgressRow, rowY: CGFloat, blocksY: CGFloat) -> some View {
        let blocksWidth = CGFloat(row.needed) * 9 + CGFloat(max(row.needed - 1, 0)) * 2
        placedText(row.title, x: 0, y: rowY, w: 84, h: 16, color: Theme.textMuted, align: .leading)
        ProgressBlocksView(total: row.needed, earned: row.earned, reveal: reveal, glow: glow)
            .frame(width: blocksWidth, height: 12)
            .offset(x: 93, y: blocksY)
        placedText(row.label, x: 207, y: rowY, w: 77, h: 16, color: row.isReady ? glow.main : Theme.text, align: .trailing)
    }

    private func divider(y: CGFloat) -> some View {
        Theme.line.frame(width: 284, height: 1.5).offset(x: 0, y: y)
    }

    private func placedText(_ text: String, x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, color: Color, align: Alignment) -> some View {
        Text(text)
            .font(Theme.font(12))
            .foregroundStyle(color)
            .lineLimit(1)
            .frame(width: w, height: h, alignment: align)
            .offset(x: x, y: y - 0.5)
    }
}

/// Progress row drawn with Shapes (not Canvas) so the 240 ms reveal stays lightweight.
struct ProgressBlocksView: View {
    var total: Int
    var earned: Int
    var reveal: CGFloat
    var glow: Glow

    private struct BlocksShape: Shape {
        var total: Int
        var earned: Int
        var reveal: CGFloat
        var litOnly: Bool

        var animatableData: CGFloat {
            get { reveal }
            set { reveal = newValue }
        }

        func path(in rect: CGRect) -> Path {
            let elapsedMs = Double(min(max(reveal, 0), 1)) * Double(Motion.progressFillMs)
            let lit = Motion.progressLitBlocks(earned: min(max(earned, 0), total), elapsedMs: elapsedMs)
            return Path { path in
                for index in 0..<total {
                    let isLit = index < lit
                    guard isLit == litOnly else { continue }
                    path.addRect(CGRect(x: CGFloat(index) * 11, y: 0, width: 9, height: rect.height))
                }
            }
        }
    }

    var body: some View {
        ZStack {
            BlocksShape(total: total, earned: earned, reveal: reveal, litOnly: false).fill(Theme.line)
            BlocksShape(total: total, earned: earned, reveal: reveal, litOnly: true).fill(glow.main)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Habits page (viewport local coords: panel x - 18, panel y - 157)

struct FindingsHabitsBody: View {
    var model: FindingsCopy.Habits
    var glow: Glow

    var body: some View {
        ZStack(alignment: .topLeading) {
            sectionHeader("TYPICAL USE", markY: 9, textY: 6)
            placedText("UNPLUG", x: 81, y: 24, w: 110, h: 16, color: Theme.textMuted, align: .center)
            placedText("POINTS USED", x: 193, y: 24, w: 91, h: 16, color: Theme.textMuted, align: .trailing)
            typicalRow("WEEKDAYS", model.weekdays, y: 43)
            typicalRow("WEEKENDS", model.weekends, y: 63)

            divider(y: 84)

            sectionHeader(model.averageDay.heading, markY: 93, textY: 90)
            placedText("PREVIOUS 3 WEEKS VS LAST 3", x: 0, y: 107, w: 284, h: 16, color: Theme.textMuted, align: .leading)
            if let values = model.averageDay.values {
                placedText("BEFORE", x: 0, y: 125, w: 92, h: 16, color: Theme.textMuted, align: .leading)
                placedText(values.before, x: 0, y: 142, w: 92, h: 16, color: Theme.text, align: .leading)
                placedText("NOW", x: 96, y: 125, w: 92, h: 16, color: Theme.textMuted, align: .center)
                placedText(values.now, x: 96, y: 142, w: 92, h: 16, color: Theme.text, align: .center)
                placedText("TREND", x: 192, y: 125, w: 92, h: 16, color: Theme.textMuted, align: .trailing)
                placedText(values.trend, x: 192, y: 142, w: 92, h: 16, color: glow.main, align: .trailing)
            } else {
                placedText("NEED ABOUT 5 WEEKS OF DATA", x: 0, y: 127, w: 284, h: 28, color: Theme.textMuted, align: .leading)
            }

            divider(y: 163)

            sectionHeader("WEEKLY SUMMARY", markY: 172, textY: 169)
            placedText("THIS WEEK", x: 101, y: 186, w: 89, h: 15, color: Theme.textMuted, align: .trailing)
            placedText("SO FAR", x: 101, y: 201, w: 89, h: 15, color: Theme.textMuted, align: .trailing)
            placedText("LAST WEEK", x: 195, y: 186, w: 89, h: 15, color: Theme.textMuted, align: .trailing)

            weeklyRow("POINTS USED", thisText: model.thisWeek.pointsUsed, lastText: model.lastWeek.pointsUsed, y: 219)
            weeklyRow("STRETCHES", thisText: model.thisWeek.stretches, lastText: model.lastWeek.stretches, y: 239)
            weeklyRow("UNPLUGGED", thisText: model.thisWeek.unplugged, lastText: model.lastWeek.unplugged, y: 259)

            placedText("1 POINT = 1% OF A FULL CHARGE.", x: 0, y: 287, w: 284, h: 20, color: Theme.textMuted, align: .center)
        }
        .frame(width: 284, height: 316, alignment: .topLeading)
    }

    @ViewBuilder
    private func sectionHeader(_ title: String, markY: CGFloat, textY: CGFloat) -> some View {
        glow.main
            .frame(width: 3, height: 10)
            .offset(x: 0, y: markY)
        Text(title)
            .font(Theme.font(12, bold: true))
            .foregroundStyle(glow.main)
            .lineLimit(1)
            .frame(width: 275, height: 16, alignment: .leading)
            .offset(x: 9, y: textY - 0.5)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private func typicalRow(_ title: String, _ row: FindingsCopy.TypicalRow, y: CGFloat) -> some View {
        placedText(title, x: 0, y: y, w: 80, h: 16, color: Theme.text, align: .leading)
        switch row {
        case .stillLearning:
            placedText("STILL LEARNING", x: 81, y: y, w: 203, h: 16, color: Theme.textMuted, align: .trailing)
        case .mostlyPluggedIn:
            placedText("MOSTLY PLUGGED IN", x: 81, y: y, w: 203, h: 16, color: Theme.textMuted, align: .trailing)
        case let .timeAndMostlyPluggedIn(time):
            placedText(time, x: 81, y: y, w: 59, h: 16, color: Theme.text, align: .leading)
            placedText("MOSTLY PLUGGED IN", x: 143, y: y, w: 141, h: 16, color: Theme.textMuted, align: .trailing)
        case let .values(unplug, unplugMuted, points):
            placedText(unplug, x: 81, y: y, w: 110, h: 16, color: unplugMuted ? Theme.textMuted : Theme.text, align: .center)
            placedText(points, x: 193, y: y, w: 91, h: 16, color: glow.main, align: .trailing)
        }
    }

    @ViewBuilder
    private func weeklyRow(_ title: String, thisText: String, lastText: String, y: CGFloat) -> some View {
        placedText(title, x: 0, y: y, w: 100, h: 16, color: Theme.text, align: .leading)
        placedText(thisText, x: 101, y: y, w: 89, h: 16, color: model.thisWeek.isMissing ? Theme.textMuted : glow.main, align: .trailing)
        placedText(lastText, x: 195, y: y, w: 89, h: 16, color: model.lastWeek.isMissing ? Theme.textMuted : Theme.text, align: .trailing)
    }

    private func divider(y: CGFloat) -> some View {
        Theme.line.frame(width: 284, height: 1.5).offset(x: 0, y: y)
    }

    private func placedText(_ text: String, x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, color: Color, align: Alignment) -> some View {
        Text(text)
            .font(Theme.font(12))
            .foregroundStyle(color)
            .lineLimit(1)
            .frame(width: w, height: h, alignment: align)
            .offset(x: x, y: y - 0.5)
    }
}
