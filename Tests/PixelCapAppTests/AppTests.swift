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
        #expect(panel.frame.size == NSSize(width: 320, height: 516))
        #expect(panel.frame.maxX <= 1440 && panel.frame.maxY <= 876)
        panel.orderOut(nil)
    }

    /// Sends real mouse events to the real window.
    @Test @MainActor func buttonsRespondToClicks() async throws {
        var log: [String] = []
        let actions = PanelActions(
            select: { log.append($0.rawValue) }, step: { log.append("step \($0)") }, topUp: { log.append("top up") },
            login: { log.append("login") }, retry: { log.append("retry") }, quit: { log.append("quit") })
        let state = PanelState(mode: .manual, limit: 85, reason: "", toppingUp: false, launchAtLogin: false, problem: .limitNotSet)
        let panel = PanelWindow(rootView: PanelView(state: state, actions: actions))
        panel.show(below: NSRect(x: 600, y: 876, width: 20, height: 24), visible: NSRect(x: 0, y: 0, width: 1440, height: 900))
        defer { panel.orderOut(nil) }

        func click(_ x: CGFloat, _ yFromTop: CGFloat) async throws {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let event = try #require(NSEvent.mouseEvent(
                    with: type, location: NSPoint(x: x, y: 516 - yFromTop), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
                panel.sendEvent(event)
                try await Task.sleep(for: .milliseconds(80))
            }
        }
        try await Task.sleep(for: .milliseconds(200))
        try await click(66, 409)   // AUTO
        try await click(160, 409)  // MANUAL
        try await click(254, 409)  // OFF
        try await click(242, 319)  // minus
        try await click(282, 319)  // plus
        try await click(160, 466)  // top up
        try await click(280, 180)  // retry
        #expect(log == ["auto", "manual", "off", "step -1", "step 1", "top up", "retry"])
        log = []
        try await click(284, 22)   // open the menu
        try await click(200, 68)   // launch at login
        try await click(200, 110)  // quit
        #expect(log == ["login", "quit"])
        log = []
        try await click(40, 409)   // outside the menu: closes it without pressing AUTO
        #expect(log.isEmpty)
        try await click(66, 409)
        #expect(log == ["auto"])
    }

    /// The repo's Resources, or a packaged app's when PIXELCAP_RESOURCES is set.
    private var resources: URL {
        if let path = ProcessInfo.processInfo.environment["PIXELCAP_RESOURCES"] { return URL(filePath: path) }
        return URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appending(path: "Resources")
    }

    @Test @MainActor func artworkLoads() throws {
        Art.folder = resources.appending(path: "Art")
        #expect(Art.names.count == 6)
        for name in Art.names {
            let image = try #require(Art.image(name), "missing \(name)")
            let pixels = try #require(image.representations.first)
            #expect(pixels.pixelsWide == (name.hasPrefix("volt") ? 298 : 640))
            #expect(pixels.hasAlpha == name.hasPrefix("volt"))
        }
    }

    @Test func pixelLetteringCoversEveryValue() {
        for character in "0123456789%°C.-" { #expect(PixelNumber.glyphs[character] != nil) }
        for rows in PixelNumber.glyphs.values { #expect(Set(rows.map(\.count)).count == 1) }
    }

    /// Writes screenshots when PIXELCAP_SNAPSHOTS names a folder.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["PIXELCAP_SNAPSHOTS"] != nil))
    @MainActor func snapshots() throws {
        for name in ["Silkscreen-Regular", "Silkscreen-Bold"] {
            CTFontManagerRegisterFontsForURL(resources.appending(path: "Fonts/\(name).ttf") as CFURL, .process, nil)
        }
        Art.folder = resources.appending(path: "Art")
        let folder = URL(filePath: ProcessInfo.processInfo.environment["PIXELCAP_SNAPSHOTS"]!)
        func state(_ percent: Int, _ status: StatusLabel, _ mode: Mode, _ limit: Int?, _ reason: String = "", temperature: Double = 31.5,
                   topUp: Bool = false, problem: PanelState.Problem? = nil, daypart: Daypart = .night) -> PanelState {
            PanelState(battery: BatteryInfo(percent: percent, onAC: status != .onBattery, isCharging: status == .charging), status: status,
                       health: 89, cycles: 340, temperature: temperature, mode: mode, limit: limit, reason: reason,
                       toppingUp: topUp, launchAtLogin: true, problem: problem, daypart: daypart)
        }
        let enough = "80% IS ENOUGH TODAY"
        try write(PanelView(state: state(80, .holding, .auto, 80, enough, daypart: .day)), to: folder.appending(path: "day.png"), scale: 2)
        try write(PanelView(state: state(80, .holding, .auto, 80, enough, daypart: .night)), to: folder.appending(path: "night.png"), scale: 2)
        let rows: [[PanelView]] = [[
            PanelView(state: state(62, .charging, .auto, 95, "95% - BUSY FROM 12PM", daypart: .day)),
            PanelView(state: state(84, .holding, .manual, 85)),
            PanelView(state: state(15, .onBattery, .off, nil)),
            PanelView(state: state(71, .charging, .manual, 80, temperature: 41.2, daypart: .day)),
        ], [
            PanelView(state: state(100, .full, .manual, 100, daypart: .day)),
            PanelView(state: state(90, .charging, .auto, 100, topUp: true, problem: .limitNotSet)),
            PanelView(state: state(100, .onBattery, .auto, 80, "LEARNING 6/10 DAYS", daypart: .day), menuOpen: true),
            PanelView(state: PanelState(mode: .auto, limit: 80, reason: "LEARNING 0/10 DAYS", toppingUp: false, launchAtLogin: false, problem: .unsupported)),
        ]]
        let sheet = VStack(spacing: 24) {
            ForEach(rows.indices, id: \.self) { row in
                HStack(spacing: 24) { ForEach(rows[row].indices, id: \.self) { rows[row][$0] } }
            }
        }.padding(24).background(Color(hex: 0x070B1B))
        try write(sheet, to: folder.appending(path: "states.png"), scale: 2)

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
