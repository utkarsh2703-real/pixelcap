import AppKit
import PixelCapCore
import SwiftUI

enum Theme {
    static let bg = Color(hex: 0x121833)
    static let well = Color(hex: 0x0B1128)
    static let track = Color(hex: 0x283455)
    static let stripe = Color(hex: 0x415179)
    static let line = Color(hex: 0x334265)
    static let ink = Color(hex: 0x091633)
    static let text = Color(hex: 0xF4F6FF)
    static let textMuted = Color(hex: 0xABB9DC)
    static let red = Color(hex: 0xFF4655)

    /// Silkscreen is drawn on an 8-unit grid, so multiples of 4 stay sharp on Retina.
    static func font(_ size: CGFloat, bold: Bool = false) -> Font {
        .custom(bold ? "Silkscreen-Bold" : "Silkscreen-Regular", fixedSize: size)
    }
}

/// One glow colour per pose, matched to the lights on VOLT's armour.
struct Glow {
    var main: Color
    var shade: Color

    init(_ pose: Pose) {
        switch pose {
        case .holding: (main, shade) = (Color(hex: 0x46F4FF), Color(hex: 0x13B7D2))
        case .charging: (main, shade) = (Color(hex: 0xA6F21A), Color(hex: 0x6CB300))
        case .hot: (main, shade) = (Color(hex: 0xFFB01F), Color(hex: 0xD97A00))
        case .low: (main, shade) = (Theme.red, Color(hex: 0xB81E33))
        }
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
    static let names = [name(.day), name(.night), lab] + Pose.allCases.map(name)
    private static var cache: [String: NSImage] = [:]

    nonisolated static func name(_ part: Daypart) -> String { part == .day ? "scene-day" : "scene-night" }
    nonisolated static func name(_ pose: Pose) -> String { "volt-\(pose.rawValue)" }

    static func image(_ name: String) -> NSImage? {
        if let cached = cache[name] { return cached }
        let image = folder.flatMap { NSImage(contentsOf: $0.appending(path: "\(name).png")) }
        cache[name] = image
        return image
    }
}
