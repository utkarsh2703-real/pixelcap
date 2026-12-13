import AppKit

/// The shape of the genie effect. The panel is cut into thin strips that bend
/// towards the menu bar icon, then slide up into it. Distances run down from
/// the icon.
struct Genie {
    /// The icon's and the panel's horizontal extent.
    var icon: ClosedRange<CGFloat>
    var panel: ClosedRange<CGFloat>
    /// The space between the icon and the panel, and the panel's height.
    var gap: CGFloat
    var height: CGFloat

    /// Where a line of the panel sits. `progress` is 0 inside the icon, 1 open.
    /// A negative `y` has gone into the icon.
    func line(_ offset: CGFloat, progress: CGFloat) -> (y: CGFloat, left: CGFloat, right: CGFloat) {
        let closed = 1 - min(max(progress, 0), 1)
        let bend = Self.ease(closed / 0.5)
        let pull = min(max((closed - 0.2) / 0.8, 0), 1)
        let length = gap + height
        let y = gap + offset - pull * pull * length
        let spread = Self.ease(y / length)
        func edge(_ icon: CGFloat, _ panel: CGFloat) -> CGFloat {
            panel + (icon - panel) * bend * (1 - spread)
        }
        return (y, edge(icon.lowerBound, panel.lowerBound), edge(icon.upperBound, panel.upperBound))
    }

    private static func ease(_ value: CGFloat) -> CGFloat {
        let t = min(max(value, 0), 1)
        return t * t * (3 - 2 * t)
    }
}

/// A see-through window that plays the effect with a picture of the panel.
@MainActor
final class GenieWindow: NSPanel {
    static let duration: CFTimeInterval = 0.4
    private static let stripHeight: CGFloat = 2

    /// Can be flipped midway to turn the panel around.
    var opening: Bool
    private var progress: CGFloat
    private let shape: Genie
    private var strips: [CALayer] = []
    private let done: () -> Void
    private var link: CADisplayLink?
    private var lastTick: CFTimeInterval?

    init(image: CGImage, panel: NSRect, anchor: NSRect, opening: Bool, done: @escaping () -> Void) {
        self.opening = opening
        self.done = done
        progress = opening ? 0 : 1
        let left = min(panel.minX, anchor.minX), right = max(panel.maxX, anchor.maxX)
        shape = Genie(icon: anchor.minX - left...anchor.maxX - left, panel: panel.minX - left...panel.maxX - left,
                      gap: anchor.minY - panel.maxY, height: panel.height)
        super.init(contentRect: NSRect(x: left, y: panel.minY, width: right - left, height: anchor.minY - panel.minY),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isReleasedWhenClosed = false
        animationBehavior = .none

        let view = NSView(frame: NSRect(origin: .zero, size: frame.size))
        let root = CALayer()
        view.layer = root
        view.wantsLayer = true
        view.setAccessibilityElement(false)
        contentView = view
        let scale = CGFloat(image.height) / panel.height
        for offset in stride(from: 0, to: panel.height, by: Self.stripHeight) {
            let strip = CALayer()
            strip.contents = image.cropping(to: CGRect(x: 0, y: offset * scale, width: CGFloat(image.width), height: Self.stripHeight * scale))
            strip.edgeAntialiasingMask = []
            root.addSublayer(strip)
            strips.append(strip)
        }
        draw()
    }

    func start() {
        CATransaction.flush()
        orderFrontRegardless()
        link = contentView?.displayLink(target: self, selector: #selector(tick))
        link?.add(to: .main, forMode: .common)
    }

    @objc private func tick(_ link: CADisplayLink) {
        // A slow first frame shouldn't make the panel jump.
        let step = min(link.timestamp - (lastTick ?? link.timestamp), 1.0 / 30)
        lastTick = link.timestamp
        move(to: progress + CGFloat(step / Self.duration) * (opening ? 1 : -1))
        guard progress == (opening ? 1 : 0) else { return }
        link.invalidate()
        self.link = nil
        done()
    }

    func move(to value: CGFloat) {
        progress = min(max(value, 0), 1)
        draw()
    }

    private func draw() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, strip) in strips.enumerated() {
            let line = shape.line(CGFloat(index) * Self.stripHeight, progress: progress)
            strip.isHidden = line.y < 0 || progress == 0
            strip.frame = CGRect(x: line.left, y: frame.height - line.y - Self.stripHeight,
                                 width: line.right - line.left, height: Self.stripHeight)
        }
        CATransaction.commit()
    }
}
