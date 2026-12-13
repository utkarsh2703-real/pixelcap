import AppKit
import PixelCapCore
import SwiftUI
import Testing
@testable import PixelCap

@Suite struct AppTests {
    private func temporaryStores() -> Stores {
        Stores(folder: FileManager.default.temporaryDirectory.appending(path: "PixelCapTests-\(UUID().uuidString)"))
    }

    @Test func storesRoundTrip() throws {
        let stores = temporaryStores()
        defer { try? FileManager.default.removeItem(at: stores.folder) }
        #expect(stores.isFirstRun)
        #expect(stores.loadSettings() == .defaults)
        let settings = try Settings(mode: .manual, manualLimit: 90, savedOptimizedCharging: true)
        try stores.save(settings)
        #expect(!stores.isFirstRun)
        #expect(stores.loadSettings() == settings)
        var history = UsageHistory()
        history.record(percent: 80, onAC: false, at: .now, calendar: .current)
        try stores.save(history)
        #expect(stores.loadHistory().days == history.days)
    }

    private final class FakeLimiter: ChargeLimiting, @unchecked Sendable {
        var state = LimiterState(limit: 80, limitOn: true, optimizedOn: false)
        func read() -> LimiterState { state }
        func setLimit(_ limit: Int) { state.limit = limit; state.limitOn = true }
        func clearLimit() { state.limit = 100; state.limitOn = false }
        func setOptimizedCharging(_ on: Bool) { state.optimizedOn = on }
    }

    @Test func restoreHandsChargingBack() throws {
        let stores = temporaryStores()
        defer { try? FileManager.default.removeItem(at: stores.folder) }
        try stores.save(try Settings(mode: .auto, savedOptimizedCharging: true))
        let limiter = FakeLimiter()
        #expect(Restore.run(stores: stores, limiter: limiter) == 0)
        #expect(limiter.state == LimiterState(limit: 100, limitOn: false, optimizedOn: true))
        #expect(stores.loadSettings().mode == .off)
        #expect(stores.loadSettings().savedOptimizedCharging == nil)
    }

    @Test func menuBarIconGrid() {
        func count(_ bars: Int, _ status: StatusLabel) -> Int {
            MenuBarIcon.pixels(MenuBarIconModel(percent: bars * 25, status: status)).joined().filter { $0 }.count
        }
        // Each bar is 2 x 6 pixels.
        for bars in 1...4 { #expect(count(bars, .onBattery) - count(0, .onBattery) == bars * 12) }
        #expect(count(4, .charging) != count(4, .holding))
        #expect(MenuBarIcon.image(MenuBarIconModel(percent: 50, status: .full)).isTemplate)
    }

    @Test @MainActor func panelWindowOpensOnScreen() {
        let state = PanelState(mode: .auto, limit: 80, reason: "", toppingUp: false, launchAtLogin: false)
        let panel = PanelWindow(rootView: PanelView(state: state))
        let screen = NSRect(x: 0, y: 0, width: 1440, height: 900)
        // A menu bar icon at the far right must not push the panel off screen.
        panel.show(below: NSRect(x: 1420, y: 876, width: 20, height: 24), visible: screen)
        #expect(panel.isVisible)
        #expect(panel.frame.width == 328)
        #expect(panel.frame.height > 400)
        #expect(panel.frame.maxX <= 1440 && panel.frame.maxY <= 876)
        panel.orderOut(nil)
    }

    /// Writes screenshots when PIXELCAP_SNAPSHOTS names a folder.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["PIXELCAP_SNAPSHOTS"] != nil))
    @MainActor func snapshots() throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for name in ["Silkscreen-Regular", "Silkscreen-Bold"] {
            CTFontManagerRegisterFontsForURL(root.appending(path: "Resources/Fonts/\(name).ttf") as CFURL, .process, nil)
        }
        let folder = URL(filePath: ProcessInfo.processInfo.environment["PIXELCAP_SNAPSHOTS"]!)
        func state(_ percent: Int, _ status: StatusLabel, _ mode: Mode, _ limit: Int?, _ reason: String = "", topUp: Bool = false, problem: PanelState.Problem? = nil) -> PanelState {
            PanelState(battery: BatteryInfo(percent: percent, onAC: status != .onBattery, isCharging: status == .charging), status: status,
                       health: 89, cycles: 340, temperature: 31.5, mode: mode, limit: limit, reason: reason,
                       toppingUp: topUp, launchAtLogin: true, problem: problem)
        }
        let panels = HStack(alignment: .top, spacing: 24) {
            PanelView(state: state(80, .holding, .auto, 80, "80% IS ENOUGH TODAY"))
            PanelView(state: state(62, .charging, .auto, 95, "95% - BUSY FROM 12PM"))
            PanelView(state: state(84, .charging, .manual, 85))
            PanelView(state: state(15, .onBattery, .off, nil))
            PanelView(state: state(90, .charging, .manual, 100, topUp: true, problem: .limitNotSet))
        }.padding(24).background(Color(white: 0.6))
        try write(panels, to: folder.appending(path: "panels.png"), scale: 2)

        let icons = HStack(spacing: 0) {
            ForEach([Color.white, .black], id: \.self) { background in
                HStack(spacing: 12) {
                    ForEach([(10, StatusLabel.onBattery), (50, .onBattery), (100, .full), (60, .charging), (80, .holding)], id: \.0) { percent, status in
                        Image(nsImage: MenuBarIcon.image(MenuBarIconModel(percent: percent, status: status)))
                            .renderingMode(.template).foregroundStyle(background == .white ? .black : .white)
                    }
                }.padding(10).background(background)
            }
        }
        try write(icons, to: folder.appending(path: "icons.png"), scale: 4)
    }

    @MainActor private func write(_ view: some View, to url: URL, scale: CGFloat) throws {
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        let image = try #require(renderer.cgImage)
        try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])).write(to: url)
    }
}
