import AppKit
import PixelCapCore
import SwiftUI

enum Theme {
    static let bgRGB = Motion.RGB(0x121833)
    static let wellRGB = Motion.RGB(0x0B1128)
    static let trackRGB = Motion.RGB(0x283455)
    static let stripeRGB = Motion.RGB(0x415179)
    static let lineRGB = Motion.RGB(0x334265)
    static let inkRGB = Motion.RGB(0x091633)
    static let textRGB = Motion.RGB(0xF4F6FF)
    static let textMutedRGB = Motion.RGB(0xABB9DC)
    static let redRGB = Motion.RGB(0xFF4655)

    static let bg = bgRGB.color
    static let well = wellRGB.color
    static let track = trackRGB.color
    static let stripe = stripeRGB.color
    static let line = lineRGB.color
    static let ink = inkRGB.color
    static let text = textRGB.color
    static let textMuted = textMutedRGB.color
    static let red = redRGB.color

    /// Silkscreen is drawn on an 8-unit grid, so multiples of 4 stay sharp on Retina.
    static func font(_ size: CGFloat, bold: Bool = false) -> Font {
        .custom(bold ? "Silkscreen-Bold" : "Silkscreen-Regular", fixedSize: size)
    }
}

/// One glow colour per pose, matched to the lights on VOLT's armour.
struct Glow: Equatable {
    var mainRGB: Motion.RGB
    var shadeRGB: Motion.RGB

    var main: Color { mainRGB.color }
    var shade: Color { shadeRGB.color }

    init(main: Motion.RGB, shade: Motion.RGB) {
        self.mainRGB = main
        self.shadeRGB = shade
    }

    init(_ pose: Pose) {
        switch pose {
        case .holding: (mainRGB, shadeRGB) = (Motion.RGB(0x46F4FF), Motion.RGB(0x13B7D2))
        case .charging: (mainRGB, shadeRGB) = (Motion.RGB(0xA6F21A), Motion.RGB(0x6CB300))
        case .hot: (mainRGB, shadeRGB) = (Motion.RGB(0xFFB01F), Motion.RGB(0xD97A00))
        case .low: (mainRGB, shadeRGB) = (Theme.redRGB, Motion.RGB(0xB81E33))
        }
    }

    /// Stepped sRGB transition (0, 25, 50, 75, 100%) used by item 08.
    static func stepped(_ from: Glow, to: Glow, step: Int) -> Glow {
        Glow(main: .steppedMix(from.mainRGB, to.mainRGB, step: step),
             shade: .steppedMix(from.shadeRGB, to.shadeRGB, step: step))
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

/// The scenes and VOLT's poses, shipped in the app's Resources/Art folder.
@MainActor
enum Art {
    static var folder = Bundle.main.resourceURL?.appending(path: "Art")
    static let lab = "scene-lab"
    static let names = TimeOfDay.allCases.map(name) + [lab] + Pose.allCases.map(name)
    private static var cache: [String: NSImage] = [:]

    nonisolated static func name(_ time: TimeOfDay) -> String {
        switch time {
        case .morning: "scene-morning"
        case .afternoon: "scene-afternoon"
        case .evening: "scene-evening"
        case .night: "scene-night"
        }
    }
    nonisolated static func name(_ pose: Pose) -> String { "volt-\(pose.rawValue)" }

    static func image(_ name: String) -> NSImage? {
        if let cached = cache[name] { return cached }
        let image = folder.flatMap { NSImage(contentsOf: $0.appending(path: "\(name).png")) }
        cache[name] = image
        return image
    }
}
