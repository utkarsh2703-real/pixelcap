import PixelCapCore
import SwiftUI

struct ActiveReaction: Equatable {
    var id: Int
    var reaction: VoltReaction
}

struct ReactionSnapshot: Equatable {
    var reaction: VoltReaction
    var elapsedMs: Double
}

/// Renders VOLT with its reaction offset and active pixel-grid effects from a single
/// linear elapsed-millisecond value, so pose changes apply immediately without restarting.
struct VoltReactionLayer: View, Animatable {
    var pose: Pose
    var reaction: VoltReaction
    var elapsedMs: Double
    var windClock: WindTick = SceneWind.stillTick
    var windSuppressed: Bool = false
    var fixedWindTick: Int? = nil

    var animatableData: Double {
        get { elapsedMs }
        set { elapsedMs = newValue }
    }

    var body: some View {
        let frame = VoltReaction.frame(reaction: reaction, pose: pose, elapsedMs: elapsedMs)
        ZStack(alignment: .bottom) {
            VoltSpriteView(
                pose: pose,
                clock: windClock,
                suppressed: windSuppressed,
                fixedTick: fixedWindTick
            )
            .offset(x: frame.offset.x, y: frame.offset.y)
            if !frame.effects.isEmpty {
                ZStack {
                    ReactionEffectsShape(effects: frame.effects, outline: true)
                        .fill(Theme.ink)
                    ReactionEffectsShape(effects: frame.effects, outline: false)
                        .fill(Glow(pose).main)
                }
                .frame(width: 320, height: 152)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
    }
}

/// Drives one reaction's linear elapsed clock inside the scene layer so the rest of the panel
/// does not re-evaluate on animation frames.
struct ReactionRunner: View {
    var pose: Pose
    var active: ActiveReaction
    var windClock: WindTick = SceneWind.stillTick
    var windSuppressed: Bool = false
    var fixedWindTick: Int? = nil
    var onComplete: (Int) -> Void

    @State private var elapsedMs: Double = 0
    @State private var started = false

    var body: some View {
        SceneWind.recordEval("reactionRunner")
        return VoltReactionLayer(
            pose: pose,
            reaction: active.reaction,
            elapsedMs: elapsedMs,
            windClock: windClock,
            windSuppressed: windSuppressed,
            fixedWindTick: fixedWindTick
        )
            .onAppear {
                guard !started else { return }
                started = true
                let runID = active.id
                let target = Double(active.reaction.durationMs)
                let duration = Motion.seconds(active.reaction.durationMs)
                withAnimation(Motion.linear(seconds: duration)) {
                    elapsedMs = target
                } completion: {
                    onComplete(runID)
                }
            }
    }
}

/// Vector shape for all active reaction pixel grids, either expanded outline or solid fill.
struct ReactionEffectsShape: Shape {
    var effects: [VoltReaction.ActiveEffect]
    var outline: Bool

    func path(in _: CGRect) -> Path {
        Path { path in
            for effect in effects {
                let originX = effect.origin.x
                let originY = effect.origin.y - VoltReaction.sceneRect.minY
                let cell = effect.cellPt
                let pad = outline ? effect.outlinePt : 0
                let size = cell + pad * 2
                for (rowIndex, row) in effect.grid.rows.enumerated() {
                    let y = originY + CGFloat(rowIndex) * cell - pad
                    for (colIndex, ch) in row.enumerated() where ch == "#" {
                        let x = originX + CGFloat(colIndex) * cell - pad
                        path.addRect(CGRect(x: x, y: y, width: size, height: size))
                    }
                }
            }
        }
    }
}
