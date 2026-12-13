import PixelCapCore
import SwiftUI

/// How AUTO learns, with the numbers it's working from right now.
struct NerdsView: View {
    enum Page: String, CaseIterable { case numbers, graphs }

    var insight: Insight
    var charts: UsageCharts?
    var glow: Glow
    @State var page = Page.numbers
    var back: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            PixelTabs(items: Page.allCases, selected: page, title: { $0.rawValue.uppercased() }, glow: glow) { page = $0 }
                .padding(.horizontal, 20)
            switch page {
            case .numbers: numbers
            case .graphs: if let charts { GraphsPage(charts: charts, glow: glow) }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var numbers: some View {
        VStack(alignment: .leading, spacing: 0) {
            note("NO NEURAL NET. JUST YOUR PAST DAYS AND SOME MATHS.")
            step("1 WATCH")
            row("UNPLUGGED STRETCHES") { number("\(insight.stretches)") }
            row("BIGGEST DROP") { number(percent(insight.biggestDrop)) }
            step("2 COMPARE")
            days("WEEKDAYS", insight.weekdays, of: LimitPlanner.weekdaysNeeded)
            days("WEEKEND DAYS", insight.weekendDays, of: LimitPlanner.weekendDaysNeeded)
            step("3 DECIDE")
            row("MOST DAYS USE") { number(percent(insight.usual)) }
            row("\(insight.dayName) ROUTINE") { number(percent(insight.routine)) }
            row("SAFETY RESERVE") { number(percent(LimitPlanner.reserve)) }
            row("AUTO'S PICK", highlighted: true) { number(percent(insight.plan.limit)) }
            Spacer(minLength: 0)
            note("IT LOOKS 12 HOURS AHEAD. NOTHING LEAVES THIS MAC.")
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 16)
    }

    private var header: some View {
        HStack(spacing: 4) {
            Button(action: back) {
                PixelArt(rows: ["...#", "..##", ".##.", "##..", ".##.", "..##", "...#"], cell: 2)
                    .foregroundStyle(glow.main)
                    .frame(width: 36, height: 44)
            }
            .buttonStyle(PressDown())
            .accessibilityLabel("Back")
            Text("FOR THE NERDS").font(Theme.font(16, bold: true)).tracking(-1).foregroundStyle(Theme.text)
            Spacer()
        }
        .padding(.leading, 8)
        .frame(height: 44)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(Theme.font(12)).foregroundStyle(Theme.textMuted).lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func step(_ title: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Theme.line.frame(height: 2)
            Text(title).font(Theme.font(12, bold: true)).foregroundStyle(glow.main)
        }
        .padding(.top, 12)
        .padding(.bottom, 4)
        .accessibilityAddTraits(.isHeader)
    }

    private func row(_ title: String, highlighted: Bool = false, @ViewBuilder value: () -> some View) -> some View {
        HStack {
            Text(title).font(Theme.font(12)).foregroundStyle(highlighted ? Theme.text : Theme.textMuted)
            Spacer()
            value().foregroundStyle(highlighted ? glow.main : Theme.text)
        }
        .frame(height: 25)
        .accessibilityElement(children: .combine)
    }

    /// One block per day still needed before AUTO starts planning.
    private func days(_ title: String, _ seen: Int, of needed: Int) -> some View {
        row(title) {
            HStack(spacing: 8) {
                HStack(spacing: 2) {
                    ForEach(0..<needed, id: \.self) { ($0 < seen ? glow.main : Theme.track).frame(width: 6, height: 12) }
                }
                Text(seen < needed ? "\(seen)/\(needed)" : "READY").font(Theme.font(12)).frame(width: 46, alignment: .trailing)
            }
        }
    }

    private func number(_ text: String) -> some View { PixelNumber(text: text, cell: 1.5) }
    private func percent(_ value: Int?) -> String { value.map { "\($0)%" } ?? "--" }
}
