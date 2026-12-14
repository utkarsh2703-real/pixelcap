import AppKit
import PixelCapCore
import SwiftUI

/// Renders a pixel grid as a `Shape` so animations avoid Canvas re-rasterisation.
struct PixelGridShape: Shape {
    var rows: [String]
    var cell: CGFloat

    func path(in _: CGRect) -> Path {
        Path { path in
            for (y, row) in rows.enumerated() {
                for (x, ch) in row.enumerated() where ch == "#" {
                    path.addRect(CGRect(x: CGFloat(x) * cell, y: CGFloat(y) * cell, width: cell, height: cell))
                }
            }
        }
    }
}

/// Celebration strip in the shared lower-scene slot (x 0...320, y 164...196).
/// Never intercepts clicks.
struct MilestoneBannerView: View, Animatable {
    var text: String
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    static let starMask = [
        "....#....",
        "...###...",
        "...###...",
        "#########",
        ".#######.",
        "..#####..",
        "..#####..",
        ".###.###.",
        ".##...##.",
    ]

    private let cyan = Glow(.holding).main

    var body: some View {
        let transform = Motion.bannerTransform(progress: Double(progress))
        ZStack(alignment: .topLeading) {
            cyan
                .frame(width: 320, height: 32)
            Theme.well
                .frame(width: 318, height: 30)
                .offset(x: 1, y: 1)
            PixelGridShape(rows: Self.starMask, cell: 2)
                .fill(cyan)
                .frame(width: 18, height: 18)
                .offset(x: 54, y: 7)
            Text(text)
                .font(Theme.font(12, bold: true))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .frame(width: 192, height: 32, alignment: .center)
                .offset(x: 78, y: -0.5)
        }
        .frame(width: 320, height: 32, alignment: .topLeading)
        .compositingGroup()
        .offset(y: transform.offsetY)
        .opacity(transform.opacity)
        .frame(width: 320, height: 32, alignment: .topLeading)
        .clipped()
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }

    @MainActor
    static func announce(_ message: String, window: NSWindow?) {
        let target: Any? = window ?? NSApp
        guard let target else { return }
        NSAccessibility.post(
            element: target,
            notification: .announcementRequested,
            userInfo: [
                .announcement: message,
                .priority: NSAccessibilityPriorityLevel.high.rawValue,
            ]
        )
    }
}
