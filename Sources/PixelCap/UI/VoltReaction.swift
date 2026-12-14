import CoreGraphics
import PixelCapCore

/// Pure reaction definitions and frame evaluation for Phase 3 VOLT reactions.
/// Numeric values match Design/Phase3/design-spec.md and Design/Phase3/motion-values.json.
enum VoltReaction: CaseIterable, Equatable, Hashable, Sendable {
    case powerStruggle
    case systemUpgrade
    case eureka
    case victory
    case tinyVictory
    case powerSurge
    case tinyPowerSurge

    static let landingDelayMs = 240
    static let maxDurationMs = 1200
    static let sceneRect = CGRect(x: 0, y: 44, width: 320, height: 152)
    static let spriteRestOrigin = CGPoint(x: 85.5, y: 42)
    static let spriteSize = CGSize(width: 149, height: 149)
    static let eurekaBottomMaxPt: CGFloat = 162
    static let minInsetPt: CGFloat = 1

    enum Grid: String, CaseIterable, Equatable, Hashable, Sendable {
        case star, twinkle, chevron, bolt, spark, glint

        var rows: [String] {
            switch self {
            case .star:
                [
                    "....#....",
                    "....#....",
                    "...###...",
                    "..#####..",
                    "#########",
                    "..#####..",
                    "...###...",
                    "....#....",
                    "....#....",
                ]
            case .twinkle:
                [
                    "..#..",
                    "..#..",
                    "#####",
                    "..#..",
                    "..#..",
                ]
            case .chevron:
                [
                    "...##...",
                    "..####..",
                    ".##..##.",
                    "##....##",
                ]
            case .bolt:
                [
                    "....###",
                    "...###.",
                    "..###..",
                    ".###...",
                    "#######",
                    "...###.",
                    "..###..",
                    ".###...",
                    ".##....",
                    ".#.....",
                ]
            case .spark:
                [
                    "#.....#",
                    ".##..#.",
                    "..#....",
                    "....##.",
                    ".##..#.",
                    ".#....#",
                ]
            case .glint:
                [
                    "..#..",
                    "..#..",
                    "#####",
                    "..#..",
                    "..#..",
                ]
            }
        }

        var columns: Int { rows.first?.count ?? 0 }
        var rowCount: Int { rows.count }
        var isGlint: Bool { self == .glint }
        var outlinePt: CGFloat { self == .glint ? 1 : 1.5 }
    }

    struct Key: Equatable, Hashable, Sendable {
        var ms: Double
        var x: CGFloat
        var y: CGFloat

        init(_ ms: Double, _ x: CGFloat, _ y: CGFloat) {
            self.ms = ms
            self.x = x
            self.y = y
        }
    }

    struct EffectSpec: Equatable, Hashable, Sendable {
        var grid: Grid
        var cellPt: CGFloat
        var fromMs: Double
        var untilMs: Double
        var keys: [Key]

        var outlinePt: CGFloat { grid.outlinePt }
        var sizePt: CGSize { CGSize(width: CGFloat(grid.columns) * cellPt, height: CGFloat(grid.rowCount) * cellPt) }
    }

    struct ActiveEffect: Equatable, Sendable {
        var index: Int
        var grid: Grid
        var cellPt: CGFloat
        var outlinePt: CGFloat
        var origin: CGPoint
        var size: CGSize

        var visualBounds: CGRect {
            CGRect(
                x: origin.x - outlinePt,
                y: origin.y - outlinePt,
                width: size.width + outlinePt * 2,
                height: size.height + outlinePt * 2
            )
        }
    }

    struct Frame: Equatable, Sendable {
        var offset: CGPoint
        var effects: [ActiveEffect]
    }

    init?(event: VoltEvent) {
        switch event {
        case .batteryLow: self = .powerStruggle
        case .updated: self = .systemUpgrade
        case .learned: self = .eureka
        case .topUpCompleted: self = .victory
        case .limitReached: self = .tinyVictory
        case .topUpStarted: self = .powerSurge
        case .chargerConnected: self = .tinyPowerSurge
        case .topUpCancelled, .chargerDisconnected, .limitApplied: return nil
        }
    }

    static func eventRank(_ event: VoltEvent) -> Int {
        switch event {
        case .batteryLow: 0
        case .updated: 1
        case .learned: 2
        case .topUpCompleted: 3
        case .limitReached: 4
        case .topUpStarted, .topUpCancelled: 5
        case .chargerConnected, .chargerDisconnected: 6
        case .limitApplied: 7
        }
    }

    var id: String {
        switch self {
        case .powerStruggle: "01"
        case .systemUpgrade: "02"
        case .eureka: "03"
        case .victory: "04"
        case .tinyVictory: "05"
        case .powerSurge: "06"
        case .tinyPowerSurge: "07"
        }
    }

    var rank: Int {
        switch self {
        case .powerStruggle: 0
        case .systemUpgrade: 1
        case .eureka: 2
        case .victory: 3
        case .tinyVictory: 4
        case .powerSurge: 5
        case .tinyPowerSurge: 6
        }
    }

    var durationMs: Int {
        switch self {
        case .powerStruggle: 720
        case .systemUpgrade: 900
        case .eureka: 800
        case .victory: 960
        case .tinyVictory: 480
        case .powerSurge: 420
        case .tinyPowerSurge: 300
        }
    }

    var peakMs: Int {
        switch self {
        case .powerStruggle: 220
        case .systemUpgrade: 560
        case .eureka: 320
        case .victory: 360
        case .tinyVictory: 240
        case .powerSurge: 200
        case .tinyPowerSurge: 160
        }
    }

    static func helmetOrigin(for pose: Pose) -> CGPoint {
        switch pose {
        case .holding: CGPoint(x: 160.5, y: 86.5)
        case .charging: CGPoint(x: 154, y: 90)
        case .low: CGPoint(x: 157.5, y: 106.5)
        case .hot: CGPoint(x: 160, y: 86)
        }
    }

    func spriteKeys(for pose: Pose) -> [Key] {
        switch self {
        case .powerStruggle:
            if pose == .charging {
                [
                    Key(0, 0, 0), Key(120, 0, 1), Key(220, -1, 2), Key(300, 1, 2),
                    Key(380, -1, 1.5), Key(460, 1, 1), Key(580, 0, 0.5), Key(720, 0, 0),
                ]
            } else {
                [
                    Key(0, 0, 0), Key(120, 0, 2), Key(220, -1, 3), Key(300, 1, 3),
                    Key(380, -1, 2.5), Key(460, 1, 2), Key(580, 0, 1), Key(720, 0, 0),
                ]
            }
        case .systemUpgrade:
            [Key(0, 0, 0), Key(900, 0, 0)]
        case .eureka:
            if pose == .charging {
                [
                    Key(0, 0, 0), Key(120, 0, 1), Key(240, 0, 2), Key(320, 0, 2.5),
                    Key(480, 0, 2), Key(640, 0, 1), Key(800, 0, 0),
                ]
            } else {
                [
                    Key(0, 0, 0), Key(120, 0, 1), Key(240, 0, -2), Key(320, 0, -3),
                    Key(480, 0, -3), Key(640, 0, -1), Key(800, 0, 0),
                ]
            }
        case .victory:
            if pose == .charging {
                [
                    Key(0, 0, 0), Key(140, 0, 1), Key(260, 0, 2), Key(360, 0, 3),
                    Key(520, 0, 2), Key(680, 0, 0.5), Key(800, 0, 0.5), Key(960, 0, 0),
                ]
            } else {
                [
                    Key(0, 0, 0), Key(140, 0, 2), Key(260, 0, -3), Key(360, 0, -6),
                    Key(520, 0, -4), Key(680, 0, 1), Key(800, 0, 0.5), Key(960, 0, 0),
                ]
            }
        case .tinyVictory:
            [Key(0, 0, 0), Key(480, 0, 0)]
        case .powerSurge:
            [Key(0, 0, 0), Key(420, 0, 0)]
        case .tinyPowerSurge:
            [Key(0, 0, 0), Key(300, 0, 0)]
        }
    }

    var effects: [EffectSpec] {
        switch self {
        case .powerStruggle:
            [
                EffectSpec(grid: .spark, cellPt: 2, fromMs: 120, untilMs: 460, keys: [
                    Key(120, 69, 122), Key(220, 64, 118), Key(460, 57, 125),
                ]),
                EffectSpec(grid: .spark, cellPt: 1.5, fromMs: 200, untilMs: 580, keys: [
                    Key(200, 240, 109), Key(300, 244, 106), Key(580, 251, 116),
                ]),
            ]
        case .systemUpgrade:
            [
                EffectSpec(grid: .chevron, cellPt: 2, fromMs: 140, untilMs: 780, keys: [
                    Key(140, 63, 94), Key(560, 63, 68), Key(780, 63, 61),
                ]),
                EffectSpec(grid: .chevron, cellPt: 2, fromMs: 140, untilMs: 780, keys: [
                    Key(140, 63, 107), Key(560, 63, 81), Key(780, 63, 74),
                ]),
                EffectSpec(grid: .chevron, cellPt: 2, fromMs: 140, untilMs: 780, keys: [
                    Key(140, 63, 120), Key(560, 63, 94), Key(780, 63, 87),
                ]),
                EffectSpec(grid: .glint, cellPt: 1, fromMs: 480, untilMs: 740, keys: [
                    Key(480, 0, 0),
                ]),
            ]
        case .eureka:
            [
                EffectSpec(grid: .star, cellPt: 2, fromMs: 120, untilMs: 640, keys: [
                    Key(120, 238, 95), Key(320, 241, 77), Key(640, 244, 73),
                ]),
                EffectSpec(grid: .twinkle, cellPt: 1.5, fromMs: 240, untilMs: 560, keys: [
                    Key(240, 260, 94), Key(320, 263, 89), Key(560, 266, 85),
                ]),
            ]
        case .victory:
            [
                EffectSpec(grid: .star, cellPt: 2, fromMs: 140, untilMs: 760, keys: [
                    Key(140, 65, 110), Key(360, 50, 87), Key(760, 41, 83),
                ]),
                EffectSpec(grid: .star, cellPt: 2, fromMs: 140, untilMs: 760, keys: [
                    Key(140, 237, 110), Key(360, 252, 87), Key(760, 261, 83),
                ]),
            ]
        case .tinyVictory:
            [
                EffectSpec(grid: .twinkle, cellPt: 2, fromMs: 100, untilMs: 380, keys: [
                    Key(100, 72, 121), Key(240, 67, 114), Key(380, 65, 113),
                ]),
                EffectSpec(grid: .twinkle, cellPt: 2, fromMs: 100, untilMs: 380, keys: [
                    Key(100, 238, 121), Key(240, 243, 114), Key(380, 245, 113),
                ]),
            ]
        case .powerSurge:
            [
                EffectSpec(grid: .bolt, cellPt: 2, fromMs: 60, untilMs: 350, keys: [
                    Key(60, 66, 117), Key(200, 66, 98), Key(350, 66, 92),
                ]),
                EffectSpec(grid: .bolt, cellPt: 1.5, fromMs: 120, untilMs: 390, keys: [
                    Key(120, 47, 125), Key(200, 47, 113), Key(390, 47, 103),
                ]),
            ]
        case .tinyPowerSurge:
            [
                EffectSpec(grid: .bolt, cellPt: 1.5, fromMs: 50, untilMs: 260, keys: [
                    Key(50, 70, 116), Key(160, 70, 104), Key(260, 70, 99),
                ]),
            ]
        }
    }

    static func frame(reaction: VoltReaction, pose: Pose, elapsedMs: Double) -> Frame {
        let sprite = snappedSample(reaction.spriteKeys(for: pose), at: elapsedMs)
        var visible: [ActiveEffect] = []
        for (index, spec) in reaction.effects.enumerated() {
            guard elapsedMs >= spec.fromMs && elapsedMs < spec.untilMs else { continue }
            let raw = sample(spec.keys, at: elapsedMs)
            let origin: CGPoint
            if spec.grid.isGlint {
                let helmet = helmetOrigin(for: pose)
                origin = CGPoint(
                    x: Motion.snap(helmet.x + sprite.x + raw.x),
                    y: Motion.snap(helmet.y + sprite.y + raw.y)
                )
            } else {
                origin = CGPoint(x: Motion.snap(raw.x), y: Motion.snap(raw.y))
            }
            visible.append(ActiveEffect(
                index: index,
                grid: spec.grid,
                cellPt: spec.cellPt,
                outlinePt: spec.outlinePt,
                origin: origin,
                size: spec.sizePt
            ))
        }
        return Frame(offset: sprite, effects: visible)
    }

    private static func snappedSample(_ keys: [Key], at ms: Double) -> CGPoint {
        let raw = sample(keys, at: ms)
        return CGPoint(x: Motion.snap(raw.x), y: Motion.snap(raw.y))
    }

    private static func sample(_ keys: [Key], at ms: Double) -> CGPoint {
        guard let first = keys.first else { return .zero }
        if ms <= first.ms { return CGPoint(x: first.x, y: first.y) }
        guard let last = keys.last else { return .zero }
        if ms >= last.ms { return CGPoint(x: last.x, y: last.y) }
        for i in 0..<(keys.count - 1) {
            let a = keys[i], b = keys[i + 1]
            if ms <= b.ms {
                let span = b.ms - a.ms
                let t = span > 0 ? (ms - a.ms) / span : 1
                return CGPoint(x: Motion.lerp(a.x, b.x, t), y: Motion.lerp(a.y, b.y, t))
            }
        }
        return CGPoint(x: last.x, y: last.y)
    }
}
