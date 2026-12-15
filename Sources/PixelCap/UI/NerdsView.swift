import PixelCapCore
import SwiftUI

/// How AUTO learns, with Findings, Numbers, and Graphs.
struct NerdsView: View {
    enum Page: String, CaseIterable { case findings, numbers, graphs }

    var insight: Insight
    var findings: UsageFindings?
    var learning: LearningProgress?
    var charts: UsageCharts?
    var now: Date = .now
    var calendar: Calendar = .current
    var lowPowerMode = false
    var shouldAnimateProgress = false
    var onProgressStarted: () -> Void = {}
    var tabIndicatorOverride: (left: CGFloat, right: CGFloat)? = nil
    var outgoingPageOverride: Page? = nil
    var blendOverride: CGFloat? = nil
    var barGrowthOverride: CGFloat? = nil
    var findingsPageOverride: CGFloat? = nil
    var progressRevealOverride: CGFloat? = nil
    var windClock: WindTick? = nil
    var windSuppressed: Bool? = nil
    var fixedWindTick: Int? = nil
    var back: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State var page: Page
    @State private var outgoingPage: Page?
    @State private var blend: CGFloat
    @State private var blendTrack: Motion.Track?
    @State private var barGrowth: CGFloat
    @State private var findingsSubpage: FindingsPage

    init(
        insight: Insight,
        findings: UsageFindings? = nil,
        learning: LearningProgress? = nil,
        charts: UsageCharts? = nil,
        now: Date = .now,
        calendar: Calendar = .current,
        lowPowerMode: Bool = false,
        shouldAnimateProgress: Bool = false,
        onProgressStarted: @escaping () -> Void = {},
        page: Page = .findings,
        findingsSubpage: FindingsPage = .routine,
        tabIndicatorOverride: (left: CGFloat, right: CGFloat)? = nil,
        outgoingPageOverride: Page? = nil,
        blendOverride: CGFloat? = nil,
        barGrowthOverride: CGFloat? = nil,
        findingsPageOverride: CGFloat? = nil,
        progressRevealOverride: CGFloat? = nil,
        windClock: WindTick? = nil,
        windSuppressed: Bool? = nil,
        fixedWindTick: Int? = nil,
        back: @escaping () -> Void
    ) {
        self.insight = insight
        self.findings = findings
        self.learning = learning
        self.charts = charts
        self.now = now
        self.calendar = calendar
        self.lowPowerMode = lowPowerMode
        self.shouldAnimateProgress = shouldAnimateProgress
        self.onProgressStarted = onProgressStarted
        self.tabIndicatorOverride = tabIndicatorOverride
        self.outgoingPageOverride = outgoingPageOverride
        self.blendOverride = blendOverride
        self.barGrowthOverride = barGrowthOverride
        self.findingsPageOverride = findingsPageOverride
        self.progressRevealOverride = progressRevealOverride
        self.windClock = windClock
        self.windSuppressed = windSuppressed
        self.fixedWindTick = fixedWindTick
        self.back = back
        _page = State(initialValue: page)
        _outgoingPage = State(initialValue: outgoingPageOverride)
        _blend = State(initialValue: blendOverride ?? 1)
        _barGrowth = State(initialValue: barGrowthOverride ?? (page == .graphs ? 1 : 0))
        _findingsSubpage = State(initialValue: findingsSubpage)
    }

    /// Always cyan, to match the lights in the lab.
    private let glow = Glow(.holding)

    private var resolvedFindings: UsageFindings {
        findings ?? UsageFindings(history: UsageHistory(), now: now, calendar: calendar)
    }

    private var resolvedLearning: LearningProgress {
        learning ?? LearningProgress(insight, heavyPeriods: resolvedFindings.heavyPeriods)
    }

    var body: some View {
        SceneWind.recordEval("nerds")
        let activeOutgoing = outgoingPageOverride ?? outgoingPage
        let activeBlend = blendOverride ?? blend
        let activeGrowth = barGrowthOverride ?? barGrowth
        let effectiveWindSuppressed = windSuppressed ?? (reduceMotion || lowPowerMode)
        return VStack(alignment: .leading, spacing: 0) {
            header
            LabSceneView(
                clock: windClock ?? SceneWind.stillTick,
                suppressed: effectiveWindSuppressed,
                fixedTick: fixedWindTick
            )
            PixelTabs(items: Page.allCases, selected: page, title: { $0.rawValue.uppercased() }, glow: glow,
                      height: 32, bold: true, durationMs: Motion.labTabMs, indicatorOverride: tabIndicatorOverride) { selectPage($0) }
                .padding(.horizontal, 18)
                .padding(.top, 9)
            ZStack(alignment: .topLeading) {
                if let outgoing = activeOutgoing, outgoing != page, activeBlend < 1 {
                    tabBody(for: outgoing, isActive: false, barGrowth: activeGrowth)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .background(Theme.bg)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                tabBody(for: page, isActive: true, barGrowth: activeGrowth)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(Theme.bg)
                    .compositingGroup()
                    .opacity(activeOutgoing != nil && activeOutgoing != page ? Double(min(max(activeBlend, 0), 1)) : 1)
                    .allowsHitTesting(true)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .clipped()
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .onChange(of: reduceMotion) { _, reduced in
            guard reduced else { return }
            outgoingPage = nil
            blendTrack = nil
            blend = 1
            barGrowth = page == .graphs ? 1 : 0
        }
    }

    @ViewBuilder
    private func tabBody(for tab: Page, isActive: Bool, barGrowth: CGFloat) -> some View {
        switch tab {
        case .findings:
            FindingsView(
                insight: insight,
                findings: resolvedFindings,
                learning: resolvedLearning,
                now: now,
                calendar: calendar,
                lowPowerMode: lowPowerMode,
                isActiveTab: isActive,
                shouldAnimateProgress: shouldAnimateProgress,
                onProgressStarted: onProgressStarted,
                subpage: $findingsSubpage,
                pageSlideOverride: findingsPageOverride,
                progressRevealOverride: progressRevealOverride
            )
        case .numbers:
            numbers
        case .graphs:
            if let charts {
                GraphsPage(charts: charts, glow: glow, barGrowth: barGrowth)
            }
        }
    }

    private func selectPage(_ target: Page) {
        guard target != page else { return }
        if reduceMotion {
            page = target
            outgoingPage = nil
            blendTrack = nil
            blend = 1
            barGrowth = target == .graphs ? 1 : 0
            return
        }
        let now = Date()
        let current = blendTrack?.value(at: now) ?? Double(blend)
        let startBlend: Double
        if target == outgoingPage {
            outgoingPage = page
            startBlend = min(max(1 - current, 0), 1)
        } else {
            outgoingPage = (current < 0.5 ? outgoingPage : nil) ?? page
            startBlend = 0
        }
        page = target
        var snap = Transaction()
        snap.disablesAnimations = true
        withTransaction(snap) {
            blend = CGFloat(startBlend)
        }
        let duration = Motion.seconds(Motion.labTabMs)
        blendTrack = Motion.Track(from: startBlend, to: 1, startedAt: now, duration: duration)

        withAnimation(Motion.curve(seconds: duration)) {
            blend = 1
        } completion: {
            if page == target && blend == 1 {
                outgoingPage = nil
                blendTrack = nil
                if page != .graphs { barGrowth = 0 }
            }
        }
        if target == .graphs && barGrowth < 1 {
            withAnimation(Motion.curve(Motion.graphEntryMs)) { barGrowth = 1 }
        }
    }

    private var header: some View {
        HStack(spacing: 0) {
            Button(action: back) { EmptyView() }
                .buttonStyle(FeedbackStyle { hover, press, reduceMotion in
                    let dy = reduceMotion ? 0 : Motion.snap(2 * press)
                    let hovered = Motion.RGB.blend(glow.mainRGB, Theme.textRGB, t: hover)
                    let color = Motion.RGB.mix(hovered, glow.shadeRGB, t: press)
                    PixelArt(rows: ["...##", "..##.", ".##..", "##...", ".##..", "..##.", "...##"], cell: 2.5)
                        .foregroundStyle(color)
                        .offset(y: dy)
                        .padding(.leading, 18)
                        .frame(width: 39, height: 38, alignment: .leading)
                })
                .accessibilityLabel("Back")
            Text("FOR THE NERDS").font(Theme.font(16, bold: true)).foregroundStyle(Theme.text)
        }
        .frame(height: 38)
    }

    private var numbers: some View {
        VStack(alignment: .leading, spacing: 0) {
            note("NO NEURAL NET. JUST YOUR PAST DAYS\nAND SOME MATHS.").padding(.top, 8).frame(height: 46, alignment: .top)
            step(1, "WATCH")
            row("UNPLUGGED STRETCHES") { value("\(insight.stretches)") }
            row("BIGGEST DROP") { value(percent(insight.biggestDrop)) }.padding(.bottom, 9.5)
            step(2, "COMPARE")
            days("WEEKDAYS", insight.weekdays, of: LimitPlanner.weekdaysNeeded)
            days("WEEKEND DAYS", insight.weekendDays, of: LimitPlanner.weekendDaysNeeded).padding(.bottom, 9.5)
            step(3, "DECIDE")
            row("MOST DAYS USE", height: 20) { value(percent(insight.usual)) }
            row("\(insight.dayName) ROUTINE", height: 20) { value(percent(insight.routine)) }
            row("SAFETY RESERVE", height: 20) { value(percent(LimitPlanner.reserve)) }
            row("AUTO'S PICK", height: 22, highlighted: true) { value(percent(insight.plan.limit)) }
            note("IT LOOKS 12 HOURS AHEAD. YOUR\nHISTORY STAYS ON THIS MAC.").padding(.top, 2)
        }
        .padding(.horizontal, 18)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(Theme.font(12)).foregroundStyle(Theme.textMuted).fixedSize()
    }

    private func step(_ number: Int, _ title: String) -> some View {
        VStack(alignment: .leading, spacing: 7.5) {
            Theme.line.frame(height: 1.5)
            HStack(spacing: 8) {
                Text("\(number)").foregroundStyle(Theme.bg).frame(width: 19, height: 17).background(glow.main)
                Text(title).foregroundStyle(glow.main)
            }
            .font(Theme.font(12, bold: true))
            .frame(height: 17)
        }
        .padding(.bottom, 1.5)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func row(_ title: String, height: CGFloat = 22, highlighted: Bool = false, @ViewBuilder value: () -> some View) -> some View {
        HStack {
            Text(title).font(Theme.font(12, bold: highlighted)).foregroundStyle(highlighted ? Theme.text : Theme.textMuted)
            Spacer()
            value().foregroundStyle(highlighted ? glow.main : Theme.text)
        }
        .frame(height: height)
        .accessibilityElement(children: .combine)
    }

    /// One block per day still needed before AUTO starts planning.
    private func days(_ title: String, _ seen: Int, of needed: Int) -> some View {
        row(title) {
            HStack(spacing: 0) {
                HStack(spacing: 2) {
                    ForEach(0..<needed, id: \.self) { ($0 < seen ? glow.main : Theme.line).frame(width: 7, height: 11.5) }
                }
                Text(seen < needed ? "\(seen)/\(needed)" : "READY").font(Theme.font(12, bold: seen >= needed)).frame(width: 60, alignment: .trailing)
            }
        }
    }

    /// Not bold: Silkscreen's bold "%" looks like a "Z".
    private func value(_ text: String) -> some View { Text(text).font(Theme.font(12)) }
    private func percent(_ value: Int?) -> String { value.map { "\($0)%" } ?? "--" }
}

/// The lab above the tabs on For the Nerds. Only its four small moving views observe the lab clock.
struct LabSceneView: View {
    var clock: WindTick? = nil
    var suppressed: Bool = false
    var fixedTick: Int? = nil

    var body: some View {
        let resolvedClock = clock ?? SceneWind.stillTick
        ZStack(alignment: .topLeading) {
            if let sky = Art.image(Art.labSky) {
                Image(nsImage: sky)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 320, height: 78)
            }
            LabCloudsView(clock: resolvedClock, suppressed: suppressed, fixedTick: fixedTick)
            if let front = Art.image(Art.labFront) {
                Image(nsImage: front)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 320, height: 78)
            }
            LabCropView(
                track: SceneWind.labCape,
                clock: resolvedClock,
                suppressed: suppressed,
                fixedTick: fixedTick,
                imageName: Art.labCapeName
            )
            LabCropView(
                track: SceneWind.labBubbles,
                clock: resolvedClock,
                suppressed: suppressed,
                fixedTick: fixedTick,
                imageName: Art.labBubblesName
            )
            LabCropView(
                track: SceneWind.labWave,
                clock: resolvedClock,
                suppressed: suppressed,
                fixedTick: fixedTick,
                imageName: Art.labWaveName
            )
        }
        .frame(width: 320, height: 78, alignment: .topLeading)
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct LabCloudsView: View {
    @ObservedObject var clock: WindTick
    var suppressed: Bool
    var fixedTick: Int?

    @Environment(\.displayScale) private var displayScale

    var body: some View {
        SceneWind.recordEval("labClouds")
        let tick = fixedTick ?? (suppressed ? 0 : clock.tick)
        let offsetPt = SceneWind.cloudOffsetPt(
            tick: tick,
            pxPerTick: SceneWind.labCloudPxPerTick,
            scale: displayScale
        )
        return Group {
            if let clouds = Art.image(Art.labClouds) {
                HStack(spacing: 0) {
                    Image(nsImage: clouds)
                        .interpolation(.none)
                        .resizable()
                        .frame(width: 640, height: 78)
                    Image(nsImage: clouds)
                        .interpolation(.none)
                        .resizable()
                        .frame(width: 640, height: 78)
                }
                .frame(width: 1280, height: 78, alignment: .leading)
                .offset(x: -offsetPt)
            }
        }
        .frame(width: 320, height: 78, alignment: .topLeading)
        .clipped()
        .animation(nil, value: tick)
    }
}

private struct LabCropView: View {
    var track: SceneWind.LabTrack
    @ObservedObject var clock: WindTick
    var suppressed: Bool
    var fixedTick: Int?
    var imageName: (Int) -> String

    var body: some View {
        SceneWind.recordEval("labCrop")
        let tick = fixedTick ?? (suppressed ? 0 : clock.tick)
        let frame = SceneWind.labFrame(tick: tick, track: track)
        let rect = track.rectPt
        return Group {
            if let image = Art.image(imageName(frame)) {
                Image(nsImage: image)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: rect.width, height: rect.height)
                    .offset(x: rect.minX, y: rect.minY)
            }
        }
        .animation(nil, value: tick)
    }
}
