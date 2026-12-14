import PixelCapCore
import SwiftUI

struct PressDown: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        FeedbackHost(isPressed: configuration.isPressed) { _, press, reduceMotion in
            configuration.label
                .offset(y: reduceMotion ? 0 : Motion.snap(2 * press))
        }
    }
}

/// Drives independent hover (60 ms) and press (40/80 ms) weights while keeping
/// the button's outer hit box stationary.
struct FeedbackStyle<Rendered: View>: ButtonStyle {
    @ViewBuilder var render: (_ hover: CGFloat, _ press: CGFloat, _ reduceMotion: Bool) -> Rendered

    func makeBody(configuration: Configuration) -> some View {
        FeedbackHost(isPressed: configuration.isPressed, render: render)
    }
}

private struct FeedbackHost<Rendered: View>: View {
    var isPressed: Bool
    @ViewBuilder var render: (_ hover: CGFloat, _ press: CGFloat, _ reduceMotion: Bool) -> Rendered

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hoverWeight: CGFloat = 0
    @State private var pressWeight: CGFloat = 0

    var body: some View {
        AnimatableScalar(value: isEnabled ? hoverWeight : 0) { hover in
            AnimatableScalar(value: isEnabled ? pressWeight : 0) { press in
                render(hover, press, reduceMotion)
            }
        }
        .contentShape(Rectangle())
        .onHover { inside in
            guard isEnabled else { hoverWeight = 0; return }
            let target: CGFloat = inside ? 1 : 0
            if reduceMotion {
                hoverWeight = target
            } else {
                withAnimation(Motion.curve(inside ? Motion.hoverInMs : Motion.hoverOutMs)) { hoverWeight = target }
            }
        }
        .onChange(of: isPressed) { _, pressed in
            guard isEnabled else { pressWeight = 0; return }
            let target: CGFloat = pressed ? 1 : 0
            if reduceMotion {
                pressWeight = target
            } else {
                withAnimation(Motion.curve(pressed ? Motion.pressMs : Motion.releaseMs)) { pressWeight = target }
            }
        }
        .onChange(of: isEnabled) { _, enabled in
            guard !enabled else { return }
            hoverWeight = 0
            pressWeight = 0
        }
        .onChange(of: reduceMotion) { _, reduced in
            guard reduced else { return }
            hoverWeight = hoverWeight > 0 ? 1 : 0
            pressWeight = isPressed && isEnabled ? 1 : 0
        }
    }
}

private struct AnimatableScalar<Content: View>: View, Animatable {
    var value: CGFloat
    var content: (CGFloat) -> Content

    var animatableData: CGFloat {
        get { value }
        set { value = newValue }
    }

    var body: some View { content(value) }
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
    var fillOverride: CGFloat? = nil
    var capOverride: CGFloat? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meterPhase) private var meterPhase
    @State private var displayedFill: CGFloat
    @State private var displayedCap: CGFloat
    @State private var openingDeadline: Date?

    init(percent: Int?, limit: Int?, glow: Glow, fillOverride: CGFloat? = nil, capOverride: CGFloat? = nil) {
        self.percent = percent
        self.limit = limit
        self.glow = glow
        self.fillOverride = fillOverride
        self.capOverride = capOverride
        _displayedFill = State(initialValue: Motion.meterFillWidth(percent: percent))
        _displayedCap = State(initialValue: Motion.limitLocalX(limit))
    }

    private var targetFill: CGFloat { Motion.meterFillWidth(percent: percent) }
    private var targetCap: CGFloat { Motion.limitLocalX(limit) }
    private var activeFill: CGFloat { fillOverride ?? (meterPhase == .capturingOpen ? 0 : displayedFill) }
    private var activeCap: CGFloat { capOverride ?? displayedCap }

    var body: some View {
        ZStack {
            MeterTrackLayer(capX: activeCap)
            MeterFillLayer(fillWidth: activeFill, glow: glow)
            MeterMarkerLayer(capX: activeCap)
        }
        .frame(height: 28)
        .onAppear {
            if meterPhase == .capturingOpen {
                displayedFill = 0
                openingDeadline = nil
            } else {
                displayedFill = targetFill
            }
            displayedCap = targetCap
        }
        .onChange(of: meterPhase) { _, phase in
            switch phase {
            case .capturingOpen:
                openingDeadline = nil
                displayedFill = 0
            case .openingFill(let deadline):
                if reduceMotion {
                    openingDeadline = nil
                    displayedFill = targetFill
                } else {
                    openingDeadline = deadline
                    let remaining = max(0, deadline.timeIntervalSinceNow)
                    withAnimation(Motion.curve(seconds: remaining)) { displayedFill = targetFill }
                }
            case .settled:
                openingDeadline = nil
                if displayedFill != targetFill {
                    if reduceMotion || percent == nil {
                        displayedFill = targetFill
                    } else {
                        withAnimation(Motion.curve(Motion.batteryLiveMs)) { displayedFill = targetFill }
                    }
                }
            }
        }
        .onChange(of: percent) { _, newValue in
            guard meterPhase != .capturingOpen else { return }
            let target = Motion.meterFillWidth(percent: newValue)
            if newValue == nil || reduceMotion {
                openingDeadline = nil
                displayedFill = target
            } else if let deadline = openingDeadline, deadline > Date() {
                withAnimation(Motion.curve(seconds: deadline.timeIntervalSinceNow)) { displayedFill = target }
            } else {
                openingDeadline = nil
                withAnimation(Motion.curve(Motion.batteryLiveMs)) { displayedFill = target }
            }
        }
        .onChange(of: limit) { _, newValue in
            let target = Motion.limitLocalX(newValue)
            if reduceMotion {
                displayedCap = target
            } else {
                withAnimation(Motion.curve(Motion.limitTravelMs)) { displayedCap = target }
            }
        }
        .onChange(of: reduceMotion) { _, reduced in
            guard reduced else { return }
            openingDeadline = nil
            displayedFill = meterPhase == .capturingOpen ? 0 : targetFill
            displayedCap = targetCap
        }
        .accessibilityElement()
        .accessibilityLabel("Battery")
        .accessibilityValue(percent.map { "\($0)%" } ?? "unknown")
    }

    fileprivate static func segmentPath(width: CGFloat, bar: CGRect) -> Path {
        var segments = Path()
        for index in 0..<20 {
            let (left, right) = Motion.meterSegment(index: index, width: width)
            segments.addRect(CGRect(x: left, y: bar.minY, width: right - left, height: bar.height))
        }
        return segments
    }
}

private struct MeterTrackLayer: View, Animatable {
    var capX: CGFloat

    var animatableData: CGFloat {
        get { capX }
        set { capX = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let bar = CGRect(x: 0, y: 5, width: size.width, height: 18)
            context.clip(to: BatteryMeter.segmentPath(width: size.width, bar: bar))
            context.fill(Path(bar), with: .color(Theme.track))
            let snappedCap = Motion.snap(capX)
            if snappedCap < size.width {
                context.drawLayer { layer in
                    layer.clip(to: Path(CGRect(x: snappedCap, y: bar.minY, width: size.width - snappedCap, height: bar.height)))
                    var stripes = Path()
                    // Anchored at local x = 0 (panel x = 20) so the hatch never slides as the cap moves.
                    for x in stride(from: CGFloat(-20), to: size.width + 20, by: 7) {
                        stripes.move(to: CGPoint(x: x, y: bar.maxY))
                        stripes.addLine(to: CGPoint(x: x + bar.height, y: bar.minY))
                    }
                    layer.stroke(stripes, with: .color(Theme.stripe), lineWidth: 2)
                }
            }
        }
        .allowsHitTesting(false)
    }
}

private struct MeterFillLayer: View, Animatable {
    var fillWidth: CGFloat
    var glow: Glow

    var animatableData: CGFloat {
        get { fillWidth }
        set { fillWidth = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let charge = max(0, Motion.snap(fillWidth))
            guard charge > 0 else { return }
            let bar = CGRect(x: 0, y: 5, width: size.width, height: 18)
            context.clip(to: BatteryMeter.segmentPath(width: size.width, bar: bar))
            context.fill(Path(CGRect(x: 0, y: bar.minY, width: charge, height: bar.height)), with: .color(glow.main))
            context.fill(Path(CGRect(x: 0, y: bar.maxY - 3, width: charge, height: 3)), with: .color(glow.shade))
        }
        .allowsHitTesting(false)
    }
}

private struct MeterMarkerLayer: View, Animatable {
    var capX: CGFloat

    var animatableData: CGFloat {
        get { capX }
        set { capX = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let snappedCap = Motion.snap(capX)
            guard snappedCap < size.width else { return }
            context.clip(to: Path(CGRect(origin: .zero, size: size)))
            context.fill(Path(CGRect(x: snappedCap - 4, y: 0, width: 8, height: size.height)), with: .color(Theme.bg))
            context.fill(Path(CGRect(x: snappedCap - 2, y: 0, width: 4, height: size.height)), with: .color(Theme.text))
        }
        .allowsHitTesting(false)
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

    private struct Slab: InsettableShape {
        var insetAmount: CGFloat = 0

        func inset(by amount: CGFloat) -> Slab {
            Slab(insetAmount: insetAmount + amount)
        }

        func path(in rect: CGRect) -> Path {
            let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
            let cut = max(0, 5 - insetAmount * 0.4142)
            return Path { path in
                path.addLines([
                    CGPoint(x: r.minX + cut, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY - cut),
                    CGPoint(x: r.maxX - cut, y: r.maxY), CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.minX, y: r.minY + cut),
                ])
                path.closeSubpath()
            }
        }
    }

    var body: some View {
        let outlined = toppingUp && isEnabled
        Button(action: action) { EmptyView() }
            .buttonStyle(FeedbackStyle { hover, press, reduceMotion in
                let active = Motion.RGB.mix(glow.mainRGB, glow.shadeRGB, t: press)
                let dy = reduceMotion ? 0 : Motion.snap(2 * press)
                HStack(spacing: 9) {
                    if !toppingUp { Bolt().frame(width: 13, height: 18) }
                    HStack(alignment: .center, spacing: 3) {
                        Text(toppingUp ? "CANCEL TOP UP" : "TOP UP TO 100").font(Theme.font(16, bold: true)).fixedSize()
                        if !toppingUp { PixelArt(rows: PixelNumber.glyphs["%"]!, cell: 2) }
                    }
                }
                .foregroundStyle(!isEnabled ? Theme.textMuted.opacity(0.6) : outlined ? active : Theme.ink)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background {
                    if outlined {
                        Slab().fill(active)
                        Slab().fill(Theme.bg).padding(2)
                    } else {
                        Slab().fill(isEnabled ? active : Theme.track)
                    }
                }
                .overlay {
                    if isEnabled && hover > 0 {
                        Slab().strokeBorder(Theme.text.opacity(Double(hover)), lineWidth: 1)
                    }
                }
                .offset(y: dy)
            })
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
        Button(action: action) { EmptyView() }
            .buttonStyle(FeedbackStyle { hover, press, reduceMotion in
                let dy = reduceMotion ? 0 : Motion.snap(2 * press)
                let hoveredBg = Motion.RGB.blend(Theme.wellRGB, Theme.trackRGB, t: hover)
                let bg = isEnabled ? Motion.RGB.mix(hoveredBg, Theme.lineRGB, t: press) : Theme.well
                let glyph = isEnabled ? Motion.RGB.mix(glow.mainRGB, Theme.textRGB, t: press) : Theme.line
                PixelArt(rows: rows, cell: 2)
                    .foregroundStyle(glyph)
                    .frame(width: 36, height: 28)
                    .background(bg)
                    .offset(y: dy)
            })
            .accessibilityLabel(label)
    }
}

struct PixelToggle: View {
    var title: String
    var isOn: Bool
    var glow: Glow
    var action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) { EmptyView() }
            .buttonStyle(FeedbackStyle { hover, press, reduceMotion in
                let dy = reduceMotion ? 0 : Motion.snap(2 * press)
                let hoveredText = Motion.RGB.blend(Theme.textRGB, glow.mainRGB, t: hover)
                let textColor = Motion.RGB.mix(hoveredText, Theme.textRGB, t: press)
                let rowBg = MenuRowColors.background(hover: hover, press: press)
                HStack {
                    Text(title).font(Theme.font(12)).foregroundStyle(textColor)
                    Spacer()
                    ToggleSwitch(progress: isOn ? 1 : 0, glow: glow)
                        .animation(reduceMotion ? nil : Motion.curve(Motion.toggleTravelMs), value: isOn)
                }
                .offset(y: dy)
                .frame(height: 32)
                .background(rowBg)
            })
            .accessibilityLabel(title)
            .accessibilityValue(isOn ? "on" : "off")
            .accessibilityAddTraits(.isToggle)
    }
}

private struct ToggleSwitch: View, Animatable {
    var progress: CGFloat
    var glow: Glow

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let p = min(max(progress, 0), 1)
            let x = Motion.snap(18 * p)
            let thumb = Motion.RGB.mix(Theme.textMutedRGB, glow.mainRGB, t: p)
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Theme.track))
            context.fill(Path(CGRect(x: x, y: 0, width: 14, height: size.height)), with: .color(thumb))
        }
        .frame(width: 32, height: 14)
    }
}

enum MenuRowColors {
    static func background(hover: CGFloat, press: CGFloat) -> Color {
        guard hover > 0 || press > 0 else { return .clear }
        let hoveredBg = Motion.RGB.blend(Theme.bgRGB, Theme.wellRGB, t: hover)
        return Motion.RGB.mix(hoveredBg, Theme.trackRGB, t: press)
    }

    static func text(hover: CGFloat, press: CGFloat, glow: Glow) -> Color {
        let hovered = Motion.RGB.blend(Theme.textRGB, glow.mainRGB, t: hover)
        return Motion.RGB.mix(hovered, Theme.textRGB, t: press)
    }
}
