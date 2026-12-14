import AppKit
import PixelCapCore

/// VOLT's battery, as an 18-point template image on a one-point grid (two
/// pixels on Retina). Drawn from `Design/Icons/menu-grids.json`.
enum MenuBarIcon {
    private static let top = ["......######......", "......######......", "...############...", "..##..........##.."]
    private static let visor = ["..#............#..", "..###........###..", "..#.###....###.#..", "..#...######...#..", "..#.....##.....#..", "..#............#.."]
    private static let bolt = ["..#......###...#..", "..#.....###....#..", "..#....##......#..", "..#...######...#..", "..#.....###....#..", "..#....##......#.."]
    private static let lock = ["..#.....##.....#..", "..#....#..#....#..", "..#....#..#....#..", "..#...######...#..", "..#...##..##...#..", "..#...######...#.."]
    private static let bottom = ["..##..........##..", "..##############..", "..#............#..", "..#............#..", "..#............#..", "..#............#..", "...############...", ".................."]

    /// Rows of on/off pixels, top to bottom. Kept separate so it can be tested.
    static func pixels(_ model: MenuBarIconModel) -> [[Bool]] {
        let face = switch model.badge {
        case .none: visor
        case .bolt: bolt
        case .lock: lock
        }
        var grid = (top + face + bottom).map { $0.map { $0 == "#" } }
        for bar in 0..<model.bars {
            for y in 13...14 { for x in 4...5 { grid[y][x + bar * 3] = true } }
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
