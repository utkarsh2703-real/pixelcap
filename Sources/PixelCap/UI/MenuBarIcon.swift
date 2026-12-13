import AppKit
import PixelCapCore

/// An 18-point template image on a one-point grid (two pixels on Retina).
enum MenuBarIcon {
    private static let bolt = ["...#.", "..##.", "#####", "#####", ".##..", ".#..."]
    private static let lock = [".###.", ".#.#.", "#####", "##.##", "##.##", "#####"]

    /// Rows of on/off pixels, top to bottom. Kept separate so it can be tested.
    static func pixels(_ model: MenuBarIconModel) -> [[Bool]] {
        var grid = [[Bool]](repeating: [Bool](repeating: false, count: 18), count: 18)
        func fill(_ xs: ClosedRange<Int>, _ ys: ClosedRange<Int>, _ on: Bool = true) {
            for y in ys { for x in xs { grid[y][x] = on } }
        }
        fill(0...14, 4...13)
        fill(1...13, 5...12, false)
        fill(15...16, 7...10)
        for bar in 0..<model.bars { fill(2 + bar * 3...3 + bar * 3, 6...11) }

        let art: [String]
        switch model.badge {
        case .none: return grid
        case .bolt: art = bolt
        case .lock: art = lock
        }
        fill(4...10, 5...12, false)
        for (y, row) in art.enumerated() {
            for (x, character) in row.enumerated() where character == "#" { grid[6 + y][5 + x] = true }
        }
        return grid
    }

    static func image(_ model: MenuBarIconModel) -> NSImage {
        let grid = pixels(model)
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            NSGraphicsContext.current?.shouldAntialias = false
            NSColor.black.setFill()
            for (y, row) in grid.enumerated() {
                for (x, on) in row.enumerated() where on { NSRect(x: x, y: y, width: 1, height: 1).fill() }
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}
