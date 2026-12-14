import PixelCapCore
import SwiftUI

struct PressDown: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .offset(y: configuration.isPressed ? 2 : 0)
    }
}

/// The rooftop, with VOLT standing on it.
struct SceneView: View {
    var daypart: Daypart
    var pose: Pose
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .bottom) {
            backdrop(.night)
            backdrop(.day)
                .opacity(daypart == .day ? 1 : 0)
                .animation(reduceMotion ? nil : .easeInOut(duration: 2), value: daypart)
            if let volt = Art.image(Art.name(pose)) {
                Image(nsImage: volt).resizable().frame(width: 149, height: 149).padding(.bottom, 5)
            }
        }
        .frame(width: 320, height: 152)
        .clipped()
        .accessibilityHidden(true)
    }

    @ViewBuilder private func backdrop(_ part: Daypart) -> some View {
        if let image = Art.image(Art.name(part)) {
            Image(nsImage: image).resizable().frame(width: 320, height: 160).frame(width: 320, height: 152).clipped()
        }
    }
}

/// Twenty segments filled to the exact charge. A white line marks the limit,
/// and the part PixelCap won't charge into is striped.
struct BatteryMeter: View {
    var percent: Int?
    var limit: Int?
    var glow: Glow

    var body: some View {
        Canvas { context, size in
            let bar = CGRect(x: 0, y: 5, width: size.width, height: 18)
            let charge = (size.width * CGFloat(percent ?? 0) / 100 * 2).rounded() / 2
            let cap = limit.flatMap { $0 < 100 ? size.width * CGFloat($0) / 100 : nil }
            var segments = Path()
            for index in 0..<20 {
                let left = ((size.width + 2) / 20 * CGFloat(index) * 2).rounded() / 2
                let right = ((size.width + 2) / 20 * CGFloat(index + 1) * 2).rounded() / 2 - 2
                segments.addRect(CGRect(x: left, y: bar.minY, width: right - left, height: bar.height))
            }
            context.clip(to: segments)
            context.fill(Path(bar), with: .color(Theme.track))

            if let cap {
                context.drawLayer { layer in
                    layer.clip(to: Path(CGRect(x: cap, y: bar.minY, width: size.width - cap, height: bar.height)))
                    var stripes = Path()
                    for x in stride(from: cap - 20, to: size.width + 20, by: 7) {
                        stripes.move(to: CGPoint(x: x, y: bar.maxY))
                        stripes.addLine(to: CGPoint(x: x + bar.height, y: bar.minY))
                    }
                    layer.stroke(stripes, with: .color(Theme.stripe), lineWidth: 2)
                }
            }
            context.fill(Path(CGRect(x: 0, y: bar.minY, width: charge, height: bar.height)), with: .color(glow.main))
            context.fill(Path(CGRect(x: 0, y: bar.maxY - 3, width: charge, height: 3)), with: .color(glow.shade))
        }
        .frame(height: 28)
        .overlay(alignment: .leading) {
            if let limit, limit < 100 {
                Theme.text.frame(width: 4, height: 28)
                    .padding(.horizontal, 2)
                    .background(Theme.bg)
                    .offset(x: 280 * CGFloat(limit) / 100 - 4)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Battery")
        .accessibilityValue(percent.map { "\($0)%" } ?? "unknown")
    }
}

struct Stat: View {
    var title: String
    var value: String

    var body: some View {
        VStack(spacing: 6) {
            Text(title).font(Theme.font(12)).foregroundStyle(Theme.textMuted).fixedSize()
            PixelNumber(text: value, cell: 1.5).foregroundStyle(Theme.text)
        }
        .accessibilityElement(children: .combine)
    }
}

struct ModeTabs: View {
    var mode: Mode
    var glow: Glow
    var indicatorOverride: (left: CGFloat, right: CGFloat)? = nil
    var select: (Mode) -> Void

    var body: some View {
        PixelTabs(items: Mode.allCases, selected: mode, title: { $0.rawValue.uppercased() },
                  glow: glow, durationMs: Motion.modeSlideMs, indicatorOverride: indicatorOverride, select: select)
    }
}

struct PixelTabs<Item: Hashable>: View {
    var items: [Item]
    var selected: Item
    var title: (Item) -> String
    var glow: Glow
    var height: CGFloat = 36
    var bold = false
    var durationMs: Int = Motion.modeSlideMs
    var indicatorOverride: (left: CGFloat, right: CGFloat)? = nil
    var select: (Item) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var selectedIndex: Int { items.firstIndex(of: selected) ?? 0 }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(items, id: \.self) { item in
                let isSelected = item == selected
                Button { select(item) } label: {
                    Text(title(item))
                        .font(Theme.font(12, bold: bold))
                        .foregroundStyle(isSelected ? glow.main : Theme.textMuted)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .frame(height: height)
        .background {
            ZStack {
                Theme.well
                GeometryReader { proxy in
                    let bounds = indicatorOverride ?? Motion.tabBounds(index: selectedIndex, count: items.count, width: proxy.size.width)
                    TabSelectionIndicator(left: bounds.left, right: bounds.right, glow: glow)
                        .animation(reduceMotion || indicatorOverride != nil ? nil : Motion.curve(durationMs), value: selected)
                }
            }
        }
    }
}

private struct TabSelectionIndicator: View, Animatable {
    var left: CGFloat
    var right: CGFloat
    var glow: Glow

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(left, right) }
        set { (left, right) = (newValue.first, newValue.second) }
    }

    var body: some View {
        Canvas { context, size in
            let x0 = Motion.snap(left)
            let x1 = Motion.snap(right)
            let width = max(0, x1 - x0)
            context.fill(Path(CGRect(x: x0, y: 0, width: width, height: size.height)), with: .color(glow.main.opacity(0.22)))
            context.fill(Path(CGRect(x: x0, y: size.height - 3, width: width, height: 3)), with: .color(glow.main))
        }
        .allowsHitTesting(false)
    }
}

/// The main button: a slab with two corners cut off.
struct ActionButton: View {
    var toppingUp: Bool
    var glow: Glow
    var action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    private struct Slab: Shape {
        func path(in r: CGRect) -> Path {
            Path { path in
                path.addLines([
                    CGPoint(x: r.minX + 5, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY - 5),
                    CGPoint(x: r.maxX - 5, y: r.maxY), CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.minX, y: r.minY + 5),
                ])
                path.closeSubpath()
            }
        }
    }

    var body: some View {
        let outlined = toppingUp && isEnabled
        Button(action: action) {
            HStack(spacing: 9) {
                if !toppingUp { Bolt().frame(width: 13, height: 18) }
                HStack(alignment: .center, spacing: 3) {
                    Text(toppingUp ? "CANCEL TOP UP" : "TOP UP TO 100").font(Theme.font(16, bold: true)).fixedSize()
                    if !toppingUp { PixelArt(rows: PixelNumber.glyphs["%"]!, cell: 2) }
                }
            }
            .foregroundStyle(!isEnabled ? Theme.textMuted.opacity(0.6) : outlined ? glow.main : Theme.ink)
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .background {
                if outlined {
                    Slab().fill(glow.main)
                    Slab().fill(Theme.bg).padding(2)
                } else {
                    Slab().fill(isEnabled ? glow.main : Theme.track)
                }
            }
        }
        .buttonStyle(PressDown())
        .accessibilityLabel(toppingUp ? "Cancel top up" : "Top up to 100%")
    }
}

/// A small square button for the limit's minus and plus.
struct StepButton: View {
    var rows: [String]
    var label: String
    var glow: Glow
    var action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    static let minus = [".....", ".....", "#####", ".....", "....."]
    static let plus = ["..#..", "..#..", "#####", "..#..", "..#.."]

    var body: some View {
        Button(action: action) {
            PixelArt(rows: rows, cell: 2)
                .foregroundStyle(isEnabled ? glow.main : Theme.line)
                .frame(width: 36, height: 28)
                .background(Theme.well)
        }
        .buttonStyle(PressDown())
        .accessibilityLabel(label)
    }
}

struct PixelToggle: View {
    var title: String
    var isOn: Bool
    var glow: Glow
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title).font(Theme.font(12)).foregroundStyle(Theme.text)
                Spacer()
                ZStack(alignment: isOn ? .trailing : .leading) {
                    Theme.track
                    (isOn ? glow.main : Theme.textMuted).frame(width: 14)
                }
                .frame(width: 32, height: 14)
            }
            .frame(height: 32)
        }
        .buttonStyle(PressDown())
        .accessibilityLabel(title)
        .accessibilityValue(isOn ? "on" : "off")
        .accessibilityAddTraits(.isToggle)
    }
}
