import SwiftUI

enum Theme {
    static let bg = Color(hex: 0x121833)
    static let surface = Color(hex: 0x1A2342)
    static let tile = Color(hex: 0x24304F)
    static let tileHighlight = Color(hex: 0x3D4D7A)
    static let ink = Color(hex: 0x0B0F1E)
    static let shadow = Color(hex: 0x05070F)
    static let text = Color(hex: 0xF4F6FF)
    static let textMuted = Color(hex: 0xB7C4EA)
    static let green = Color(hex: 0x5CF08C)
    static let greenLight = Color(hex: 0xB8FFCF)
    static let gold = Color(hex: 0xFFD84D)
    static let goldDark = Color(hex: 0xC99A12)
    static let red = Color(hex: 0xF23C4F)
    static let empty = Color(hex: 0x2B3658)

    static func font(_ size: CGFloat, bold: Bool = false) -> Font {
        .custom(bold ? "Silkscreen-Bold" : "Silkscreen-Regular", fixedSize: size)
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}
