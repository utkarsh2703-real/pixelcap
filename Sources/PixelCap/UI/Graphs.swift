import PixelCapCore
import SwiftUI

/// The owner's last four weeks, as the planner sees them.
struct GraphsPage: View {
    var charts: UsageCharts
    var glow: Glow
    var barGrowth: CGFloat = 1

    private static let weekdays = ["MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN"]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            BarChart(title: "DAILY DROP", bars: charts.days.map { .init(label: $0.label, value: $0.drop) },
                     ticks: [.init(index: 0, text: "4 WEEKS AGO"), .init(index: charts.days.count - 1, text: "TODAY", alignment: .trailing)],
                     line: LimitPlanner.comfortableDrop, glow: glow, growth: barGrowth)
            BarChart(title: "AVERAGE DROP", bars: zip(Self.weekdays, charts.weekdays).map { .init(label: $0, value: $1) },
                     ticks: Self.weekdays.enumerated().map { .init(index: $0, text: String($1.prefix(1)), alignment: .center) },
                     line: LimitPlanner.comfortableDrop, glow: glow, growth: barGrowth)
            BarChart(title: "UNPLUGGED", bars: charts.hours.enumerated().map { .init(label: Plan.clock($0), value: $1) },
                     ticks: [0, 6, 12, 18].map { .init(index: $0, text: Plan.clock($0)) }, unit: "% OF DAYS", glow: glow, growth: barGrowth)
            Text("DROPS PAST THE DASHED LINE NEED\nMORE THAN 80%.")
                .font(Theme.font(12)).foregroundStyle(Theme.textMuted).fixedSize()
        }
        .padding(.horizontal, 18)
        .padding(.top, 11.5)
    }
}

/// Bars from 0 to 100%. The corner shows the bar under the pointer, or the tallest.
struct BarChart: View {
    struct Bar {
        var label: String
        /// Nil when nothing was recorded, which leaves a gap; 0 leaves a stub.
        var value: Int?
    }

    struct Tick {
        var index: Int
        var text: String
        var alignment = Alignment.leading
    }

    var title: String
    var bars: [Bar]
    var ticks: [Tick]
    var line: Int?
    var unit = "%"
    var glow: Glow
    var growth: CGFloat = 1
    var highlightOpacityOverride: CGFloat? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.panelSession) private var session
    @State var hovered: Int?
    @State private var highlightedSlot: Int?
    @State private var highlightOpacity: CGFloat

    init(title: String, bars: [Bar], ticks: [Tick], line: Int? = nil, unit: String = "%", glow: Glow,
         hovered: Int? = nil, growth: CGFloat = 1, highlightOpacityOverride: CGFloat? = nil) {
        self.title = title
        self.bars = bars
        self.ticks = ticks
        self.line = line
        self.unit = unit
        self.glow = glow
        self.growth = growth
        self.highlightOpacityOverride = highlightOpacityOverride
        _hovered = State(initialValue: hovered)
        _highlightedSlot = State(initialValue: hovered)
        _highlightOpacity = State(initialValue: highlightOpacityOverride ?? (hovered == nil ? 0 : 1))
    }

    private static let width: CGFloat = 280
    /// Room for a 100% bar, above a 1.5-point baseline.
    private static let height: CGFloat = 55
    private var slot: CGFloat { Self.width / CGFloat(max(bars.count, 1)) }

    private var peak: Bar? { bars.filter { ($0.value ?? 0) > 0 }.max { $0.value! < $1.value! } }

    private var readout: String {
        if let hovered, bars.indices.contains(hovered) {
            let bar = bars[hovered]
            return bar.value.map { "\(bar.label): \($0)\(unit)" } ?? "\(bar.label): NO DATA"
        }
        return peak.map { "TOP \($0.label): \($0.value!)\(unit)" } ?? "NO DATA YET"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(title).font(Theme.font(12, bold: true)).foregroundStyle(Theme.text)
                Spacer(minLength: 4)
                Text(readout).foregroundStyle(Theme.textMuted)
            }
            .frame(height: 20.5, alignment: .top)
            plot.padding(.leading, 2)
            ZStack(alignment: .leading) {
                ForEach(ticks, id: \.index) { tick in
                    Text(tick.text).fixedSize()
                        .frame(width: slot, alignment: tick.alignment)
                        .offset(x: slot * CGFloat(tick.index))
                }
            }
            .foregroundStyle(Theme.textMuted)
            .padding(.leading, 2)
            .padding(.top, 2)
        }
        .frame(height: 102.5, alignment: .top)
        .font(Theme.font(12))
        .lineLimit(1)
        .onChange(of: reduceMotion) { _, reduced in
            guard reduced else { return }
            highlightOpacity = hovered == nil ? 0 : 1
            if hovered == nil { highlightedSlot = nil }
        }
        .onReceive(NotificationCenter.default.publisher(for: PanelWindow.didHide)) { note in
            guard session?.window == nil || note.object as AnyObject? === session?.window else { return }
            hovered = nil
            highlightedSlot = nil
            highlightOpacity = 0
        }
        .accessibilityElement()
        .accessibilityLabel(title)
        .accessibilityValue(bars.compactMap { bar in bar.value.map { "\(bar.label) \($0)\(unit)" } }.joined(separator: ", "))
    }

    private var plot: some View {
        ZStack {
            ChartHighlightLayer(slotIndex: highlightedSlot, count: bars.count, opacity: highlightOpacityOverride ?? highlightOpacity)
            ChartBarsLayer(bars: bars, growth: growth, glow: glow)
            ChartAxesLayer(line: line)
        }
        .frame(width: Self.width, height: Self.height + 1.5)
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            switch phase {
            case let .active(point):
                let index = Motion.slotIndex(localX: point.x, count: bars.count, plotWidth: Self.width)
                let entering = hovered == nil
                hovered = index
                highlightedSlot = index
                if entering || highlightOpacity < 1 {
                    if reduceMotion {
                        highlightOpacity = 1
                    } else {
                        withAnimation(Motion.curve(Motion.graphHighlightInMs)) { highlightOpacity = 1 }
                    }
                }
            case .ended:
                hovered = nil
                if reduceMotion {
                    highlightOpacity = 0
                    highlightedSlot = nil
                } else {
                    withAnimation(Motion.curve(Motion.graphHighlightOutMs)) {
                        highlightOpacity = 0
                    } completion: {
                        if hovered == nil && highlightOpacity == 0 { highlightedSlot = nil }
                    }
                }
            }
        }
    }
}

private struct ChartHighlightLayer: View, Animatable {
    var slotIndex: Int?
    var count: Int
    var opacity: CGFloat

    var animatableData: CGFloat {
        get { opacity }
        set { opacity = newValue }
    }

    var body: some View {
        Canvas { context, size in
            guard let slotIndex, count > 0, opacity > 0 else { return }
            let slot = size.width / CGFloat(count)
            let base: CGFloat = 55
            let x = Motion.snap(slot * CGFloat(slotIndex))
            let width = Motion.snap(slot)
            context.fill(Path(CGRect(x: x, y: 0, width: width, height: base)), with: .color(Theme.track.opacity(Double(min(max(opacity, 0), 1)))))
        }
        .allowsHitTesting(false)
    }
}

private struct ChartBarsLayer: View, Animatable {
    var bars: [BarChart.Bar]
    var growth: CGFloat
    var glow: Glow

    var animatableData: CGFloat {
        get { growth }
        set { growth = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let g = min(max(growth, 0), 1)
            guard g > 0 else { return }
            let base: CGFloat = 55
            let count = bars.count
            let barWidth = Motion.barWidth(count: count, plotWidth: size.width)
            for (index, bar) in bars.enumerated() {
                guard let fullHeight = Motion.barHeight(value: bar.value, plotHeight: base) else { continue }
                let height = Motion.snap(fullHeight * g)
                guard height > 0 else { continue }
                let x = Motion.barX(index: index, count: count, plotWidth: size.width)
                context.fill(Path(CGRect(x: x, y: base - height, width: barWidth, height: height)),
                             with: .color((bar.value ?? 0) > 0 ? glow.main : Theme.line))
            }
        }
        .allowsHitTesting(false)
    }
}

private struct ChartAxesLayer: View {
    var line: Int?

    var body: some View {
        Canvas { context, size in
            let base: CGFloat = 55
            context.fill(Path(CGRect(x: 0, y: base, width: size.width, height: 1.5)), with: .color(Theme.line))
            if let line {
                let y = base - Motion.snap(base * CGFloat(min(line, 100)) / 100)
                for x in stride(from: CGFloat(0), to: size.width, by: 8) {
                    context.fill(Path(CGRect(x: x, y: y - 1, width: 4, height: 1)), with: .color(Theme.text))
                }
            }
        }
        .allowsHitTesting(false)
    }
}
