import AppKit
import PixelCapCore
import SwiftUI

/// Shared timing, curves, snapping, and pure geometry for Phase 1 motion.
/// Numeric values match Design/Phase1/motion-values.json.
enum Motion {
    // MARK: - Durations (ms)

    static let genieOpenMs = 260
    static let genieCloseMs = 200
    static let pageSlideMs = 200
    static let labTabMs = 160
    static let hoverInMs = 60
    static let hoverOutMs = 60
    static let pressMs = 40
    static let releaseMs = 80
    static let toggleTravelMs = 80
    static let modeSlideMs = 150
    static let batteryOpenMs = 240
    static let batteryLiveMs = 140
    static let limitTravelMs = 160
    static let glowTransitionMs = 120
    static let glowStepMs = 30
    static let glowSteps = 4
    static let settingsOpenMs = 140
    static let settingsCloseMs = 100
    static let graphEntryMs = 220
    static let graphHighlightInMs = 60
    static let graphHighlightOutMs = 60

    static let standardCurve: (Double, Double, Double, Double) = (0.2, 0, 0.2, 1)
    static let genieCurve: (Double, Double, Double, Double) = (0, 0, 1, 1)
    static let pageSlideDistance: CGFloat = 24
    static let menuHeight: CGFloat = 154
    static let menuDimmerOpacity: Double = 0.35

    static func seconds(_ ms: Int) -> Double { Double(ms) / 1000 }

    static func curve(_ ms: Int) -> Animation {
        curve(seconds: seconds(ms))
    }

    static func curve(seconds: Double) -> Animation {
        let (x1, y1, x2, y2) = standardCurve
        return .timingCurve(x1, y1, x2, y2, duration: max(seconds, 0))
    }

    static func linear(_ ms: Int) -> Animation {
        linear(seconds: seconds(ms))
    }

    static func linear(seconds: Double) -> Animation {
        .linear(duration: max(seconds, 0))
    }

    // MARK: - Snapping & easing

    /// Snaps an edge to the nearest 0.5 pt, with ties rounded toward positive infinity.
    static func snap(_ value: CGFloat) -> CGFloat {
        floor(value * 2 + 0.5) / 2
    }

    static func lerp(_ a: CGFloat, _ b: CGFloat, _ t: Double) -> CGFloat {
        a + (b - a) * CGFloat(t)
    }

    /// Evaluates CSS cubic-bezier(x1, y1, x2, y2) at normalized time `t` in 0...1.
    static func ease(_ t: Double, curve: (Double, Double, Double, Double) = standardCurve) -> Double {
        let x = min(max(t, 0), 1)
        if x == 0 || x == 1 { return x }
        let (x1, y1, x2, y2) = curve
        if x1 == y1 && x2 == y2 { return x }
        func sample(_ a: Double, _ b: Double, _ u: Double) -> Double {
            ((1 - 3 * b + 3 * a) * u + (3 * b - 6 * a)) * u * u + 3 * a * u
        }
        var lo = 0.0
        var hi = 1.0
        for _ in 0..<24 {
            let mid = (lo + hi) * 0.5
            if sample(x1, x2, mid) < x { lo = mid } else { hi = mid }
        }
        return sample(y1, y2, (lo + hi) * 0.5)
    }

    /// Tracks an in-flight scalar transition so interruptions compute exact remaining duration.
    struct Track {
        var from: Double
        var to: Double
        var startedAt: Date
        var duration: Double
        var linear = false

        func value(at now: Date = .now) -> Double {
            guard duration > 0 else { return to }
            let t = min(max(now.timeIntervalSince(startedAt) / duration, 0), 1)
            let eased = linear ? t : Motion.ease(t)
            return from + (to - from) * eased
        }
    }

    // MARK: - Pure geometry

    /// Selector bounds inside a container of `width` pt (panel x = origin + local).
    static func tabBounds(index: Int, count: Int, width: CGFloat) -> (left: CGFloat, right: CGFloat) {
        guard count > 0 else { return (0, 0) }
        let clamped = min(max(index, 0), count - 1)
        let left = snap(width * CGFloat(clamped) / CGFloat(count))
        let right = snap(width * CGFloat(clamped + 1) / CGFloat(count))
        return (left, right)
    }

    /// Mode selector bounds in panel coordinates (x 20...300).
    static func modeBounds(_ mode: Mode) -> (left: CGFloat, right: CGFloat) {
        let index = Mode.allCases.firstIndex(of: mode) ?? 0
        let local = tabBounds(index: index, count: Mode.allCases.count, width: 280)
        return (20 + local.left, 20 + local.right)
    }

    /// Battery meter filled width in local coordinates (0...280).
    static func meterFillWidth(percent: Int?, width: CGFloat = 280) -> CGFloat {
        guard let percent else { return 0 }
        return snap(width * CGFloat(min(max(percent, 0), 100)) / 100)
    }

    /// Battery meter segment bounds in local coordinates.
    static func meterSegment(index: Int, width: CGFloat = 280) -> (left: CGFloat, right: CGFloat) {
        let pitch = (width + 2) / 20
        return (snap(CGFloat(index) * pitch), snap(CGFloat(index + 1) * pitch - 2))
    }

    /// Limit marker center X in local meter coordinates (0...280); nil or 100 maps to `width`.
    static func limitLocalX(_ limit: Int?, width: CGFloat = 280) -> CGFloat {
        guard let limit, limit < 100 else { return width }
        return snap(width * CGFloat(min(max(limit, 0), 100)) / 100)
    }

    /// Limit marker center X in panel coordinates (20...300).
    static func limitPanelX(_ limit: Int?) -> CGFloat {
        20 + limitLocalX(limit)
    }

    /// Page slide offsets and weights for `progress` in 0...1 (0 = main, 1 = nerds).
    static func pageSlide(progress: Double) -> (mainX: CGFloat, mainOpacity: Double, nerdsX: CGFloat, nerdsOpacity: Double) {
        let p = min(max(progress, 0), 1)
        return (snap(-pageSlideDistance * CGFloat(p)), 1 - p, snap(pageSlideDistance * CGFloat(1 - p)), p)
    }

    /// Bar chart geometry.
    static func barWidth(count: Int, plotWidth: CGFloat = 280) -> CGFloat {
        let slot = plotWidth / CGFloat(max(count, 1))
        return min(snap(slot - 2), 26)
    }

    static func barX(index: Int, count: Int, plotWidth: CGFloat = 280) -> CGFloat {
        let slot = plotWidth / CGFloat(max(count, 1))
        let width = barWidth(count: count, plotWidth: plotWidth)
        return snap((CGFloat(index) + 0.5) * slot - width / 2)
    }

    static func barHeight(value: Int?, plotHeight: CGFloat = 55) -> CGFloat? {
        guard let value else { return nil }
        return max(2, snap(plotHeight * CGFloat(min(max(value, 0), 100)) / 100))
    }

    static func slotIndex(localX: CGFloat, count: Int, plotWidth: CGFloat = 280) -> Int {
        guard count > 0 else { return 0 }
        let slot = plotWidth / CGFloat(count)
        return min(max(Int(floor(localX / slot)), 0), count - 1)
    }

    // MARK: - Encoded sRGB colour mixing

    struct RGB: Equatable, Hashable {
        var r: UInt8
        var g: UInt8
        var b: UInt8

        init(_ hex: UInt32) {
            r = UInt8((hex >> 16) & 0xFF)
            g = UInt8((hex >> 8) & 0xFF)
            b = UInt8(hex & 0xFF)
        }

        init(r: UInt8, g: UInt8, b: UInt8) {
            self.r = r
            self.g = g
            self.b = b
        }

        var hexString: String {
            String(format: "#%02X%02X%02X", r, g, b)
        }

        var color: Color {
            Color(.sRGB, red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255)
        }

        /// Discrete 4-step mix (0, 25, 50, 75, 100%) in encoded sRGB, rounding halves up.
        static func steppedMix(_ a: RGB, _ b: RGB, step: Int) -> RGB {
            let s = min(max(step, 0), Motion.glowSteps)
            let inv = Motion.glowSteps - s
            func channel(_ c0: UInt8, _ c1: UInt8) -> UInt8 {
                UInt8((Int(c0) * inv + Int(c1) * s + 2) / 4)
            }
            return RGB(r: channel(a.r, b.r), g: channel(a.g, b.g), b: channel(a.b, b.b))
        }

        /// Continuous sRGB mix for hover/press/toggle feedback.
        static func blend(_ a: RGB, _ b: RGB, t: CGFloat) -> RGB {
            let f = min(max(Double(t), 0), 1)
            let r = UInt8((Double(a.r) + (Double(b.r) - Double(a.r)) * f).rounded())
            let g = UInt8((Double(a.g) + (Double(b.g) - Double(a.g)) * f).rounded())
            let bl = UInt8((Double(a.b) + (Double(b.b) - Double(a.b)) * f).rounded())
            return RGB(r: r, g: g, b: bl)
        }

        static func mix(_ a: RGB, _ b: RGB, t: CGFloat) -> Color {
            let f = min(max(Double(t), 0), 1)
            let r = (Double(a.r) + (Double(b.r) - Double(a.r)) * f) / 255
            let g = (Double(a.g) + (Double(b.g) - Double(a.g)) * f) / 255
            let bl = (Double(a.b) + (Double(b.b) - Double(a.b)) * f) / 255
            return Color(.sRGB, red: r, green: g, blue: bl)
        }
    }
}

/// Coordinates panel open/close lifecycle between `PanelWindow` and `PanelView`.
@MainActor
final class PanelSession: ObservableObject {
    enum MeterPhase: Equatable {
        case settled
        case capturingOpen
        case openingFill(deadline: Date)
    }

    @Published private(set) var meterPhase: MeterPhase = .settled
    weak var window: PanelWindow?
    var pageSlide: (track: Motion.Track, enteringNerds: Bool)?

    func prepareForOpeningCapture() {
        meterPhase = .capturingOpen
    }

    func startOpeningFill() {
        meterPhase = .openingFill(deadline: Date().addingTimeInterval(Motion.seconds(Motion.batteryOpenMs)))
    }

    func setSettled() {
        meterPhase = .settled
    }

    /// Visual X offset of the currently active page during a 02 slide, or 0 at rest.
    func activePageOffsetX(at now: Date = .now) -> CGFloat {
        guard let pageSlide else { return 0 }
        let p = pageSlide.track.value(at: now)
        if p == pageSlide.track.to { return 0 }
        let slide = Motion.pageSlide(progress: p)
        return pageSlide.enteringNerds ? slide.nerdsX : slide.mainX
    }
}

private struct MeterPhaseKey: EnvironmentKey {
    static let defaultValue: PanelSession.MeterPhase = .settled
}

private struct PanelSessionKey: EnvironmentKey {
    static let defaultValue: PanelSession? = nil
}

extension EnvironmentValues {
    var meterPhase: PanelSession.MeterPhase {
        get { self[MeterPhaseKey.self] }
        set { self[MeterPhaseKey.self] = newValue }
    }

    var panelSession: PanelSession? {
        get { self[PanelSessionKey.self] }
        set { self[PanelSessionKey.self] = newValue }
    }
}
