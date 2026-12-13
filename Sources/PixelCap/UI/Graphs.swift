import PixelCapCore
import SwiftUI

/// The owner's last four weeks, as the planner sees them.
struct GraphsPage: View {
    var charts: UsageCharts
    var glow: Glow

    private static let weekdays = ["MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN"]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            BarChart(title: "DAILY DROP", bars: charts.days.map { .init(label: $0.label, value: $0.drop) },
                     ticks: [.init(index: 0, text: "4 WEEKS AGO"), .init(index: charts.days.count - 1, text: "TODAY", alignment: .trailing)],
                     line: LimitPlanner.comfortableDrop, glow: glow)
            BarChart(title: "AVERAGE DROP", bars: zip(Self.weekdays, charts.weekdays).map { .init(label: $0, value: $1) },
                     ticks: Self.weekdays.enumerated().map { .init(index: $0, text: String($1.prefix(1)), alignment: .center) },
                     line: LimitPlanner.comfortableDrop, glow: glow)
            BarChart(title: "UNPLUGGED", bars: charts.hours.enumerated().map { .init(label: Plan.clock($0), value: $1) },
                     ticks: [0, 6, 12, 18].map { .init(index: $0, text: Plan.clock($0)) }, unit: "% OF DAYS", glow: glow)
            Spacer(minLength: 0)
            Text("DROPS PAST THE DASHED LINE NEED MORE THAN 80%.")
                .font(Theme.font(12)).foregroundStyle(Theme.textMuted).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 16)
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
    private static let height: CGFloat = 64
    /// Rounded down to half a point, so every bar lands on Retina pixels.
    private var slot: CGFloat { (Self.width / CGFloat(max(bars.count, 1)) * 2).rounded(.down) / 2 }

    private var peak: Bar? { bars.filter { ($0.value ?? 0) > 0 }.max { $0.value! < $1.value! } }

    private var readout: String {
        if let hovered, bars.indices.contains(hovered) {
            let bar = bars[hovered]
            return bar.value.map { "\(bar.label): \($0)\(unit)" } ?? "\(bar.label): NO DATA"
        }
        return peak.map { "TOP \($0.label): \($0.value!)\(unit)" } ?? "NO DATA YET"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).foregroundStyle(Theme.text)
                Spacer(minLength: 4)
                Text(readout).foregroundStyle(Theme.textMuted)
            }
            .fixedSize(horizontal: false, vertical: true)
            plot
            ZStack(alignment: .leading) {
                ForEach(ticks, id: \.index) { tick in
                    Text(tick.text).fixedSize()
                        .frame(width: slot, alignment: tick.alignment)
                        .offset(x: slot * CGFloat(tick.index))
                }
            }
            .foregroundStyle(Theme.textMuted)
        }
        .font(Theme.font(12))
        .lineLimit(1)
        .accessibilityElement()
        .accessibilityLabel(title)
        .accessibilityValue(bars.compactMap { bar in bar.value.map { "\(bar.label) \($0)\(unit)" } }.joined(separator: ", "))
    }

    private var plot: some View {
        Canvas { context, size in
            let base = size.height - 2
            func y(_ value: Int) -> CGFloat { base - (base * CGFloat(min(value, 100)) / 100 * 2).rounded() / 2 }
            let barWidth = min(slot - 2, 24)
            for (index, bar) in bars.enumerated() {
                let left = slot * CGFloat(index)
                if index == hovered {
                    context.fill(Path(CGRect(x: left, y: 0, width: slot, height: base)), with: .color(Theme.track))
                }
                guard let value = bar.value else { continue }
                let top = min(y(value), base - 2)
                context.fill(Path(CGRect(x: left + ((slot - barWidth) / 2 * 2).rounded() / 2, y: top, width: barWidth, height: base - top)),
                             with: .color(value > 0 ? glow.main : Theme.stripe))
            }
            context.fill(Path(CGRect(x: 0, y: base, width: size.width, height: 2)), with: .color(Theme.line))
            if let line {
                for x in stride(from: CGFloat(0), to: size.width, by: 8) {
                    context.fill(Path(CGRect(x: x, y: y(line) - 1, width: 4, height: 1)), with: .color(Theme.text))
                }
            }
        }
        .frame(width: Self.width, height: Self.height)
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            if case let .active(point) = phase { hovered = min(max(Int(point.x / slot), 0), bars.count - 1) } else { hovered = nil }
        }
    }
}
