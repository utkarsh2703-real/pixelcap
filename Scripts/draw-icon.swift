// Draws the app icon from a 16x16 pixel grid at every size macOS needs.
import AppKit

let art = [
    "................",
    ".bbbbbbbbbbbbbb.",
    ".bbbbbbbbbbbbbb.",
    ".bbbbbbbbbbbbbb.",
    ".bwwwwwwwwwwwbb.",
    ".bwkkkkkkkkkwbb.",
    ".bwklklklkekwbb.",
    ".bwkgkgkgkekwwb.",
    ".bwkgkgkgkekwwb.",
    ".bwkgkgkgkekwbb.",
    ".bwkkkkkkkkkwbb.",
    ".bwwwwwwwwwwwbb.",
    ".bbbbbbbybbbbbb.",
    ".bbbbbbbybbbbbb.",
    ".bbbbbbbbbbbbbb.",
    "................",
]
let colors: [Character: UInt32] = [
    "b": 0x121833, "w": 0xF4F6FF, "k": 0x0B0F1E, "g": 0x5CF08C, "l": 0xB8FFCF, "e": 0x2B3658, "y": 0xFFD84D,
]

for (points, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
    let size = points * scale, unit = size / 16
    let context = CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    for (y, row) in art.enumerated() {
        for (x, character) in row.enumerated() {
            guard let hex = colors[character] else { continue }
            context.setFillColor(
                red: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: 1)
            context.fill(CGRect(x: x * unit, y: (15 - y) * unit, width: unit, height: unit))
        }
    }
    let png = NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
    let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
    try png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent(name))
}
