import PixelCapCore
import SwiftUI

/// How AUTO learns, with the numbers it's working from right now. Laid out from
/// Design/Concepts/nerds-numbers.png and nerds-graphs.png.
struct NerdsView: View {
    enum Page: String, CaseIterable { case numbers, graphs }

    var insight: Insight
    var charts: UsageCharts?
    @State var page = Page.numbers
    var back: () -> Void

    /// Always cyan, to match the lights in the lab.
    private let glow = Glow(.holding)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if let lab = Art.image(Art.lab) {
                Image(nsImage: lab).resizable().frame(width: 320, height: 78).accessibilityHidden(true)
            }
            PixelTabs(items: Page.allCases, selected: page, title: { $0.rawValue.uppercased() }, glow: glow, height: 32, bold: true) { page = $0 }
                .padding(.horizontal, 18)
                .padding(.top, 9)
            switch page {
            case .numbers: numbers
            case .graphs: if let charts { GraphsPage(charts: charts, glow: glow) }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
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
