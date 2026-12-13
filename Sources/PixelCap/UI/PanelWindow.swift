import AppKit
import SwiftUI

/// A borderless window, because the system's menu bar popover has rounded corners.
@MainActor
final class PanelWindow: NSPanel {
    static let didHide = Notification.Name("PixelCapPanelDidHide")

    var onClose: () -> Void = {}
    /// Where the panel is heading, even while it's still moving.
    private(set) var isOpen = false
    private let host: NSHostingView<AnyView>
    private var anchor = NSRect.zero
    private(set) var genie: GenieWindow?

    nonisolated static var animates: Bool { !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    init(rootView: some View) {
        host = NSHostingView(rootView: AnyView(rootView))
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        contentView = host
        backgroundColor = NSColor(Theme.bg)
        hasShadow = true
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isReleasedWhenClosed = false
        animationBehavior = .none
    }

    override var canBecomeKey: Bool { true }
    override func cancelOperation(_: Any?) { onClose() }

    func show(below anchor: NSRect, visible: NSRect, animated: Bool = PanelWindow.animates) {
        isOpen = true
        // Caught on its way out: turn it around.
        if let genie { return genie.opening = true }
        self.anchor = anchor
        let size = host.fittingSize
        let x = min(max(anchor.midX - size.width / 2, visible.minX + 8), visible.maxX - size.width - 8)
        setFrame(NSRect(x: x.rounded(), y: (anchor.minY - size.height - 4).rounded(), width: size.width, height: size.height), display: true)
        if !animated || !startGenie(opening: true) { makeKeyAndOrderFront(nil) }
    }

    func hide(animated: Bool = PanelWindow.animates) {
        guard isOpen else { return }
        isOpen = false
        if let genie { return genie.opening = false }
        if animated { _ = startGenie(opening: false) }
        orderOut(nil)
        NotificationCenter.default.post(name: Self.didHide, object: self)
    }

    /// Animates a picture of the panel; the panel itself is only on screen at rest.
    private func startGenie(opening: Bool) -> Bool {
        guard let image = picture() else { return false }
        let genie = GenieWindow(image: image, panel: frame, anchor: anchor, opening: opening) { [weak self] in
            guard let self, let finished = self.genie else { return }
            self.genie = nil
            if self.isOpen { self.makeKeyAndOrderFront(nil) }
            // One turn later, so the panel is drawn before its picture goes.
            DispatchQueue.main.async { finished.orderOut(nil) }
        }
        self.genie = genie
        genie.start()
        return true
    }

    func picture() -> CGImage? {
        host.layoutSubtreeIfNeeded()
        guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return nil }
        host.cacheDisplay(in: host.bounds, to: bitmap)
        return bitmap.cgImage
    }
}
