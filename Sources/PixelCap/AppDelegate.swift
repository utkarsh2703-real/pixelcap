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
        if panel.isOpen { closePanel() } else { openPanel() }
    }

    private func openPanel() {
        guard let button = statusItem.button, let window = button.window else { return }
        model.sample()
        let anchor = window.convertToScreen(button.convert(button.bounds, to: nil))
        panel.show(below: anchor, visible: (window.screen ?? NSScreen.main)?.visibleFrame ?? anchor)
        // The system owns the menu bar icon, so clicks on it look like clicks in
        // another app. Leave those to togglePanel, or it would reopen the panel.
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.statusItem.button?.window?.frame.contains(NSEvent.mouseLocation) != true else { return }
                self.closePanel()
            }
        }
    }

    private func closePanel() {
        panel.hide()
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
