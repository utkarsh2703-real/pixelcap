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

    /// Snapped strip frame in GenieWindow coordinates (origin bottom-left).
    /// Returns nil when hidden at `progress == 0` or completely above the icon edge.
    func stripFrame(index: Int, stripHeight: CGFloat, containerHeight: CGFloat, progress: CGFloat) -> CGRect? {
        guard progress > 0 else { return nil }
        let top = line(CGFloat(index) * stripHeight, progress: progress)
        let bottom = line(CGFloat(index + 1) * stripHeight, progress: progress)
        let topDist = Motion.snap(top.y)
        let bottomDist = Motion.snap(bottom.y)
        guard bottomDist > 0 else { return nil }
        let left = Motion.snap(top.left)
        let right = Motion.snap(top.right)
        return CGRect(x: left, y: containerHeight - bottomDist,
                      width: max(0, right - left), height: max(0, bottomDist - topDist))
    }

    /// Remaining seconds when reversing or continuing from `progress` in `opening` direction.
    static func remainingDuration(progress: CGFloat, opening: Bool) -> CFTimeInterval {
        let p = Double(min(max(progress, 0), 1))
        let distance = opening ? (1 - p) : p
        let full = Motion.seconds(opening ? Motion.genieOpenMs : Motion.genieCloseMs)
        return distance * full
    }

    private static func ease(_ value: CGFloat) -> CGFloat {
        let t = min(max(value, 0), 1)
        return t * t * (3 - 2 * t)
    }
}

/// A see-through window that plays the effect with a picture of the panel.
@MainActor
final class GenieWindow: NSPanel {
    static var openDuration: CFTimeInterval { Motion.seconds(Motion.genieOpenMs) }
    static var closeDuration: CFTimeInterval { Motion.seconds(Motion.genieCloseMs) }
    private static let stripHeight: CGFloat = 2

    /// Can be flipped midway to turn the panel around.
    var opening: Bool
    private(set) var progress: CGFloat
    let picture: CGImage
    private let shape: Genie
    private var strips: [CALayer] = []
    private let done: () -> Void
    private var link: CADisplayLink?
    private var lastTick: CFTimeInterval?

    var isRunning: Bool { link != nil }

    init(image: CGImage, panel: NSRect, anchor: NSRect, opening: Bool, done: @escaping () -> Void) {
        self.opening = opening
        self.done = done
        picture = image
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
        root.masksToBounds = true
        view.layer = root
        view.wantsLayer = true
        view.setAccessibilityElement(false)
        contentView = view
        let scale = CGFloat(image.height) / panel.height
        for offset in stride(from: 0, to: panel.height, by: Self.stripHeight) {
            let strip = CALayer()
            strip.contents = image.cropping(to: CGRect(x: 0, y: offset * scale, width: CGFloat(image.width), height: Self.stripHeight * scale))
            strip.magnificationFilter = .nearest
            strip.minificationFilter = .nearest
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

    func stop() {
        link?.invalidate()
        link = nil
        lastTick = nil
    }

    @objc private func tick(_ link: CADisplayLink) {
        // A slow first frame shouldn't make the panel jump.
        let step = min(link.timestamp - (lastTick ?? link.timestamp), 1.0 / 30)
        lastTick = link.timestamp
        let duration = opening ? Self.openDuration : Self.closeDuration
        move(to: progress + CGFloat(step / duration) * (opening ? 1 : -1))
        guard progress == (opening ? 1 : 0) else { return }
        stop()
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
            if let rect = shape.stripFrame(index: index, stripHeight: Self.stripHeight,
                                           containerHeight: frame.height, progress: progress) {
                strip.isHidden = false
                strip.frame = rect
            } else {
                strip.isHidden = true
            }
        }
        CATransaction.commit()
    }
}
