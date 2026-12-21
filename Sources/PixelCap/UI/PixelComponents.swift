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
        // A hidden window may never hear that the pointer left.
        .onReceive(NotificationCenter.default.publisher(for: PanelWindow.didHide)) { _ in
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

struct SceneFadeSnapshot: Equatable {
    var from: TimeOfDay
    var to: TimeOfDay
    var opacity: Double
}

/// The rooftop, with VOLT standing on it.
struct SceneView: View {
    var sceneTime: SceneTime
    var pose: Pose
    var lowPowerMode: Bool = false
    var reduceMotionOverride: Bool? = nil
    var reaction: ActiveReaction? = nil
    var reactionOverride: ReactionSnapshot? = nil
    var fadeOverride: SceneFadeSnapshot? = nil
    var windClock: WindTick = SceneWind.stillTick
    var windSuppressed: Bool = false
    var fixedWindTick: Int? = nil
    var onReactionComplete: (Int) -> Void = { _ in }
    var onFadeChange: ((Bool) -> Void)? = nil

    var body: some View {
        SceneWind.recordEval("scene")
        return ZStack(alignment: .bottom) {
            SceneBackdropHost(
                sceneTime: sceneTime,
                lowPowerMode: lowPowerMode,
                reduceMotionOverride: reduceMotionOverride,
                fadeOverride: fadeOverride,
                windClock: windClock,
                windSuppressed: windSuppressed,
                fixedWindTick: fixedWindTick,
                onFadeChange: onFadeChange
            )
            if let override = reactionOverride {
                VoltReactionLayer(
                    pose: pose,
                    reaction: override.reaction,
                    elapsedMs: override.elapsedMs,
                    windClock: windClock,
                    windSuppressed: windSuppressed,
                    fixedWindTick: fixedWindTick
                )
            } else if let reaction {
                ReactionRunner(
                    pose: pose,
                    active: reaction,
                    windClock: windClock,
                    windSuppressed: windSuppressed,
                    fixedWindTick: fixedWindTick,
                    onComplete: onReactionComplete
                )
                .id(reaction.id)
            } else {
                VoltSpriteView(
                    pose: pose,
                    clock: windClock,
                    suppressed: windSuppressed,
                    fixedTick: fixedWindTick
                )
            }
        }
        .frame(width: 320, height: 152, alignment: .bottom)
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Owns backdrop fade state so VOLT, reactions and banners are untouched while the sky changes.
private struct SceneBackdropHost: View {
    private struct ActiveFade: Equatable {
        var id: Int
        var from: TimeOfDay
        var to: TimeOfDay
    }

    var sceneTime: SceneTime
    var lowPowerMode: Bool
    var reduceMotionOverride: Bool?
    var fadeOverride: SceneFadeSnapshot?
    var windClock: WindTick
    var windSuppressed: Bool
    var fixedWindTick: Int?
    var onFadeChange: ((Bool) -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.panelLanded) private var panelLanded
    @Environment(\.meterPhase) private var meterPhase
    @Environment(\.panelSession) private var session
    @State private var activeFade: ActiveFade?
    @State private var nextFadeID = 0

    private var effectiveReduceMotion: Bool { reduceMotionOverride ?? reduceMotion }
    private var canFade: Bool {
        sceneTime.fades && panelLanded && meterPhase != .capturingOpen && !effectiveReduceMotion && !lowPowerMode
    }

    var body: some View {
        ZStack {
            if let override = fadeOverride {
                SceneFadeView(
                    outgoing: override.from,
                    incoming: override.to,
                    opacity: override.opacity,
                    windClock: windClock,
                    windSuppressed: windSuppressed,
                    fixedWindTick: fixedWindTick
                )
            } else if let fade = activeFade, fade.to == sceneTime.time, canFade {
                SceneFadeRunner(
                    fade: fade,
                    windClock: windClock,
                    windSuppressed: windSuppressed,
                    fixedWindTick: fixedWindTick
                ) { finishedID in
                    finishFade(id: finishedID)
                }
                .id(fade.id)
            } else {
                SceneBackdrop(
                    time: sceneTime.time,
                    windClock: windClock,
                    windSuppressed: windSuppressed,
                    fixedWindTick: fixedWindTick
                )
            }
        }
        .onChange(of: sceneTime.time) { oldTime, newTime in
            guard oldTime != newTime else { return }
            if canFade {
                let wasFading = activeFade != nil
                nextFadeID += 1
                activeFade = ActiveFade(id: nextFadeID, from: oldTime, to: newTime)
                if !wasFading { onFadeChange?(true) }
            } else {
                cancelFade()
            }
        }
        .onChange(of: canFade) { _, allowed in
            if !allowed { cancelFade() }
        }
        .onReceive(NotificationCenter.default.publisher(for: PanelWindow.didHide)) { note in
            guard session?.window == nil || note.object as AnyObject? === session?.window else { return }
            cancelFade()
        }
        .onDisappear {
            cancelFade()
        }
    }

    private func finishFade(id: Int) {
        guard activeFade?.id == id else { return }
        var snap = Transaction()
        snap.disablesAnimations = true
        withTransaction(snap) { activeFade = nil }
        onFadeChange?(false)
    }

    private func cancelFade() {
        guard activeFade != nil else { return }
        var snap = Transaction()
        snap.disablesAnimations = true
        withTransaction(snap) { activeFade = nil }
        onFadeChange?(false)
    }

    private struct SceneFadeRunner: View {
        var fade: ActiveFade
        var windClock: WindTick
        var windSuppressed: Bool
        var fixedWindTick: Int?
        var onComplete: (Int) -> Void

        @State private var opacity: Double = 0
        @State private var started = false

        var body: some View {
            SceneFadeView(
                outgoing: fade.from,
                incoming: fade.to,
                opacity: opacity,
                windClock: windClock,
                windSuppressed: windSuppressed,
                fixedWindTick: fixedWindTick
            )
                .onAppear {
                    guard !started else { return }
                    started = true
                    let runID = fade.id
                    withAnimation(Motion.sceneFade()) {
                        opacity = 1
                    } completion: {
                        onComplete(runID)
                    }
                }
        }
    }
}

private struct SceneFadeView: View, Animatable {
    var outgoing: TimeOfDay
    var incoming: TimeOfDay
    var opacity: Double
    var windClock: WindTick
    var windSuppressed: Bool
    var fixedWindTick: Int?

    var animatableData: Double {
        get { opacity }
        set { opacity = newValue }
    }

    var body: some View {
        ZStack {
            SceneBackdrop(
                time: outgoing,
                windClock: windClock,
                windSuppressed: windSuppressed,
                fixedWindTick: fixedWindTick
            )
            SceneBackdrop(
                time: incoming,
                windClock: windClock,
                windSuppressed: windSuppressed,
                fixedWindTick: fixedWindTick
            )
            // Flatten sky + clouds + city before opacity so the old city never shows through.
            .compositingGroup()
            .opacity(opacity)
        }
    }
}

struct SceneBackdrop: View {
    var time: TimeOfDay
    var windClock: WindTick = SceneWind.stillTick
    var windSuppressed: Bool = false
    var fixedWindTick: Int? = nil

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let sky = Art.image(Art.skyName(time)) {
                Image(nsImage: sky)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 320, height: 160)
            }
            RooftopCloudsView(
                time: time,
                clock: windClock,
                suppressed: windSuppressed,
                fixedTick: fixedWindTick
            )
            if let city = Art.image(Art.cityName(time)) {
                Image(nsImage: city)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 320, height: 160)
            }
        }
        .frame(width: 320, height: 160)
        .frame(width: 320, height: 152)
        .clipped()
    }
}

/// Only this view observes the rooftop clock for the drifting cloud strip.
private struct RooftopCloudsView: View {
    var time: TimeOfDay
    @ObservedObject var clock: WindTick
    var suppressed: Bool
    var fixedTick: Int?

    @Environment(\.displayScale) private var displayScale

    var body: some View {
        SceneWind.recordEval("rooftopClouds")
        let tick = fixedTick ?? (suppressed ? 0 : clock.tick)
        let offsetPt = SceneWind.cloudOffsetPt(tick: tick, scale: displayScale)
        return Group {
            if let clouds = Art.image(Art.cloudsName(time)) {
                HStack(spacing: 0) {
                    Image(nsImage: clouds)
                        .interpolation(.none)
                        .resizable()
                        .frame(width: 640, height: 160)
                    Image(nsImage: clouds)
                        .interpolation(.none)
                        .resizable()
                        .frame(width: 640, height: 160)
                }
                .frame(width: 1280, height: 160, alignment: .leading)
                .offset(x: -offsetPt)
            }
        }
        .frame(width: 320, height: 160, alignment: .topLeading)
        .clipped()
        .animation(nil, value: tick)
    }
}

/// Only this view observes the rooftop clock for VOLT's flying cape.
struct VoltSpriteView: View {
    var pose: Pose
    @ObservedObject var clock: WindTick
    var suppressed: Bool = false
    var fixedTick: Int? = nil

    var body: some View {
        SceneWind.recordEval("voltSprite")
        let tick = fixedTick ?? (suppressed ? 0 : clock.tick)
        let frame = SceneWind.capeFrame(tick: tick, pose: pose)
        return Group {
            if let volt = Art.image(Art.name(pose, frame: frame)) {
                Image(nsImage: volt)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 149, height: 149)
            }
        }
        .padding(.bottom, 5)
        .animation(nil, value: tick)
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

}

// Shapes rather than Canvas: macOS sets aside tens of megabytes to animate one.

/// The segments, cut to the part between `from` and `to`.
private struct MeterSegments: Shape {
    var from: CGFloat = 0
    var to: CGFloat
    var y: CGFloat = 5
    var height: CGFloat = 18

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(from, to) }
        set { (from, to) = (newValue.first, newValue.second) }
    }

    func path(in rect: CGRect) -> Path {
        let start = Motion.snap(from), end = Motion.snap(to)
        return Path { path in
            for index in 0..<20 {
                let segment = Motion.meterSegment(index: index, width: rect.width)
                let left = max(segment.left, start), right = min(segment.right, end)
                if left < right { path.addRect(CGRect(x: left, y: y, width: right - left, height: height)) }
            }
        }
    }
}

private struct MeterTrackLayer: View {
    var capX: CGFloat

    /// Fixed in place, so the stripes don't slide as the limit moves.
    private struct Stripes: Shape {
        func path(in rect: CGRect) -> Path {
            Path { path in
                for x in stride(from: CGFloat(-20), to: rect.width + 20, by: 7) {
                    path.move(to: CGPoint(x: x, y: 23))
                    path.addLine(to: CGPoint(x: x + 18, y: 5))
                }
            }
        }
    }

    var body: some View {
        ZStack {
            MeterSegments(to: 1000).fill(Theme.track)
            Stripes().stroke(Theme.stripe, lineWidth: 2)
                .clipShape(MeterSegments(from: capX, to: 1000))
        }
        .allowsHitTesting(false)
    }
}

private struct MeterFillLayer: View {
    var fillWidth: CGFloat
    var glow: Glow

    var body: some View {
        ZStack {
            MeterSegments(to: fillWidth).fill(glow.main)
            MeterSegments(to: fillWidth, y: 20, height: 3).fill(glow.shade)
        }
        .allowsHitTesting(false)
    }
}

private struct MeterMarkerLayer: View {
    var capX: CGFloat

    private struct Line: Shape {
        var x: CGFloat
        var width: CGFloat

        var animatableData: CGFloat {
            get { x }
            set { x = newValue }
        }

        func path(in rect: CGRect) -> Path {
            let centre = Motion.snap(x)
            guard centre < rect.width else { return Path() }
            return Path(CGRect(x: centre - width / 2, y: 0, width: width, height: rect.height).intersection(rect))
        }
    }

    var body: some View {
        ZStack {
            Line(x: capX, width: 8).fill(Theme.bg)
            Line(x: capX, width: 4).fill(Theme.text)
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
        SceneWind.recordEval("pixelTabs")
        return HStack(spacing: 0) {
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
                    let edges = Motion.tabEdges(count: items.count, width: proxy.size.width)
                    TabSelectionIndicator(
                        fractionalIndex: CGFloat(selectedIndex),
                        edges: edges,
                        overrideBounds: indicatorOverride,
                        glow: glow
                    )
                    .animation(reduceMotion || indicatorOverride != nil ? nil : Motion.curve(durationMs), value: selected)
                }
            }
        }
    }
}

private struct TabSelectionIndicator: View {
    var fractionalIndex: CGFloat
    var edges: [CGFloat]
    var overrideBounds: (left: CGFloat, right: CGFloat)?
    var glow: Glow

    private struct Cell: Shape {
        var fractionalIndex: CGFloat
        var edges: [CGFloat]
        var overrideBounds: (left: CGFloat, right: CGFloat)?
        var height: CGFloat?

        var animatableData: CGFloat {
            get { fractionalIndex }
            set { fractionalIndex = newValue }
        }

        func path(in rect: CGRect) -> Path {
            let bounds = overrideBounds ?? Motion.tabIndicatorBounds(fractionalIndex: fractionalIndex, edges: edges)
            let x = Motion.snap(bounds.left), height = height ?? rect.height
            return Path(CGRect(x: x, y: rect.height - height, width: max(0, Motion.snap(bounds.right) - x), height: height))
        }
    }

    var body: some View {
        ZStack {
            Cell(fractionalIndex: fractionalIndex, edges: edges, overrideBounds: overrideBounds).fill(glow.main.opacity(0.22))
            Cell(fractionalIndex: fractionalIndex, edges: edges, overrideBounds: overrideBounds, height: 3).fill(glow.main)
        }
        .allowsHitTesting(false)
    }
}

/// The main button: a slab with two corners cut off.
struct ActionButton: View {
    var title: String?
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
                    if title == nil && !toppingUp { Bolt().frame(width: 13, height: 18) }
                    HStack(alignment: .center, spacing: 3) {
                        Text(title ?? (toppingUp ? "CANCEL TOP UP" : "TOP UP TO 100")).font(Theme.font(16, bold: true)).fixedSize()
                        if title == nil && !toppingUp { PixelArt(rows: PixelNumber.glyphs["%"]!, cell: 2) }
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
            .accessibilityLabel(title ?? (toppingUp ? "Cancel top up" : "Top up to 100%"))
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
        ZStack(alignment: .leading) {
            Theme.track
            Motion.RGB.mix(Theme.textMutedRGB, glow.mainRGB, t: progress).frame(width: 14).offset(x: Motion.snap(18 * progress))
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
