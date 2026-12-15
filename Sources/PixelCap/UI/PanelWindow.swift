import AppKit
import SwiftUI

/// A borderless window, because the system's menu bar popover has rounded corners.
@MainActor
final class PanelWindow: NSPanel {
    static let didHide = Notification.Name("PixelCapPanelDidHide")

    var onClose: () -> Void = {}
    /// Where the panel is heading, even while it's still moving.
    private(set) var isOpen = false
    let session = PanelSession()
    private let host: NSHostingView<AnyView>
    private var anchor = NSRect.zero
    private(set) var genie: GenieWindow?
    private var reduceMotionObserver: NSObjectProtocol?
    private var occlusionObserver: NSObjectProtocol?

    nonisolated static var animates: Bool { !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    init(rootView: some View) {
        host = NSHostingView(rootView: AnyView(HostedPanel(session: session, content: rootView)))
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        session.window = self
        contentView = host
        backgroundColor = NSColor(Theme.bg)
        hasShadow = true
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isReleasedWhenClosed = false
        animationBehavior = .none

        reduceMotionObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !Self.animates else { return }
                self.resolveActiveGenie()
            }
        }
        occlusionObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification, object: self, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.syncWindowVisibility(fromOcclusion: true)
            }
        }
    }

    deinit {
        if let reduceMotionObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(reduceMotionObserver)
        }
        if let occlusionObserver {
            NotificationCenter.default.removeObserver(occlusionObserver)
        }
    }

    func syncWindowVisibility(fromOcclusion: Bool = false) {
        // Under swift test, NSApp.run() is inactive so WindowServer never pumps occlusionState events.
        let reallyVisible = (fromOcclusion || NSApp.isRunning) ? occlusionState.contains(.visible) : isVisible
        session.setWindowVisible(isOpen && reallyVisible)
    }

    override var canBecomeKey: Bool { true }
    override func cancelOperation(_: Any?) { onClose() }

    override func sendEvent(_ event: NSEvent) {
        let dx = session.activePageOffsetX()
        if dx != 0,
           [.leftMouseDown, .leftMouseUp, .leftMouseDragged].contains(event.type),
           let shifted = NSEvent.mouseEvent(
               with: event.type,
               location: NSPoint(x: event.locationInWindow.x + dx, y: event.locationInWindow.y),
               modifierFlags: event.modifierFlags,
               timestamp: event.timestamp,
               windowNumber: event.windowNumber,
               context: nil,
               eventNumber: event.eventNumber,
               clickCount: event.clickCount,
               pressure: event.pressure
           ) {
            super.sendEvent(shifted)
            return
        }
        super.sendEvent(event)
    }

    func show(below anchor: NSRect, visible: NSRect, animated: Bool = PanelWindow.animates) {
        isOpen = true
        // Caught on its way out: turn it around on the same picture.
        if let genie {
            if animated {
                genie.opening = true
                return
            }
            cancelGenie()
            session.setSettled()
            makeKeyAndOrderFront(nil)
            syncWindowVisibility()
            session.markLanded()
            return
        }
        self.anchor = anchor
        let size = host.fittingSize
        let x = min(max(anchor.midX - size.width / 2, visible.minX + 8), visible.maxX - size.width - 8)
        setFrame(NSRect(x: x.rounded(), y: (anchor.minY - size.height - 4).rounded(), width: size.width, height: size.height), display: true)
        if animated {
            session.prepareForOpeningCapture()
            if startGenie(opening: true, emptyMeter: true) { return }
        }
        session.setSettled()
        makeKeyAndOrderFront(nil)
        syncWindowVisibility()
        session.markLanded()
    }

    func hide(animated: Bool = PanelWindow.animates) {
        guard isOpen else { return }
        isOpen = false
        if let genie {
            session.markClosed()
            if animated {
                genie.opening = false
                return
            }
            cancelGenie()
            session.setSettled()
            orderOut(nil)
            NotificationCenter.default.post(name: Self.didHide, object: self)
            return
        }
        session.markClosed()
        if animated, startGenie(opening: false, emptyMeter: false) {
            orderOut(nil)
            return
        }
        session.setSettled()
        orderOut(nil)
        NotificationCenter.default.post(name: Self.didHide, object: self)
    }

    /// Animates a picture of the panel; the panel itself is only on screen at rest.
    private func startGenie(opening: Bool, emptyMeter: Bool) -> Bool {
        guard let image = picture() else { return false }
        let genie = GenieWindow(image: image, panel: frame, anchor: anchor, opening: opening) { [weak self] in
            guard let self, let finished = self.genie else { return }
            self.genie = nil
            if self.isOpen {
                self.makeKeyAndOrderFront(nil)
                self.syncWindowVisibility()
                // One turn later, so the panel is drawn before its picture goes.
                DispatchQueue.main.async { [weak self] in
                    finished.orderOut(nil)
                    guard let self, self.isOpen else { return }
                    self.syncWindowVisibility()
                    if emptyMeter {
                        self.session.startOpeningFill()
                    } else {
                        self.session.setSettled()
                        self.session.markLanded()
                    }
                }
            } else {
                self.session.markClosed()
                self.session.setSettled()
                NotificationCenter.default.post(name: Self.didHide, object: self)
                DispatchQueue.main.async { finished.orderOut(nil) }
            }
        }
        self.genie = genie
        genie.start()
        return true
    }

    private func cancelGenie() {
        guard let genie else { return }
        genie.stop()
        genie.orderOut(nil)
        self.genie = nil
    }

    private func resolveActiveGenie() {
        guard genie != nil else { return }
        cancelGenie()
        session.setSettled()
        if isOpen {
            makeKeyAndOrderFront(nil)
            syncWindowVisibility()
            session.markLanded()
        } else {
            session.markClosed()
            orderOut(nil)
            NotificationCenter.default.post(name: Self.didHide, object: self)
        }
    }

    func picture() -> CGImage? {
        host.needsLayout = true
        host.layoutSubtreeIfNeeded()
        guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return nil }
        host.cacheDisplay(in: host.bounds, to: bitmap)
        return bitmap.cgImage
    }
}

private struct HostedPanel<Content: View>: View {
    @ObservedObject var session: PanelSession
    var content: Content

    var body: some View {
        content
            .environment(\.meterPhase, session.meterPhase)
            .environment(\.panelSession, session)
            .environment(\.panelLanded, session.isLanded)
            .environment(\.panelWindowVisible, session.isWindowVisible)
            .transaction {
                // The opening picture must show where things are, not where they were.
                guard session.meterPhase == .capturingOpen else { return }
                $0.animation = nil
                $0.disablesAnimations = true
            }
    }
}
