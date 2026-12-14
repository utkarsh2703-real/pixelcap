import PixelCapCore
import SwiftUI

/// How AUTO learns, with the numbers it's working from right now. Laid out from
/// Design/Concepts/nerds-numbers.png and nerds-graphs.png.
struct NerdsView: View {
    enum Page: String, CaseIterable { case numbers, graphs }

    var insight: Insight
    var charts: UsageCharts?
    var tabIndicatorOverride: (left: CGFloat, right: CGFloat)? = nil
    var blendOverride: CGFloat? = nil
    var barGrowthOverride: CGFloat? = nil
    var back: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State var page: Page
    @State private var blend: CGFloat
    @State private var blendTrack: Motion.Track?
    @State private var barGrowth: CGFloat

    init(insight: Insight, charts: UsageCharts? = nil, page: Page = .numbers,
         tabIndicatorOverride: (left: CGFloat, right: CGFloat)? = nil,
         blendOverride: CGFloat? = nil, barGrowthOverride: CGFloat? = nil,
         back: @escaping () -> Void) {
        self.insight = insight
        self.charts = charts
        self.tabIndicatorOverride = tabIndicatorOverride
        self.blendOverride = blendOverride
        self.barGrowthOverride = barGrowthOverride
        self.back = back
        _page = State(initialValue: page)
        let initialBlend = blendOverride ?? (page == .graphs ? 1 : 0)
        _blend = State(initialValue: initialBlend)
        _barGrowth = State(initialValue: barGrowthOverride ?? (page == .graphs ? 1 : 0))
    }

    /// Always cyan, to match the lights in the lab.
    private let glow = Glow(.holding)

    var body: some View {
        let activeBlend = blendOverride ?? blend
        let activeGrowth = barGrowthOverride ?? barGrowth
        VStack(alignment: .leading, spacing: 0) {
            header
            if let lab = Art.image(Art.lab) {
                Image(nsImage: lab).resizable().frame(width: 320, height: 78).accessibilityHidden(true)
            }
            PixelTabs(items: Page.allCases, selected: page, title: { $0.rawValue.uppercased() }, glow: glow,
                      height: 32, bold: true, durationMs: Motion.labTabMs, indicatorOverride: tabIndicatorOverride) { selectPage($0) }
                .padding(.horizontal, 18)
                .padding(.top, 9)
            ZStack(alignment: .topLeading) {
                if activeBlend < 1 || page == .numbers {
                    numbers
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .background(Theme.bg)
                        .allowsHitTesting(page == .numbers)
                }
                if let charts {
                    GraphsPage(charts: charts, glow: glow, barGrowth: activeGrowth)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .background(Theme.bg)
                        .compositingGroup()
                        .opacity(Double(min(max(activeBlend, 0), 1)))
                        .allowsHitTesting(page == .graphs)
                        .accessibilityHidden(page != .graphs)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .onChange(of: reduceMotion) { _, reduced in
            guard reduced else { return }
            blendTrack = nil
            blend = page == .graphs ? 1 : 0
            barGrowth = page == .graphs ? 1 : 0
        }
    }

    private func selectPage(_ target: Page) {
        guard target != page else { return }
        page = target
        let dest = target == .graphs ? 1.0 : 0.0
        if reduceMotion {
            blendTrack = nil
            blend = CGFloat(dest)
            barGrowth = target == .graphs ? 1 : 0
            return
        }
        let current = blendTrack?.value() ?? Double(blend)
        let remaining = abs(dest - current)
        let duration = Motion.seconds(Motion.labTabMs) * remaining
        blendTrack = Motion.Track(from: current, to: dest, startedAt: .now, duration: duration)

        if target == .graphs {
            withAnimation(Motion.curve(seconds: duration)) {
                blend = 1
            } completion: {
                if page == .graphs && blend == 1 { blendTrack = nil }
            }
            if barGrowth < 1 {
                withAnimation(Motion.curve(Motion.graphEntryMs)) { barGrowth = 1 }
            }
        } else {
            withAnimation(Motion.curve(seconds: duration)) {
                blend = 0
            } completion: {
                if page == .numbers && blend == 0 {
                    barGrowth = 0
                    blendTrack = nil
                }
            }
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
