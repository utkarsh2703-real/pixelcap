import PixelCapCore
import SwiftUI

/// The owner's last four weeks, as the planner sees them.
struct GraphsPage: View {
    var charts: UsageCharts
    var glow: Glow

    private static let weekdays = ["MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN"]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            BarChart(title: "DAILY DROP", bars: charts.days.map { .init(label: $0.label, value: $0.drop) },
                     ticks: [.init(index: 0, text: "4 WEEKS AGO"), .init(index: charts.days.count - 1, text: "TODAY", alignment: .trailing)],
                     line: LimitPlanner.comfortableDrop, glow: glow)
            BarChart(title: "AVERAGE DROP", bars: zip(Self.weekdays, charts.weekdays).map { .init(label: $0, value: $1) },
                     ticks: Self.weekdays.enumerated().map { .init(index: $0, text: String($1.prefix(1)), alignment: .center) },
                     line: LimitPlanner.comfortableDrop, glow: glow)
            BarChart(title: "UNPLUGGED", bars: charts.hours.enumerated().map { .init(label: Plan.clock($0), value: $1) },
                     ticks: [0, 6, 12, 18].map { .init(index: $0, text: Plan.clock($0)) }, unit: "% OF DAYS", glow: glow)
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
    @State var hovered: Int?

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
        .accessibilityElement()
        .accessibilityLabel(title)
        .accessibilityValue(bars.compactMap { bar in bar.value.map { "\(bar.label) \($0)\(unit)" } }.joined(separator: ", "))
    }

    private var plot: some View {
        Canvas { context, size in
            let base = Self.height
            // Edges land on Retina pixels.
            func snap(_ x: CGFloat) -> CGFloat { (x * 2).rounded() / 2 }
            func y(_ value: Int) -> CGFloat { base - (base * CGFloat(min(value, 100)) / 100 * 2).rounded() / 2 }
            let barWidth = min(snap(slot - 2), 26)
            for (index, bar) in bars.enumerated() {
                if index == hovered {
                    context.fill(Path(CGRect(x: snap(slot * CGFloat(index)), y: 0, width: snap(slot), height: base)), with: .color(Theme.track))
                }
                guard let value = bar.value else { continue }
                let top = min(y(value), base - 2)
                context.fill(Path(CGRect(x: snap(slot * (CGFloat(index) + 0.5) - barWidth / 2), y: top, width: barWidth, height: base - top)),
                             with: .color(value > 0 ? glow.main : Theme.line))
            }
            context.fill(Path(CGRect(x: 0, y: base, width: size.width, height: 1.5)), with: .color(Theme.line))
            if let line {
                for x in stride(from: CGFloat(0), to: size.width, by: 8) {
                    context.fill(Path(CGRect(x: x, y: y(line) - 1, width: 4, height: 1)), with: .color(Theme.text))
                }
            }
        }
        .frame(width: Self.width, height: Self.height + 1.5)
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            if case let .active(point) = phase { hovered = min(max(Int(point.x / slot), 0), bars.count - 1) } else { hovered = nil }
        }
    }
}
