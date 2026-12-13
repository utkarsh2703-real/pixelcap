import AppKit
import Combine
import PixelCapCore
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = AppModel()
    private var statusItem: NSStatusItem!
    private var panel: PanelWindow!
    private var subscription: AnyCancellable?
    private var clickMonitor: Any?

    func applicationDidFinishLaunching(_: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePanel)
        panel = PanelWindow(rootView: LivePanel(model: model))
        panel.onClose = { [weak self] in self?.closePanel() }
        subscription = model.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.updateIcon() }
        updateIcon()
        model.start()
    }

    private func updateIcon() {
        let state = model.panel
        let icon = MenuBarIconModel(percent: state.battery?.percent ?? 0, status: state.status ?? .onBattery)
        statusItem.button?.image = MenuBarIcon.image(icon)
        statusItem.button?.setAccessibilityLabel(
            "PixelCap, \(state.battery.map { "\($0.percent)%" } ?? "no battery"), \(state.status?.rawValue.lowercased() ?? "")")
    }

    @objc private func togglePanel() {
        if panel.isVisible { closePanel() } else { openPanel() }
    }

    private func openPanel() {
        guard let button = statusItem.button, let window = button.window else { return }
        model.sample()
        let anchor = window.convertToScreen(button.convert(button.bounds, to: nil))
        panel.show(below: anchor, visible: (window.screen ?? NSScreen.main)?.visibleFrame ?? anchor)
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.closePanel() }
        }
    }

    private func closePanel() {
        panel.orderOut(nil)
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
    }

    func applicationShouldTerminate(_: NSApplication) -> NSApplication.TerminateReply {
        var replied = false
        let reply: @MainActor @Sendable () -> Void = {
            guard !replied else { return }
            replied = true
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        model.prepareToQuit(reply)
        // Never hold up a shutdown if macOS doesn't answer.
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: reply)
        return .terminateLater
    }
}

/// A borderless window, because the system's menu bar popover has rounded corners.
@MainActor
final class PanelWindow: NSPanel {
    var onClose: () -> Void = {}
    private let host: NSHostingView<AnyView>

    init(rootView: some View) {
        host = NSHostingView(rootView: AnyView(rootView))
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        contentView = host
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isReleasedWhenClosed = false
    }

    override var canBecomeKey: Bool { true }
    override func cancelOperation(_: Any?) { onClose() }

    func show(below anchor: NSRect, visible: NSRect) {
        let size = host.fittingSize
        let x = min(max(anchor.midX - size.width / 2, visible.minX + 8), visible.maxX - size.width - 8)
        setFrame(NSRect(x: x.rounded(), y: (anchor.minY - size.height - 4).rounded(), width: size.width, height: size.height), display: true)
        makeKeyAndOrderFront(nil)
    }
}
