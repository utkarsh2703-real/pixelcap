import CoreGraphics
import Foundation
import PixelCapCore

/// Pure constants, frame maths and movement rules for Phase 5 moving skies, cape and lab.
/// Numeric values match Design/Phase5/wind-values.json.
enum SceneWind {
    enum Page: Equatable {
        case rooftop
        case lab
    }

    struct Condition: Equatable {
        var activePage: Page?
        var suppressed: Bool
    }

    struct CapeSpec: Equatable {
        var framesCount: Int
        var ticksPerFrame: Int
        var capeBox: CGRect
    }

    struct LabTrack: Equatable {
        var rectPx: CGRect
        var framesCount: Int
        var ticksPerFrame: Int

        var rectPt: CGRect {
            CGRect(
                x: rectPx.origin.x / SceneWind.sourceScale,
                y: rectPx.origin.y / SceneWind.sourceScale,
                width: rectPx.size.width / SceneWind.sourceScale,
                height: rectPx.size.height / SceneWind.sourceScale
            )
        }
    }

    static let ticksPerSecond = 8
    static let tickMs = 1000 / ticksPerSecond
    static let tickDuration: Duration = .milliseconds(tickMs)
    static let cloudPxPerTick = 4
    static let cloudLoopPx = 1280
    static let direction = "left"
    static let capeFramesCount = 6
    static let sourceScale: CGFloat = 2

    static let labCloudPxPerTick = 2
    static let labCape = LabTrack(rectPx: CGRect(x: 198, y: 36, width: 77, height: 58), framesCount: 6, ticksPerFrame: 2)
    static let labBubbles = LabTrack(rectPx: CGRect(x: 383, y: 1, width: 31, height: 41), framesCount: 8, ticksPerFrame: 2)
    static let labWave = LabTrack(rectPx: CGRect(x: 22, y: 84, width: 70, height: 31), framesCount: 8, ticksPerFrame: 1)

    static func capeSpec(for pose: Pose) -> CapeSpec {
        switch pose {
        case .holding:
            CapeSpec(framesCount: capeFramesCount, ticksPerFrame: 2, capeBox: CGRect(x: 15, y: 85, width: 93, height: 96))
        case .charging:
            CapeSpec(framesCount: capeFramesCount, ticksPerFrame: 1, capeBox: CGRect(x: 8, y: 95, width: 84, height: 87))
        case .low:
            CapeSpec(framesCount: capeFramesCount, ticksPerFrame: 3, capeBox: CGRect(x: 7, y: 97, width: 79, height: 96))
        case .hot:
            CapeSpec(framesCount: capeFramesCount, ticksPerFrame: 2, capeBox: CGRect(x: 4, y: 91, width: 66, height: 75))
        }
    }

    /// Leftward cloud offset in native source pixels, wrapping cleanly across `cloudLoopPx`.
    static func cloudOffsetPx(tick: Int, pxPerTick: Int = cloudPxPerTick) -> Int {
        guard pxPerTick > 0, cloudLoopPx > 0 else { return 0 }
        let t = max(tick, 0)
        return ((t % cloudLoopPx) * (pxPerTick % cloudLoopPx)) % cloudLoopPx
    }

    /// Leftward cloud offset in points, snapped to whole device pixels for `scale`.
    static func cloudOffsetPt(tick: Int, pxPerTick: Int = cloudPxPerTick, scale: CGFloat = sourceScale) -> CGFloat {
        let raw = CGFloat(cloudOffsetPx(tick: tick, pxPerTick: pxPerTick)) / sourceScale
        guard scale > 0 else { return raw }
        return floor(raw * scale) / scale
    }

    /// Current frame index for a stepped loop held for `ticksPerFrame` ticks per drawing.
    static func frameIndex(tick: Int, ticksPerFrame: Int, framesCount: Int) -> Int {
        guard ticksPerFrame > 0, framesCount > 0 else { return 0 }
        return (max(tick, 0) / ticksPerFrame) % framesCount
    }

    static func capeFrame(tick: Int, pose: Pose) -> Int {
        let spec = capeSpec(for: pose)
        return frameIndex(tick: tick, ticksPerFrame: spec.ticksPerFrame, framesCount: spec.framesCount)
    }

    static func labFrame(tick: Int, track: LabTrack) -> Int {
        frameIndex(tick: tick, ticksPerFrame: track.ticksPerFrame, framesCount: track.framesCount)
    }

    /// Which scene may advance its clock right now, or nil when all motion must stop.
    static func activePage(
        panelOpen: Bool,
        panelLanded: Bool,
        capturingOpen: Bool,
        windowVisible: Bool,
        reduceMotion: Bool,
        lowPowerMode: Bool,
        nerdsOpen: Bool,
        isPageSliding: Bool,
        hasNerds: Bool
    ) -> Page? {
        guard panelOpen,
              panelLanded,
              !capturingOpen,
              windowVisible,
              !reduceMotion,
              !lowPowerMode,
              !isPageSliding else {
            return nil
        }
        return (nerdsOpen && hasNerds) ? .lab : .rooftop
    }

    /// Shared immutable tick-0 clock for standalone view snapshots.
    @MainActor static let stillTick = WindTick()

    /// Optional test hook for counting SwiftUI body evaluations without adding view state.
    @MainActor static var onViewEvaluated: ((String) -> Void)?
    @MainActor static func recordEval(_ name: String) { onViewEvaluated?(name) }
}

/// One page's integer wind tick. Only the small moving leaf views observe it.
@MainActor
final class WindTick: ObservableObject {
    @Published private(set) var tick: Int

    init(tick: Int = 0) {
        self.tick = tick
    }

    func advance() {
        tick += 1
    }
}

/// Shared 8 Hz clock owned by PanelView. Publishes nothing itself so PanelView never redraws on ticks.
@MainActor
final class WindClock: ObservableObject {
    let rooftop = WindTick()
    let lab = WindTick()

    private var task: Task<Void, Never>?
    private(set) var activePage: SceneWind.Page?
    private let stepDuration: Duration

    var isRunning: Bool { task != nil }

    init(stepDuration: Duration = SceneWind.tickDuration) {
        self.stepDuration = stepDuration
    }

    func update(_ condition: SceneWind.Condition) {
        guard condition.activePage != activePage || (condition.activePage != nil && task == nil) else { return }
        stop()
        guard let page = condition.activePage else { return }
        activePage = page
        let target = page == .rooftop ? rooftop : lab
        let step = stepDuration
        task = Task { @MainActor [weak self, weak target] in
            while !Task.isCancelled {
                try? await Task.sleep(for: step)
                guard !Task.isCancelled, let self, self.activePage == page, let target else { return }
                target.advance()
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        activePage = nil
    }

    deinit {
        task?.cancel()
    }
}
