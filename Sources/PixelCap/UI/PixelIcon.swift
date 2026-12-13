import SwiftUI

/// Small icons drawn as pixel grids, one character per pixel.
struct PixelIcon: View {
    struct Art {
        var rows: [String]
    }

    var art: Art
    var pixel: CGFloat = 2

    private static let colors: [Character: Color] = [
        "#": Theme.ink, "r": Theme.red, "w": Theme.text, "g": Theme.green,
        "l": Theme.greenLight, "y": Theme.gold, "d": Theme.goldDark, "m": Theme.textMuted,
    ]

    var body: some View {
        Canvas { context, _ in
            for (y, row) in art.rows.enumerated() {
                for (x, character) in row.enumerated() {
                    guard let color = Self.colors[character] else { continue }
                    let rect = CGRect(x: CGFloat(x) * pixel, y: CGFloat(y) * pixel, width: pixel, height: pixel)
                    context.fill(Path(rect), with: .color(color), style: FillStyle(antialiased: false))
                }
            }
        }
        .frame(width: CGFloat(art.rows[0].count) * pixel, height: CGFloat(art.rows.count) * pixel)
        .accessibilityHidden(true)
    }
}

extension PixelIcon.Art {
    static let heart = Self(rows: [
        "..##...##..",
        ".#rr#.#rr#.",
        "#rwwr#rrrr#",
        "#rwrrrrrrr#",
        "#rrrrrrrrr#",
        ".#rrrrrrr#.",
        "..#rrrrr#..",
        "...#rrr#...",
        "....#r#....",
        ".....#.....",
        "...........",
    ])
    static let cycle = Self(rows: [
        "...#####.#.",
        "..#ggggg#g#",
        ".#gg###ggg#",
        "#gg#..#ggg#",
        "#g#..#gggg#",
        ".#....####.",
        "####....#g#",
        "#gggg#.#gg#",
        "#ggg###gg#.",
        "#g#ggggg#..",
        ".#.#####...",
    ])
    static let thermometer = Self(rows: [
        "....###....",
        "...#www#...",
        "...#wmw#...",
        "...#wrw#...",
        "...#wrw#...",
        "...#wrw#...",
        "..#wrrrw#..",
        "..#rrrrr#..",
        "..#rwrrr#..",
        "..#wrrrw#..",
        "...#####...",
    ])
}
