import SwiftUI

/// Draws rows of "#" as solid squares that land exactly on pixels.
struct PixelArt: View {
    var rows: [String]
    var cell: CGFloat

    var body: some View {
        Canvas { context, _ in
            var path = Path()
            for (y, row) in rows.enumerated() {
                for (x, character) in row.enumerated() where character == "#" {
                    path.addRect(CGRect(x: CGFloat(x) * cell, y: CGFloat(y) * cell, width: cell, height: cell))
                }
            }
            context.fill(path, with: .foreground, style: FillStyle(antialiased: false))
        }
        .frame(width: CGFloat(rows.first?.count ?? 0) * cell, height: CGFloat(rows.count) * cell)
        .accessibilityHidden(true)
    }
}

/// Numbers and units in our own pixel lettering, because Silkscreen's "%" and
/// "°" are hard to read.
struct PixelNumber: View {
    var text: String
    var cell: CGFloat

    var body: some View {
        HStack(alignment: .bottom, spacing: cell) {
            ForEach(Array(text.enumerated()), id: \.offset) { _, character in
                if let rows = character == "%" && cell < 2 ? Self.tallPercent : Self.glyphs[character] {
                    PixelArt(rows: rows, cell: cell).padding(.leading, character == "%" ? cell : 0)
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel(text)
    }

    /// The short "%" beside the big number is too small to read at stat size.
    static let tallPercent = ["##...#", "##..##", "....#.", "...##.", "..##..", ".##...", ".#....", "##..##", "#...##"]

    static let glyphs: [Character: [String]] = [
        "0": [".####.", "##..##", "##..##", "##..##", "##..##", "##..##", "##..##", "##..##", ".####."],
        "1": [".##.", "###.", ".##.", ".##.", ".##.", ".##.", ".##.", ".##.", "####"],
        "2": [".####.", "##..##", "....##", "....##", "...##.", "..##..", ".##...", "##....", "######"],
        "3": [".####.", "##..##", "....##", "....##", "..###.", "....##", "....##", "##..##", ".####."],
        "4": ["...##.", "..###.", ".####.", "##.##.", "##.##.", "######", "...##.", "...##.", "...##."],
        "5": ["######", "##....", "##....", "#####.", "....##", "....##", "....##", "##..##", ".####."],
        "6": [".####.", "##..##", "##....", "##....", "#####.", "##..##", "##..##", "##..##", ".####."],
        "7": ["######", "....##", "....##", "...##.", "...##.", "..##..", "..##..", "..##..", "..##.."],
        "8": [".####.", "##..##", "##..##", "##..##", ".####.", "##..##", "##..##", "##..##", ".####."],
        "9": [".####.", "##..##", "##..##", "##..##", ".#####", "....##", "....##", "##..##", ".####."],
        "%": ["##...#", "##..#.", "...#..", "..#.##", ".#..##"],
        "°": ["####", "#..#", "####", "....", "....", "....", "....", "....", "...."],
        "C": [".####.", "##..##", "##....", "##....", "##....", "##....", "##....", "##..##", ".####."],
        ".": ["##", "##"],
        "-": ["####", "####", "....", "....", "...."],
    ]
}

struct Bolt: Shape {
    func path(in r: CGRect) -> Path {
        Path { path in
            path.addLines([(0.45, 0), (1, 0), (0.65, 0.4), (1, 0.4), (0.2, 1), (0.39, 0.54), (0, 0.54)].map {
                CGPoint(x: r.minX + r.width * $0.0, y: r.minY + r.height * $0.1)
            })
            path.closeSubpath()
        }
    }
}
