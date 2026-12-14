import AppKit
import CryptoKit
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

    /// Installs real signed archives over a real app bundle, from disk.
    @Test func updaterOnlyInstallsGenuineNewerVersions() async throws {
        let files = FileManager.default
        let folder = files.temporaryDirectory.appending(path: "PixelCapUpdate-\(UUID().uuidString)")
        defer { try? files.removeItem(at: folder) }
        func tool(_ path: String, _ arguments: String...) throws {
            let process = Process()
            process.executableURL = URL(filePath: path)
            process.arguments = arguments
            process.standardError = FileHandle.nullDevice
            try process.run()
            process.waitUntilExit()
            try #require(process.terminationStatus == 0)
        }
        func makeApp(_ version: String, in name: String, id: String = "com.pixelcap.app") throws -> URL {
            let app = folder.appending(path: "\(name)/PixelCap.app")
            try files.createDirectory(at: app.appending(path: "Contents/MacOS"), withIntermediateDirectories: true)
            try files.copyItem(atPath: "/usr/bin/true", toPath: app.appending(path: "Contents/MacOS/PixelCap").path)
            let info: NSDictionary = ["CFBundleIdentifier": id, "CFBundleShortVersionString": version, "CFBundleExecutable": "PixelCap", "CFBundlePackageType": "APPL"]
            try info.write(to: app.appending(path: "Contents/Info.plist"))
            try tool("/usr/bin/codesign", "--force", "--sign", "-", app.path)
            return app
        }
        let key = Curve25519.Signing.PrivateKey()
        func publish(_ app: URL, as version: String, signedBy signer: Curve25519.Signing.PrivateKey) throws -> Release {
            let zip = app.deletingLastPathComponent().appending(path: "app.zip")
            try tool("/usr/bin/ditto", "-c", "-k", "--keepParent", app.path, zip.path)
            let signature = zip.appendingPathExtension("sig")
            try Data(signer.signature(for: Data(contentsOf: zip)).base64EncodedString().utf8).write(to: signature)
            return Release(version: try #require(AppVersion(version)), archive: zip, signature: signature)
        }
        let installed = try makeApp("1.0.0", in: "installed")
        func installedVersion() -> String? {
            NSDictionary(contentsOf: installed.appending(path: "Contents/Info.plist"))?["CFBundleShortVersionString"] as? String
        }
        let updater = Updater(feed: folder, publicKey: key.publicKey.rawRepresentation.base64EncodedString(), current: try #require(AppVersion("1.0.0")))

        let forged = try publish(makeApp("1.1.0", in: "forged"), as: "1.1.0", signedBy: Curve25519.Signing.PrivateKey())
        await #expect(throws: Updater.Failure.self) { try await updater.install(forged, over: installed) }
        let relabelled = try publish(makeApp("0.9.0", in: "relabelled"), as: "1.1.0", signedBy: key)
        await #expect(throws: Updater.Failure.self) { try await updater.install(relabelled, over: installed) }
        let older = try publish(makeApp("0.9.0", in: "older"), as: "0.9.0", signedBy: key)
        await #expect(throws: Updater.Failure.self) { try await updater.install(older, over: installed) }
        let stranger = try publish(makeApp("1.1.0", in: "stranger", id: "com.example.other"), as: "1.1.0", signedBy: key)
        await #expect(throws: Updater.Failure.self) { try await updater.install(stranger, over: installed) }
        #expect(installedVersion() == "1.0.0")

        try await updater.install(publish(makeApp("1.1.0", in: "genuine"), as: "1.1.0", signedBy: key), over: installed)
        #expect(installedVersion() == "1.1.0")
        try tool("/usr/bin/codesign", "--verify", "--strict", installed.path)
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
        panel.show(below: NSRect(x: 1420, y: 876, width: 20, height: 24), visible: screen, animated: false)
        #expect(panel.isVisible && panel.isOpen)
        #expect(panel.frame.size == NSSize(width: 320, height: 516))
        #expect(panel.frame.maxX <= 1440 && panel.frame.maxY <= 876)
        panel.hide(animated: false)
        #expect(!panel.isVisible && !panel.isOpen)
    }

    @Test func genieShape() {
        let shape = Genie(icon: 250...272, panel: 0...320, gap: 4, height: 516)
        // Open: every line is exactly where the panel has it.
        for offset in stride(from: CGFloat(0), through: 516, by: 4) {
            let line = shape.line(offset, progress: 1)
            #expect(line.y == 4 + offset && line.left == 0 && line.right == 320)
        }
        // Closed: all of it is inside the icon.
        #expect(shape.line(516, progress: 0).y <= 0.001)
        for step in 0...20 {
            let progress = CGFloat(step) / 20
            let lines = stride(from: CGFloat(0), through: 516, by: 4).map { shape.line($0, progress: progress) }
            for (upper, lower) in zip(lines, lines.dropFirst()) {
                // It narrows towards the icon and never folds over itself.
                #expect(upper.y < lower.y)
                #expect(upper.left >= lower.left && upper.right <= lower.right)
            }
            #expect(lines.allSatisfy { $0.left >= 0 && $0.left <= 250 && $0.right >= 272 && $0.right <= 320 })
        }
    }

    /// Windows don't animate or take clicks reliably while the display sleeps.
    private static var displayIsAwake: Bool { !NSScreen.screens.isEmpty && Notifier.ownerCanSee }

    /// Plays the real animation, including a change of mind halfway.
    @Test(.enabled(if: displayIsAwake)) @MainActor func genieOpensClosesAndTurnsAround() async throws {
        let panel = PanelWindow(rootView: PanelView(state: PanelState(mode: .auto, limit: 80, reason: "", toppingUp: false, launchAtLogin: false)))
        let visible = try #require(NSScreen.screens.first).visibleFrame
        let icon = NSRect(x: visible.midX, y: visible.maxY, width: 22, height: 22)
        func settle() async throws {
            for _ in 0..<100 where panel.genie != nil { try await Task.sleep(for: .milliseconds(30)) }
            // As a Bool, because printing a window crashes the test runner.
            let finished = panel.genie == nil
            #expect(finished)
        }
        panel.show(below: icon, visible: visible, animated: true)
        #expect(panel.isOpen && !panel.isVisible && panel.genie != nil)
        try await settle()
        #expect(panel.isVisible)
        panel.hide(animated: true)
        #expect(!panel.isOpen && !panel.isVisible && panel.genie != nil)
        panel.show(below: icon, visible: visible, animated: true)
        try await settle()
        #expect(panel.isOpen && panel.isVisible)
        panel.hide(animated: true)
        try await settle()
        #expect(!panel.isOpen && !panel.isVisible)
    }

    /// Sends real mouse events to the real window.
    @Test(.enabled(if: displayIsAwake)) @MainActor func buttonsRespondToClicks() async throws {
        var log: [String] = []
        let actions = PanelActions(
            select: { log.append($0.rawValue) }, step: { log.append("step \($0)") }, topUp: { log.append("top up") },
            login: { log.append("login") }, reminders: { log.append("reminders") }, retry: { log.append("retry") }, update: { log.append("update") }, quit: { log.append("quit") })
        let state = PanelState(mode: .manual, limit: 85, reason: "", toppingUp: false, launchAtLogin: false, problem: .limitNotSet, insight: insight, charts: sampleCharts, update: .available("1.0.0"))
        let panel = PanelWindow(rootView: PanelView(state: state, actions: actions))
        panel.show(below: NSRect(x: 600, y: 876, width: 20, height: 24), visible: NSRect(x: 0, y: 0, width: 1440, height: 900), animated: false)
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
        try await click(230, 22)   // update
        #expect(log == ["update"])
        log = []
        try await click(284, 22)   // open the menu
        try await click(200, 68)   // launch at login
        try await click(200, 100)  // reminders
        try await click(200, 174)  // quit
        #expect(log == ["login", "reminders", "quit"])
        log = []
        try await click(40, 409)   // outside the menu: closes it without pressing AUTO
        #expect(log.isEmpty)
        try await click(66, 409)
        #expect(log == ["auto"])
        log = []
        try await click(284, 22)
        try await click(200, 132)  // for the nerds
        try await click(66, 409)   // AUTO isn't on that page
        try await click(230, 141)  // graphs
        #expect(log.isEmpty)
        try await click(26, 19)    // back
        try await click(66, 409)
        #expect(log == ["auto"])
        // Closing the panel goes back to the main page.
        try await click(284, 22)
        try await click(200, 132)
        panel.hide(animated: false)
        panel.show(below: NSRect(x: 600, y: 876, width: 20, height: 24), visible: NSRect(x: 0, y: 0, width: 1440, height: 900), animated: false)
        try await Task.sleep(for: .milliseconds(200))
        try await click(66, 409)
        #expect(log == ["auto", "auto"])
    }

    /// Four made-up weeks: quiet mornings, heavy Wednesday afternoons, one gap.
    private var sampleCharts: UsageCharts {
        let calendar = Calendar.current
        var days: [String] = [], sessions: [UnpluggedSession] = []
        for ago in 0..<28 where ago != 12 && ago != 13 {
            let day = calendar.startOfDay(for: calendar.date(byAdding: .day, value: -ago, to: .now)!)
            let parts = calendar.dateComponents([.year, .month, .day, .weekday], from: day)
            days.append(String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!))
            if ago % 9 == 4 { continue }
            let heavy = parts.weekday == 4
            let start = day.addingTimeInterval(Double(heavy ? 13 : 9 + ago % 4) * 3600)
            sessions.append(UnpluggedSession(start: start, end: start.addingTimeInterval(Double(heavy ? 5 : 2 + ago % 3) * 3600),
                                             startPercent: 100, endPercent: 100 - (heavy ? 72 + ago % 8 : 18 + ago * 7 % 30)))
        }
        return UsageCharts(history: UsageHistory(sessions: sessions, days: days), now: .now, calendar: calendar)
    }

    private var insight: Insight { LimitPlanner.explain(history: UsageHistory(), now: .now, calendar: .current) }

    /// The repo's Resources, or a packaged app's when PIXELCAP_RESOURCES is set.
    private var resources: URL {
        if let path = ProcessInfo.processInfo.environment["PIXELCAP_RESOURCES"] { return URL(filePath: path) }
        return URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appending(path: "Resources")
    }

    @Test @MainActor func artworkLoads() throws {
        Art.folder = resources.appending(path: "Art")
        #expect(Art.names.count == 7)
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
                   topUp: Bool = false, problem: PanelState.Problem? = nil, daypart: Daypart = .night, update: PanelState.Update? = nil) -> PanelState {
            PanelState(battery: BatteryInfo(percent: percent, onAC: status != .onBattery, isCharging: status == .charging), status: status,
                       health: 89, cycles: 340, temperature: temperature, mode: mode, limit: limit, reason: reason,
                       toppingUp: topUp, launchAtLogin: true, problem: problem, daypart: daypart, update: update)
        }
        let enough = "80% IS ENOUGH TODAY"
        try write(PanelView(state: state(80, .holding, .auto, 80, enough, daypart: .day)), to: folder.appending(path: "day.png"), scale: 2)
        try write(PanelView(state: state(80, .holding, .auto, 80, enough, daypart: .night)), to: folder.appending(path: "night.png"), scale: 2)
        let rows: [[PanelView]] = [[
            PanelView(state: state(62, .charging, .auto, 95, "95% - BUSY FROM 12PM", daypart: .day)),
            PanelView(state: state(84, .holding, .manual, 85, update: .available("1.0.0"))),
            PanelView(state: state(15, .onBattery, .off, nil, update: .installing)),
            PanelView(state: state(71, .charging, .manual, 80, temperature: 41.2, daypart: .day)),
        ], [
            PanelView(state: state(100, .full, .manual, 100, daypart: .day)),
            PanelView(state: state(90, .charging, .auto, 100, topUp: true, problem: .reminders)),
            PanelView(state: state(100, .onBattery, .auto, 80, "LEARNING 6/10 DAYS", daypart: .day), menuOpen: true),
            PanelView(state: PanelState(mode: .auto, limit: 80, reason: "LEARNING 0/10 DAYS", toppingUp: false, launchAtLogin: false, problem: .unsupported)),
        ]]
        let sheet = VStack(spacing: 24) {
            ForEach(rows.indices, id: \.self) { row in
                HStack(spacing: 24) { ForEach(rows[row].indices, id: \.self) { rows[row][$0] } }
            }
        }.padding(24).background(Color(hex: 0x070B1B))
        try write(sheet, to: folder.appending(path: "states.png"), scale: 2)

        var ready = insight
        ready.plan = Plan(limit: 95, reason: .busy(fromHour: 13))
        (ready.stretches, ready.biggestDrop, ready.weekdays, ready.weekendDays) = (126, 88, 20, 3)
        (ready.dayName, ready.usual, ready.routine) = ("WEDNESDAY", 35, 75)
        let nerds = HStack(spacing: 24) {
            NerdsView(insight: insight) {}.frame(width: 320, height: 516).background(Theme.bg)
            NerdsView(insight: ready) {}.frame(width: 320, height: 516).background(Theme.bg)
            NerdsView(insight: ready, charts: UsageCharts(history: UsageHistory(), now: .now, calendar: .current), page: .graphs) {}
                .frame(width: 320, height: 516).background(Theme.bg)
            NerdsView(insight: ready, charts: sampleCharts, page: .graphs) {}
                .frame(width: 320, height: 516).background(Theme.bg)
            BarChart(title: "DAILY DROP", bars: sampleCharts.days.map { .init(label: $0.label, value: $0.drop) }, ticks: [], line: 60, glow: Glow(.hot), hovered: 9)
                .padding(20).background(Theme.bg)
        }
        try write(nerds, to: folder.appending(path: "nerds.png"), scale: 2)

        // The genie, from a picture of the real window.
        let panel = PanelWindow(rootView: PanelView(state: state(62, .charging, .auto, 95, "95% - BUSY FROM 12PM", daypart: .day)))
        panel.show(below: NSRect(x: 900, y: 876, width: 22, height: 22), visible: NSRect(x: 0, y: 0, width: 1060, height: 876), animated: false)
        defer { panel.hide(animated: false) }
        let picture = try #require(panel.picture())
        let frames = try stride(from: CGFloat(1), to: 0, by: -0.125).map { progress in
            let genie = GenieWindow(image: picture, panel: panel.frame, anchor: NSRect(x: 900, y: 876, width: 22, height: 22), opening: false) {}
            genie.move(to: progress)
            let size = genie.frame.size
            let context = try #require(CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                                                 space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            genie.contentView?.layer?.render(in: context)
            return try #require(context.makeImage())
        }
        try write(HStack(spacing: 12) { ForEach(frames.indices, id: \.self) { Image(decorative: frames[$0], scale: 1) } }.padding(12).background(.gray),
                  to: folder.appending(path: "genie.png"), scale: 1)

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
