import AppKit
import CryptoKit
@testable import PixelCapCore
import SwiftUI
import Testing
@testable import PixelCap

@Suite(.serialized) struct AppTests {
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

    @Test func storesRejectsOversizedAndNonRegularFiles() throws {
        let files = FileManager.default
        let stores = temporaryStores()
        defer { try? files.removeItem(at: stores.folder) }
        try files.createDirectory(at: stores.folder, withIntermediateDirectories: true)

        let custom = try Settings(mode: .manual, manualLimit: 90)
        let encodedSettings = try JSONEncoder().encode(custom)
        let settingsURL = stores.folder.appending(path: "settings.json")
        let historyURL = stores.folder.appending(path: "history.json")

        // Exact limit succeeds; one byte over falls back to defaults.
        let exactSettings = encodedSettings + Data(repeating: 0x20, count: Stores.Limit.settings - encodedSettings.count)
        try exactSettings.write(to: settingsURL)
        #expect(stores.loadSettings() == custom)
        try (exactSettings + Data([0x20])).write(to: settingsURL)
        #expect(stores.loadSettings() == .defaults)

        var history = UsageHistory()
        history.record(percent: 80, onAC: false, at: .now, calendar: .current)
        let encodedHistory = try JSONEncoder().encode(history)
        try (encodedHistory + Data(repeating: 0x20, count: Stores.Limit.history - encodedHistory.count + 1)).write(to: historyURL)
        #expect(stores.loadHistory() == UsageHistory())

        // Symlinks, directories, and FIFOs are rejected and load defaults without hanging.
        let realTarget = stores.folder.appending(path: "real-settings.json")
        try encodedSettings.write(to: realTarget)
        try files.removeItem(at: settingsURL)
        try files.createSymbolicLink(at: settingsURL, withDestinationURL: realTarget)
        #expect(stores.loadSettings() == .defaults)

        try files.removeItem(at: settingsURL)
        try files.createDirectory(at: settingsURL, withIntermediateDirectories: true)
        #expect(stores.loadSettings() == .defaults)

        try files.removeItem(at: settingsURL)
        #expect(mkfifo(settingsURL.path, 0o600) == 0)
        #expect(stores.loadSettings() == .defaults)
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
        var output: [String] = []
        #expect(Restore.run(stores: stores, limiter: limiter, write: { output.append($0) }) == 0)
        #expect(limiter.state == LimiterState(limit: 100, limitOn: false, optimizedOn: true))
        #expect(stores.loadSettings().mode == .off)
        #expect(stores.loadSettings().savedOptimizedCharging == nil)
        #expect(output == ["Normal charging restored."])
    }

    @Test func restoreClearsLimitWhenSettingsAreMissingOrCorrupt() throws {
        // Missing settings.json (e.g. deleted before uninstall): clears active limit and advises checking Optimized Charging.
        do {
            let stores = temporaryStores()
            defer { try? FileManager.default.removeItem(at: stores.folder) }
            let limiter = FakeLimiter()
            var output: [String] = []
            #expect(Restore.run(stores: stores, limiter: limiter, write: { output.append($0) }) == 0)
            #expect(limiter.state == LimiterState(limit: 100, limitOn: false, optimizedOn: false))
            #expect(stores.isFirstRun)
            #expect(output.count == 2)
            #expect(output[1].contains("Optimized Battery Charging"))
            #expect(output[1].contains("System Settings"))
        }
        // Corrupt settings.json: clears active limit, resets mode to OFF, and advises checking Optimized Charging.
        do {
            let stores = temporaryStores()
            defer { try? FileManager.default.removeItem(at: stores.folder) }
            try FileManager.default.createDirectory(at: stores.folder, withIntermediateDirectories: true)
            try Data("{corrupt".utf8).write(to: stores.folder.appending(path: "settings.json"))
            let limiter = FakeLimiter()
            var output: [String] = []
            #expect(Restore.run(stores: stores, limiter: limiter, write: { output.append($0) }) == 0)
            #expect(limiter.state == LimiterState(limit: 100, limitOn: false, optimizedOn: false))
            #expect(stores.loadSettings().mode == .off)
            #expect(output.count == 2)
            #expect(output[1].contains("Optimized Battery Charging"))
        }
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

    /// Reopens a fake app once, only after the old process exits, whatever its path. Leaves it closed
    /// if it was quit straight away, and gives up on one that can't open.
    @Test func updaterReopensAfterQuit() async throws {
        // As in an app opened from Finder.
        for name in ["LANG", "LC_ALL", "LC_CTYPE"] { unsetenv(name) }
        let files = FileManager.default
        let folder = files.temporaryDirectory.resolvingSymlinksInPath()
            .appending(path: "PixelCapReopen-\(UUID().uuidString)")
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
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

        // Tiny real binary: logs its PID to "<app>.log", then quits after 0.3 s if "<app>.exit" exists or stays alive for a minute at most.
        let source = folder.appending(path: "fake.c")
        let binary = folder.appending(path: "fake")
        let cCode = """
            #include <mach-o/dyld.h>
            #include <signal.h>
            #include <stdio.h>
            #include <string.h>
            #include <unistd.h>
            static volatile sig_atomic_t alive = 1;
            static void stop(int s) { (void)s; alive = 0; }
            int main(void) {
                signal(SIGTERM, stop);
                char app[4096], path[4200];
                uint32_t size = sizeof(app);
                if (_NSGetExecutablePath(app, &size) != 0) return 2;
                for (int i = 0; i < 3; i++) {
                    char *slash = strrchr(app, '/');
                    if (!slash) return 2;
                    *slash = '\\0';
                }
                snprintf(path, sizeof(path), "%s.log", app);
                FILE *f = fopen(path, "a");
                if (f) { fprintf(f, "%d\\n", (int)getpid()); fclose(f); }
                snprintf(path, sizeof(path), "%s.exit", app);
                if (access(path, F_OK) == 0) { usleep(300000); return 0; }
                for (int i = 0; alive && i < 1200; i++) usleep(50000);
                return 0;
            }
            """
        try Data(cCode.utf8).write(to: source)
        try tool("/usr/bin/clang", "-O2", "-o", binary.path, source.path)

        func makeFakeApp(at relativePath: String, quitsSoon: Bool = false) throws -> (app: URL, log: URL) {
            let app = folder.appending(path: relativePath)
            let exe = app.appending(path: "Contents/MacOS/PixelCap")
            try files.createDirectory(at: exe.deletingLastPathComponent(), withIntermediateDirectories: true)
            try files.copyItem(at: binary, to: exe)
            let info: NSDictionary = [
                "CFBundleIdentifier": "com.pixelcap.test.reopen.\(UUID().uuidString)",
                "CFBundleShortVersionString": "1.0.0",
                "CFBundleExecutable": "PixelCap",
                "CFBundlePackageType": "APPL",
                "LSUIElement": true,
            ]
            try info.write(to: app.appending(path: "Contents/Info.plist"))
            try tool("/usr/bin/codesign", "--force", "--sign", "-", app.path)
            if quitsSoon {
                try Data().write(to: URL(filePath: app.path + ".exit"))
            }
            return (app, URL(filePath: app.path + ".log"))
        }

        func loggedPIDs(_ log: URL) -> [pid_t] {
            guard let text = try? String(contentsOf: log, encoding: .utf8) else { return [] }
            return text.split(separator: "\n").compactMap { pid_t($0) }
        }

        // The script can see the app before it has written its first line.
        func firstLaunch(_ log: URL) async throws {
            for _ in 0..<100 where loggedPIDs(log).isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        }

        func stopLogged(_ log: URL) {
            for pid in Set(loggedPIDs(log)) where kill(pid, 0) == 0 {
                kill(pid, SIGTERM)
                for _ in 0..<20 where kill(pid, 0) == 0 { usleep(25_000) }
            }
        }

        // 1. Waits for the old process to exit, and stops once running.
        let (normalApp, normalLog) = try makeFakeApp(at: "My Äpps [x]+/Fake PixelCap (1).app")
        defer { stopLogged(normalLog) }
        let old = Process()
        old.executableURL = URL(filePath: "/bin/sleep")
        old.arguments = ["30"]
        try old.run()
        defer { if old.isRunning { old.terminate(); old.waitUntilExit() } }

        let reopen = try Updater.reopenAfterQuit(normalApp, waitingFor: old.processIdentifier)
        defer { if reopen.isRunning { reopen.terminate(); reopen.waitUntilExit() } }

        try await Task.sleep(for: .milliseconds(500))
        #expect(loggedPIDs(normalLog).isEmpty)

        old.terminate()
        old.waitUntilExit()
        reopen.waitUntilExit()

        try await firstLaunch(normalLog)
        let pids = loggedPIDs(normalLog)
        #expect(reopen.terminationStatus == 0)
        #expect(pids.count == 1)
        if let pid = pids.first { #expect(kill(pid, 0) == 0) }

        // 2. Quit 0.3 s after opening: stays quit. The path is in the wrong case, which macOS allows.
        let (_, quitLog) = try makeFakeApp(at: "Quit/Fake PixelCap.app", quitsSoon: true)
        defer { stopLogged(quitLog) }
        let quit = try Updater.reopenAfterQuit(folder.appending(path: "quit/fake pixelcap.app"), waitingFor: old.processIdentifier)
        quit.waitUntilExit()
        try await firstLaunch(quitLog)
        #expect(quit.terminationStatus == 0)
        #expect(loggedPIDs(quitLog).count == 1)

        // 3. Can't open: gives up.
        let broken = try Updater.reopenAfterQuit(folder.appending(path: "Missing.app"), waitingFor: old.processIdentifier)
        broken.waitUntilExit()
        #expect(broken.terminationStatus != 0)
    }

    /// All fifteen icons, pixel for pixel.
    @Test func menuBarIconMatchesTheDesign() throws {
        let design = resources.deletingLastPathComponent().appending(path: "Design/Icons/menu-grids.json")
        let grids = try JSONDecoder().decode([String: [String]].self, from: Data(contentsOf: design))
        #expect(grids.count == 15)
        for (name, status) in [("visor", StatusLabel.onBattery), ("bolt", .charging), ("lock", .holding)] {
            for bars in 0...4 {
                let pixels = MenuBarIcon.pixels(MenuBarIconModel(percent: bars * 25, status: status))
                #expect(pixels.map { String($0.map { $0 ? "#" : "." }) } == grids["\(name)-\(bars)"], "\(name)-\(bars)")
            }
        }
        let image = MenuBarIcon.image(MenuBarIconModel(percent: 50, status: .full))
        #expect(image.isTemplate && image.size == NSSize(width: 18, height: 18))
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
    private static var displayIsAwake: Bool { !NSScreen.screens.isEmpty && Notifier.ownerCanSee && !screenIsLocked }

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

    /// The closed panel lets go of its unpacked pictures and reloads them on the next opening.
    @Test @MainActor func closingReleasesPictures() throws {
        Art.folder = resources.appending(path: "Art")
        let panel = PanelWindow(rootView: PanelView(state: PanelState(mode: .auto, limit: 80, reason: "", toppingUp: false, launchAtLogin: false)))
        let visible = NSRect(x: 0, y: 0, width: 1440, height: 900)
        let icon = NSRect(x: 700, y: 900, width: 22, height: 22)
        for name in Art.names { _ = Art.image(name) }
        #expect(Art.cachedCount == 61)
        panel.show(below: icon, visible: visible, animated: false)
        panel.hide(animated: false)
        #expect(Art.cachedCount == 0)
        #expect(Art.image(Art.labSky) != nil)
        #expect(Art.cachedCount == 1)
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
        #expect(Art.names.count == 61)
        for name in Art.names {
            let image = try #require(Art.image(name), "missing \(name)")
            let pixels = try #require(image.representations.first)
            let expected: (w: Int, h: Int, opaqueOnly: Bool)
            if name.hasPrefix("sky-") {
                expected = (640, 320, true)
            } else if name.hasPrefix("clouds-") {
                expected = (1280, 320, false)
            } else if name.hasPrefix("city-") {
                expected = (640, 320, false)
            } else if name.hasPrefix("volt-") {
                expected = (298, 298, false)
            } else if name == Art.labSky {
                expected = (640, 156, true)
            } else if name == Art.labClouds {
                expected = (1280, 156, false)
            } else if name == Art.labFront {
                expected = (640, 156, false)
            } else if name.hasPrefix("lab-cape-") {
                expected = (77, 58, false)
            } else if name.hasPrefix("lab-bubbles-") {
                expected = (31, 41, false)
            } else if name.hasPrefix("lab-wave-") {
                expected = (70, 31, false)
            } else {
                Issue.record("Unexpected art asset \(name)")
                continue
            }
            #expect(pixels.pixelsWide == expected.w, "\(name) width")
            #expect(pixels.pixelsHigh == expected.h, "\(name) height")
            if expected.opaqueOnly {
                let bmp = try #require(pixels as? NSBitmapImageRep)
                let ptr = try #require(bmp.bitmapData)
                if bmp.samplesPerPixel >= 4 {
                    for y in 0..<bmp.pixelsHigh {
                        for x in 0..<bmp.pixelsWide {
                            #expect(ptr[y * bmp.bytesPerRow + x * bmp.samplesPerPixel + 3] == 255, "\(name) must be opaque")
                        }
                    }
                }
            } else {
                #expect(pixels.hasAlpha, "\(name) should have alpha")
            }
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
                   topUp: Bool = false, problem: PanelState.Problem? = nil, time: TimeOfDay = .night, update: PanelState.Update? = nil) -> PanelState {
            PanelState(battery: BatteryInfo(percent: percent, onAC: status != .onBattery, isCharging: status == .charging), status: status,
                       health: 89, cycles: 340, temperature: temperature, mode: mode, limit: limit, reason: reason,
                       toppingUp: topUp, launchAtLogin: true, problem: problem, sceneTime: SceneTime(time), update: update)
        }
        let enough = "80% IS ENOUGH TODAY"
        try write(PanelView(state: state(80, .holding, .auto, 80, enough, time: .afternoon)), to: folder.appending(path: "day.png"), scale: 2)
        try write(PanelView(state: state(80, .holding, .auto, 80, enough, time: .night)), to: folder.appending(path: "night.png"), scale: 2)
        var asking = state(80, .holding, .manual, 80)
        asking.explainingHelper = true
        try write(PanelView(state: asking), to: folder.appending(path: "helper.png"), scale: 2)
        let rows: [[PanelView]] = [[
            PanelView(state: state(62, .charging, .auto, 95, "95% - BUSY FROM 12PM", time: .afternoon)),
            PanelView(state: state(84, .holding, .manual, 85, update: .available("1.0.0"))),
            PanelView(state: state(15, .onBattery, .off, nil, update: .installing)),
            PanelView(state: state(71, .charging, .manual, 80, temperature: 41.2, time: .afternoon)),
        ], [
            PanelView(state: state(100, .full, .manual, 100, time: .afternoon)),
            PanelView(state: state(90, .charging, .auto, 100, topUp: true, problem: .reminders)),
            PanelView(state: state(100, .onBattery, .auto, 80, "LEARNING 6/10 DAYS", time: .afternoon), menuOpen: true),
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
            NerdsView(insight: insight, page: .numbers) {}.frame(width: 320, height: 516).background(Theme.bg)
            NerdsView(insight: ready, page: .numbers) {}.frame(width: 320, height: 516).background(Theme.bg)
            NerdsView(insight: ready, charts: UsageCharts(history: UsageHistory(), now: .now, calendar: .current), page: .graphs) {}
                .frame(width: 320, height: 516).background(Theme.bg)
            NerdsView(insight: ready, charts: sampleCharts, page: .graphs) {}
                .frame(width: 320, height: 516).background(Theme.bg)
            BarChart(title: "DAILY DROP", bars: sampleCharts.days.map { .init(label: $0.label, value: $0.drop) }, ticks: [], line: 60, glow: Glow(.hot), hovered: 9)
                .padding(20).background(Theme.bg)
        }
        try write(nerds, to: folder.appending(path: "nerds.png"), scale: 2)

        // The genie, from a picture of the real window.
        let panel = PanelWindow(rootView: PanelView(state: state(62, .charging, .auto, 95, "95% - BUSY FROM 12PM", time: .afternoon)))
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

        // Phase 1 mid-animation frames at the exact storyboard times.
        let dayPanelState = PanelState(
            battery: BatteryInfo(percent: 80, onAC: true, isCharging: false), status: .holding,
            health: 89, cycles: 340, temperature: 31.5, mode: .auto, limit: 80, reason: enough,
            toppingUp: false, launchAtLogin: true, sceneTime: SceneTime(.afternoon), insight: ready, charts: sampleCharts
        )

        // 01 Genie: 0 / 52 / 104 / 156 / 208 / 260 ms (opening with empty meter).
        let openPanel = PanelWindow(rootView: PanelView(state: dayPanelState))
        openPanel.show(below: NSRect(x: 500 + 148, y: 876, width: 24, height: 22), visible: NSRect(x: 0, y: 0, width: 1440, height: 876), animated: true)
        let emptyPicture = try #require(openPanel.genie?.picture)
        let genieAnchor = NSRect(x: openPanel.frame.minX + 148, y: openPanel.frame.maxY + 4, width: 24, height: 22)
        openPanel.hide(animated: false)
        let genieTimes = [0, 52, 104, 156, 208, 260]
        let genieMidFrames = try genieTimes.map { ms -> CGImage in
            let g = GenieWindow(image: emptyPicture, panel: openPanel.frame, anchor: genieAnchor, opening: true) {}
            g.move(to: CGFloat(ms) / CGFloat(Motion.genieOpenMs))
            let size = g.frame.size
            let w = Int(size.width * 2), h = Int(size.height * 2)
            let ctx = try #require(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            ctx.scaleBy(x: 2, y: 2)
            g.contentView?.layer?.render(in: ctx)
            return try #require(ctx.makeImage())
        }
        try write(HStack(spacing: 16) {
            ForEach(genieMidFrames.indices, id: \.self) { i in
                Image(decorative: genieMidFrames[i], scale: 2)
                    .frame(width: 320, height: 520, alignment: .bottom)
                    .background(Color(hex: 0x070B1B))
            }
        }.padding(16).background(Color(hex: 0x070B1B)), to: folder.appending(path: "mid-01-genie.png"), scale: 2)

        // 02 Main -> For the Nerds: 0 / 50 / 100 / 150 / 200 ms.
        let navTimes = [0, 50, 100, 150, 200]
        try write(HStack(spacing: 16) {
            ForEach(navTimes, id: \.self) { ms in
                PanelView(state: dayPanelState, nerdsOpen: ms > 0, pageSlideOverride: CGFloat(ms) / CGFloat(Motion.pageSlideMs))
            }
        }.padding(16).background(Color(hex: 0x070B1B)), to: folder.appending(path: "mid-02-navigation.png"), scale: 2)

        // 05 Mode selector (AUTO -> MANUAL, cyan): 0 / 30 / 60 / 90 / 120 / 150 ms.
        let modeTimes = [0, 30, 60, 90, 120, 150]
        let autoBounds = Motion.tabBounds(index: 0, count: 3, width: 280)
        let manualBounds = Motion.tabBounds(index: 1, count: 3, width: 280)
        try write(HStack(spacing: 16) {
            ForEach(modeTimes, id: \.self) { ms in
                let eased = Motion.ease(Double(ms) / Double(Motion.modeSlideMs))
                let left = Motion.lerp(autoBounds.left, manualBounds.left, eased)
                let right = Motion.lerp(autoBounds.right, manualBounds.right, eased)
                ModeTabs(mode: .manual, glow: Glow(.holding), indicatorOverride: (left, right)) { _ in }
                    .frame(width: 280)
                    .padding(16)
                    .background(Theme.bg)
            }
        }.padding(16).background(Color(hex: 0x070B1B)), to: folder.appending(path: "mid-05-selector.png"), scale: 2)

        // 06 Battery fill (opening 260..500 ms, 80% charge & 80% limit): 260 / 308 / 356 / 404 / 452 / 500 ms.
        let fillTimes = [260, 308, 356, 404, 452, 500]
        let target80 = Motion.meterFillWidth(percent: 80)
        try write(HStack(spacing: 16) {
            ForEach(fillTimes, id: \.self) { ms in
                let eased = Motion.ease(Double(ms - 260) / Double(Motion.batteryOpenMs))
                let width = Motion.lerp(0, target80, eased)
                VStack(spacing: 8) {
                    HStack {
                        PixelNumber(text: "80%", cell: 5).foregroundStyle(Theme.text)
                        Spacer()
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 7) {
                                PixelArt(rows: ["#.#", "#.#", "#.#"], cell: 4)
                                Text("HOLDING").font(Theme.font(14, bold: true))
                            }.foregroundStyle(Glow(.holding).main)
                            Text("LIMIT 80%").font(Theme.font(12)).foregroundStyle(Theme.textMuted)
                        }
                    }
                    BatteryMeter(percent: 80, limit: 80, glow: Glow(.holding), fillOverride: width)
                }
                .padding(20)
                .frame(width: 320)
                .background(Theme.bg)
            }
        }.padding(16).background(Color(hex: 0x070B1B)), to: folder.appending(path: "mid-06-battery.png"), scale: 2)

        // 07 Limit marker and stripes (80 -> 95% cap at 62% charge): 0 / 40 / 80 / 120 / 160 ms.
        let limitTimes = [0, 40, 80, 120, 160]
        let cap80 = Motion.limitLocalX(80)
        let cap95 = Motion.limitLocalX(95)
        try write(HStack(spacing: 16) {
            ForEach(limitTimes, id: \.self) { ms in
                let eased = Motion.ease(Double(ms) / Double(Motion.limitTravelMs))
                let cap = Motion.lerp(cap80, cap95, eased)
                VStack(spacing: 8) {
                    HStack {
                        PixelNumber(text: "62%", cell: 5).foregroundStyle(Theme.text)
                        Spacer()
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 7) {
                                Bolt().frame(width: 9, height: 12)
                                Text("CHARGING").font(Theme.font(14, bold: true))
                            }.foregroundStyle(Glow(.charging).main)
                            Text("LIMIT 95%").font(Theme.font(12)).foregroundStyle(Theme.textMuted)
                        }
                    }
                    BatteryMeter(percent: 62, limit: 95, glow: Glow(.charging), capOverride: cap)
                }
                .padding(20)
                .frame(width: 320)
                .background(Theme.bg)
            }
        }.padding(16).background(Color(hex: 0x070B1B)), to: folder.appending(path: "mid-07-limit.png"), scale: 2)

        // 09 Settings reveal (over day panel): 0 / 35 / 70 / 105 / 140 ms.
        let settingsTimes = [0, 35, 70, 105, 140]
        try write(HStack(spacing: 16) {
            ForEach(settingsTimes, id: \.self) { ms in
                let eased = Motion.ease(Double(ms) / Double(Motion.settingsOpenMs))
                PanelView(state: dayPanelState, menuOpen: true, menuRevealOverride: CGFloat(eased))
            }
        }.padding(16).background(Color(hex: 0x070B1B)), to: folder.appending(path: "mid-09-settings.png"), scale: 2)

        // 10 Graph bars and pointer (Daily Drop, slot 10 enters at 220 ms): 0 / 55 / 110 / 220 / 250 / 280 ms.
        let graphTimes = [0, 55, 110, 220, 250, 280]
        let dailyBars = sampleCharts.days.map { BarChart.Bar(label: $0.label, value: $0.drop) }
        try write(HStack(spacing: 16) {
            ForEach(graphTimes, id: \.self) { ms in
                let growth = CGFloat(Motion.ease(Double(min(ms, Motion.graphEntryMs)) / Double(Motion.graphEntryMs)))
                let hovered: Int? = ms >= 220 ? 9 : nil
                let highlight = ms >= 220 ? CGFloat(Motion.ease(Double(ms - 220) / Double(Motion.graphHighlightInMs))) : 0
                BarChart(title: "DAILY DROP", bars: dailyBars, ticks: [], line: LimitPlanner.comfortableDrop,
                         glow: Glow(.holding), hovered: hovered, growth: growth, highlightOpacityOverride: highlight)
                    .padding(18)
                    .background(Theme.bg)
            }
        }.padding(16).background(Color(hex: 0x070B1B)), to: folder.appending(path: "mid-10-graphs.png"), scale: 2)

        // Phase 2 screens & mid-animation frames (all made-up fixtures).
        var snapCal = Calendar(identifier: .gregorian)
        snapCal.timeZone = TimeZone(secondsFromGMT: 0)!
        snapCal.firstWeekday = 1
        let snapNow = snapCal.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 10, minute: 0))! // Wednesday
        let thisWeekStart = snapCal.dateInterval(of: .weekOfYear, for: snapNow)!.start
        let lastWeekStart = snapCal.dateInterval(of: .weekOfYear, for: snapCal.date(byAdding: .weekOfYear, value: -1, to: snapNow)!)!.start
        let today2pm = snapCal.date(bySettingHour: 14, minute: 0, second: 0, of: snapNow)!

        func makeInsight(limit: Int, reason: Plan.Reason, weekdays: Int, weekends: Int) -> Insight {
            var copy = insight
            copy.plan = Plan(limit: limit, reason: reason)
            copy.weekdays = weekdays
            copy.weekendDays = weekends
            return copy
        }

        // 01-day-two
        let dayTwoInsight = makeInsight(limit: 80, reason: .learning(recorded: 1, needed: 4), weekdays: 0, weekends: 1)
        let dayTwoFindings = UsageFindings(history: UsageHistory(), now: snapNow, calendar: snapCal)
        let dayTwoLearning = LearningProgress(dayTwoInsight, heavyPeriods: [])
        try write(
            NerdsView(insight: dayTwoInsight, findings: dayTwoFindings, learning: dayTwoLearning, charts: sampleCharts,
                      now: snapNow, calendar: snapCal, page: .findings, findingsSubpage: .routine) {}
                .frame(width: 320, height: 516).background(Theme.bg),
            to: folder.appending(path: "p2-screen-01-day-two.png"), scale: 2
        )

        // 02-halfway & 02-halfway-habits
        let halfwayInsight = makeInsight(limit: 80, reason: .learning(recorded: 6, needed: 10), weekdays: 6, weekends: 4)
        var halfwayFindings = UsageFindings(history: UsageHistory(), now: snapNow, calendar: snapCal)
        halfwayFindings.busiest = [.init(weekday: 7, averageDrop: 48), .init(weekday: 1, averageDrop: 40)]
        halfwayFindings.weekdays = nil
        halfwayFindings.weekendDays = .init(typicalUse: 42, unplugMinute: 10 * 60 + 30)
        halfwayFindings.change = nil
        halfwayFindings.weeks = [
            .init(start: thisWeekStart, daysRecorded: 3, stretches: 3, used: 83, biggestDrop: 36, unplugged: TimeInterval((8 * 60 + 20) * 60)),
            .init(start: lastWeekStart, daysRecorded: 7, stretches: 6, used: 145, biggestDrop: 44, unplugged: TimeInterval((15 * 60 + 4) * 60)),
        ]
        let halfwayLearning = LearningProgress(halfwayInsight, heavyPeriods: [])
        try write(
            NerdsView(insight: halfwayInsight, findings: halfwayFindings, learning: halfwayLearning, charts: sampleCharts,
                      now: snapNow, calendar: snapCal, page: .findings, findingsSubpage: .routine) {}
                .frame(width: 320, height: 516).background(Theme.bg),
            to: folder.appending(path: "p2-screen-02-halfway.png"), scale: 2
        )
        try write(
            NerdsView(insight: halfwayInsight, findings: halfwayFindings, learning: halfwayLearning, charts: sampleCharts,
                      now: snapNow, calendar: snapCal, page: .findings, findingsSubpage: .habits) {}
                .frame(width: 320, height: 516).background(Theme.bg),
            to: folder.appending(path: "p2-screen-02-halfway-habits.png"), scale: 2
        )

        // 03-heavy & 03-heavy-habits
        let heavyInsight = makeInsight(limit: 95, reason: .busy(fromHour: 14), weekdays: 10, weekends: 4)
        var heavyFindings = UsageFindings(history: UsageHistory(), now: snapNow, calendar: snapCal)
        heavyFindings.heavyPeriods = [.init(start: today2pm, need: 75, limit: 95)]
        heavyFindings.busiest = [.init(weekday: 4, averageDrop: 75), .init(weekday: 5, averageDrop: 62), .init(weekday: 7, averageDrop: 55)]
        heavyFindings.weekdays = .init(typicalUse: 125, unplugMinute: 12 * 60 + 30)
        heavyFindings.weekendDays = .init(typicalUse: 42, unplugMinute: 9 * 60 + 30)
        heavyFindings.change = .init(before: 82, now: 105)
        heavyFindings.weeks = [
            .init(start: thisWeekStart, daysRecorded: 4, stretches: 12, used: 342, biggestDrop: 75, unplugged: TimeInterval((24 * 60 + 30) * 60)),
            .init(start: lastWeekStart, daysRecorded: 7, stretches: 18, used: 518, biggestDrop: 80, unplugged: TimeInterval((38 * 60 + 15) * 60)),
        ]
        let heavyLearning = LearningProgress(heavyInsight, heavyPeriods: heavyFindings.heavyPeriods)
        try write(
            NerdsView(insight: heavyInsight, findings: heavyFindings, learning: heavyLearning, charts: sampleCharts,
                      now: snapNow, calendar: snapCal, page: .findings, findingsSubpage: .routine) {}
                .frame(width: 320, height: 516).background(Theme.bg),
            to: folder.appending(path: "p2-screen-03-heavy.png"), scale: 2
        )
        try write(
            NerdsView(insight: heavyInsight, findings: heavyFindings, learning: heavyLearning, charts: sampleCharts,
                      now: snapNow, calendar: snapCal, page: .findings, findingsSubpage: .habits) {}
                .frame(width: 320, height: 516).background(Theme.bg),
            to: folder.appending(path: "p2-screen-03-heavy-habits.png"), scale: 2
        )

        // 04-light & 04-light-habits
        let lightInsight = makeInsight(limit: 80, reason: .enough, weekdays: 10, weekends: 4)
        var lightFindings = UsageFindings(history: UsageHistory(), now: snapNow, calendar: snapCal)
        lightFindings.busiest = [.init(weekday: 3, averageDrop: 25), .init(weekday: 6, averageDrop: 21)]
        lightFindings.weekdays = .init(typicalUse: 23, unplugMinute: 9 * 60 + 15)
        lightFindings.weekendDays = .init(typicalUse: 0, unplugMinute: nil)
        lightFindings.change = .init(before: 21, now: 17)
        lightFindings.weeks = [
            .init(start: thisWeekStart, daysRecorded: 3, stretches: 3, used: 32, biggestDrop: 18, unplugged: TimeInterval((4 * 60 + 18) * 60)),
            .init(start: lastWeekStart, daysRecorded: 7, stretches: 7, used: 98, biggestDrop: 25, unplugged: TimeInterval((12 * 60 + 6) * 60)),
        ]
        let lightLearning = LearningProgress(lightInsight, heavyPeriods: [])
        try write(
            NerdsView(insight: lightInsight, findings: lightFindings, learning: lightLearning, charts: sampleCharts,
                      now: snapNow, calendar: snapCal, page: .findings, findingsSubpage: .routine) {}
                .frame(width: 320, height: 516).background(Theme.bg),
            to: folder.appending(path: "p2-screen-04-light.png"), scale: 2
        )
        try write(
            NerdsView(insight: lightInsight, findings: lightFindings, learning: lightLearning, charts: sampleCharts,
                      now: snapNow, calendar: snapCal, page: .findings, findingsSubpage: .habits) {}
                .frame(width: 320, height: 516).background(Theme.bg),
            to: folder.appending(path: "p2-screen-04-light-habits.png"), scale: 2
        )

        // 05-banner
        try write(
            PanelView(state: state(80, .holding, .auto, 80, enough, time: .afternoon),
                      bannerOverride: (.weekdaysReady, 1)),
            to: folder.appending(path: "p2-screen-05-banner.png"), scale: 2
        )

        // Phase 2 storyboard 01: Three tabs (Findings -> Graphs): 0 / 40 / 80 / 120 / 160 ms.
        let tabTimes = [0, 40, 80, 120, 160]
        let labEdges = Motion.tabEdges(count: 3, width: 284)
        try write(HStack(spacing: 16) {
            ForEach(tabTimes, id: \.self) { ms in
                let eased = Motion.ease(Double(ms) / Double(Motion.labTabMs))
                let bounds = Motion.tabIndicatorBounds(fractionalIndex: CGFloat(2 * eased), edges: labEdges)
                PixelTabs(items: NerdsView.Page.allCases, selected: .graphs, title: { $0.rawValue.uppercased() },
                          glow: Glow(.holding), height: 32, bold: true, indicatorOverride: bounds) { _ in }
                    .frame(width: 284)
                    .padding(16)
                    .background(Theme.bg)
            }
        }.padding(16).background(Color(hex: 0x070B1B)), to: folder.appending(path: "p2-mid-01-tabs.png"), scale: 2)

        // Phase 2 storyboard 02: Findings pages (Heavy, Routine -> Habits): 0 / 45 / 90 / 135 / 180 ms.
        let pageTimes = [0, 45, 90, 135, 180]
        try write(HStack(spacing: 16) {
            ForEach(pageTimes, id: \.self) { ms in
                let eased = Motion.ease(Double(ms) / Double(Motion.findingsPageMs))
                NerdsView(insight: heavyInsight, findings: heavyFindings, learning: heavyLearning, charts: sampleCharts,
                          now: snapNow, calendar: snapCal, page: .findings, findingsSubpage: .habits,
                          findingsPageOverride: CGFloat(eased)) {}
                    .frame(width: 320, height: 516).background(Theme.bg)
            }
        }.padding(16).background(Color(hex: 0x070B1B)), to: folder.appending(path: "p2-mid-02-pages.png"), scale: 2)

        // Phase 2 storyboard 03: First progress reveal (Halfway, 6/10 & 4/4 READY): 0 / 60 / 120 / 180 / 240 ms.
        let progressTimes = [0, 60, 120, 180, 240]
        let halfwayRoutine = FindingsCopy.routine(insight: halfwayInsight, findings: halfwayFindings, learning: halfwayLearning, now: snapNow, calendar: snapCal)
        try write(HStack(spacing: 16) {
            ForEach(progressTimes, id: \.self) { ms in
                let reveal = CGFloat(ms) / CGFloat(Motion.progressFillMs)
                VStack(alignment: .leading, spacing: 0) {
                    FindingsRoutineBody(model: halfwayRoutine, reveal: reveal, glow: Glow(.holding))
                }
                .padding(.horizontal, 18)
                .frame(width: 320, height: 160, alignment: .topLeading)
                .offset(y: -67)
                .frame(width: 320, height: 94, alignment: .topLeading)
                .clipped()
                .background(Theme.bg)
            }
        }.padding(16).background(Color(hex: 0x070B1B)), to: folder.appending(path: "p2-mid-03-progress.png"), scale: 2)

        // Phase 2 storyboard 04: Milestone banner (Day panel, WEEKDAYS LEARNED): 0 / 80 / 160 / 3160 / 3220 / 3280 ms.
        let bannerSamples: [(Int, CGFloat)] = [
            (0, 0),
            (80, CGFloat(Motion.ease(80.0 / Double(Motion.bannerEnterMs)))),
            (160, 1),
            (3160, 1),
            (3220, CGFloat(1 - Motion.ease(60.0 / Double(Motion.bannerExitMs)))),
            (3280, 0),
        ]
        try write(HStack(spacing: 16) {
            ForEach(bannerSamples, id: \.0) { _, progress in
                PanelView(state: state(80, .holding, .auto, 80, enough, time: .afternoon),
                          bannerOverride: (.weekdaysReady, progress))
            }
        }.padding(16).background(Color(hex: 0x070B1B)), to: folder.appending(path: "p2-mid-04-banner.png"), scale: 2)

        // Phase 3 screens (14 peak panels, 640 x 1032 px) & storyboards (9 boards, 640 x 304 px scenes).
        func p3State(_ percent: Int, _ status: StatusLabel, _ mode: Mode, _ limit: Int?, _ reason: String = "",
                     temperature: Double, topUp: Bool = false, time: TimeOfDay) -> PanelState {
            PanelState(
                battery: BatteryInfo(percent: percent, onAC: status != .onBattery, isCharging: status == .charging),
                status: status, health: 96, cycles: 127, temperature: temperature,
                mode: mode, limit: limit, reason: reason, toppingUp: topUp,
                launchAtLogin: true, sceneTime: SceneTime(time)
            )
        }

        let p3Screens: [(name: String, reaction: VoltReaction, banner: (LearningMilestone, CGFloat)?, makeState: (TimeOfDay) -> PanelState)] = [
            ("01-power-struggle", .powerStruggle, nil, { p3State(17, .onBattery, .off, nil, temperature: 28.5, time: $0) }),
            ("02-system-upgrade", .systemUpgrade, nil, { p3State(85, .holding, .manual, 85, temperature: 29.5, time: $0) }),
            ("03-eureka", .eureka, (.weekdaysReady, 1), { p3State(80, .holding, .auto, 80, enough, temperature: 29.5, time: $0) }),
            ("04-victory", .victory, nil, { p3State(91, .onBattery, .auto, 80, enough, temperature: 29.5, time: $0) }),
            ("05-tiny-victory", .tinyVictory, nil, { p3State(85, .holding, .manual, 85, temperature: 29.5, time: $0) }),
            ("06-power-surge", .powerSurge, nil, { p3State(67, .charging, .auto, 100, temperature: 32.5, topUp: true, time: $0) }),
            ("07-tiny-surge", .tinyPowerSurge, nil, { p3State(62, .charging, .auto, 95, "95% - BUSY FROM 12PM", temperature: 32.5, time: $0) }),
        ]
        for spec in p3Screens {
            for (suffix, time) in [("day", TimeOfDay.afternoon), ("night", TimeOfDay.night)] {
                try write(
                    PanelView(
                        state: spec.makeState(time),
                        bannerOverride: spec.banner,
                        reactionOverride: ReactionSnapshot(reaction: spec.reaction, elapsedMs: Double(spec.reaction.peakMs))
                    ),
                    to: folder.appending(path: "p3-screen-\(spec.name)-\(suffix).png"),
                    scale: 2
                )
            }
        }

        func storyScene(reaction: VoltReaction, pose: Pose, ms: Int, time: TimeOfDay = .night, showBanner: Bool = false) -> some View {
            let bannerProgress: CGFloat = ms <= 0 ? 0 : ms >= Motion.bannerEnterMs ? 1 : CGFloat(Motion.ease(Double(ms) / Double(Motion.bannerEnterMs)))
            return SceneView(sceneTime: SceneTime(time), pose: pose, reactionOverride: ReactionSnapshot(reaction: reaction, elapsedMs: Double(ms)))
                .overlay(alignment: .bottom) {
                    if showBanner && ms > 0 {
                        MilestoneBannerView(text: FindingsCopy.milestoneText(.weekdaysReady), progress: bannerProgress)
                    }
                }
        }

        func storyRow(_ frames: [(pose: Pose, ms: Int)], reaction: VoltReaction, time: TimeOfDay = .night, showBanner: Bool = false) -> some View {
            HStack(spacing: 12) {
                ForEach(Array(frames.enumerated()), id: \.offset) { _, frame in
                    storyScene(reaction: reaction, pose: frame.pose, ms: frame.ms, time: time, showBanner: showBanner)
                }
            }
        }

        let singleBoards: [(String, VoltReaction, [(Pose, Int)], Bool)] = [
            ("01-power-struggle", .powerStruggle, [0, 120, 220, 300, 380, 460, 580, 720].map { (.low, $0) }, false),
            ("02-system-upgrade", .systemUpgrade, [0, 140, 280, 420, 560, 700, 900].map { (.holding, $0) }, false),
            ("03-eureka", .eureka, [0, 120, 240, 320, 480, 640, 800].map { (.holding, $0) }, true),
            ("05-tiny-victory", .tinyVictory, [0, 100, 160, 240, 360, 480].map { (.holding, $0) }, false),
            ("06-power-surge", .powerSurge, [0, 60, 140, 200, 300, 420].map { (.charging, $0) }, false),
            ("07-tiny-surge", .tinyPowerSurge, [0, 50, 100, 160, 230, 300].map { (.charging, $0) }, false),
            ("08-connection-swap", .tinyPowerSurge, [(Pose.holding, 0), (.holding, 50), (.holding, 100), (.charging, 120), (.charging, 160), (.charging, 230), (.charging, 300)], false),
            ("09-eureka-charging", .eureka, [0, 120, 240, 320, 480, 640, 800].map { (.charging, $0) }, true),
        ]
        for (name, reaction, frames, showBanner) in singleBoards {
            try write(
                storyRow(frames, reaction: reaction, showBanner: showBanner)
                    .padding(18)
                    .background(Color(hex: 0x070B1B)),
                to: folder.appending(path: "p3-story-\(name).png"),
                scale: 2
            )
        }

        // 04-victory has two rows: holding (night) and charging alternative (afternoon).
        let victoryTimes = [0, 140, 260, 360, 520, 680, 800, 960]
        try write(
            VStack(spacing: 18) {
                storyRow(victoryTimes.map { (.holding, $0) }, reaction: .victory, time: .night)
                storyRow(victoryTimes.map { (.charging, $0) }, reaction: .victory, time: .afternoon)
            }
            .padding(18)
            .background(Color(hex: 0x070B1B)),
            to: folder.appending(path: "p3-story-04-victory.png"),
            scale: 2
        )

        // Phase 4 panels (16 full panels, 640 x 1032 px) and 4 transition storyboards (640 x 1520 px).
        let phase4Times: [(name: String, time: TimeOfDay)] = [
            ("morning", .morning), ("afternoon", .afternoon), ("evening", .evening), ("night", .night),
        ]
        let phase4Poses: [(name: String, makeState: (TimeOfDay) -> PanelState)] = [
            ("holding", { p3State(85, .holding, .manual, 85, temperature: 29.5, time: $0) }),
            ("charging", { p3State(67, .charging, .auto, 100, temperature: 32.5, topUp: true, time: $0) }),
            ("hot", { p3State(85, .holding, .manual, 85, temperature: 59.5, time: $0) }),
            ("low", { p3State(17, .onBattery, .off, nil, temperature: 28.5, time: $0) }),
        ]
        for t in phase4Times {
            for p in phase4Poses {
                try write(
                    PanelView(state: p.makeState(t.time)),
                    to: folder.appending(path: "phase4-\(t.name)-\(p.name).png"),
                    scale: 2
                )
            }
        }

        let phase4Transitions: [(name: String, from: TimeOfDay, to: TimeOfDay)] = [
            ("morning-to-afternoon", .morning, .afternoon),
            ("afternoon-to-evening", .afternoon, .evening),
            ("evening-to-night", .evening, .night),
            ("night-to-morning", .night, .morning),
        ]
        let blendStops: [Double] = [0, 0.25, 0.5, 0.75, 1]
        for transition in phase4Transitions {
            try write(
                VStack(spacing: 0) {
                    ForEach(Array(blendStops.enumerated()), id: \.offset) { _, opacity in
                        SceneView(
                            sceneTime: SceneTime(transition.to),
                            pose: .holding,
                            fadeOverride: SceneFadeSnapshot(from: transition.from, to: transition.to, opacity: opacity)
                        )
                    }
                },
                to: folder.appending(path: "phase4-story-\(transition.name).png"),
                scale: 2
            )
        }

        // Phase 5: each sky at ticks 0, 80, 160, 240, 319; all 6 cape frames per pose; lab ticks 0..15 + lab cloud ticks.
        let cloudTicks = [0, 80, 160, 240, 319]
        for t in phase4Times {
            try write(
                VStack(spacing: 0) {
                    ForEach(cloudTicks, id: \.self) { tick in
                        SceneBackdrop(time: t.time, fixedWindTick: tick)
                    }
                },
                to: folder.appending(path: "phase5-clouds-\(t.name).png"),
                scale: 2
            )
        }

        let capePairs: [(name: String, pose: Pose, time: TimeOfDay)] = [
            ("holding", .holding, .morning),
            ("charging", .charging, .afternoon),
            ("low", .low, .evening),
            ("hot", .hot, .night),
        ]
        for pair in capePairs {
            let tpf = SceneWind.capeSpec(for: pair.pose).ticksPerFrame
            try write(
                HStack(spacing: 0) {
                    ForEach(0..<SceneWind.capeFramesCount, id: \.self) { frame in
                        SceneView(sceneTime: SceneTime(pair.time), pose: pair.pose, fixedWindTick: frame * tpf)
                    }
                },
                to: folder.appending(path: "phase5-cape-\(pair.name).png"),
                scale: 2
            )
        }

        try write(
            VStack(spacing: 0) {
                ForEach(0..<16, id: \.self) { tick in
                    LabSceneView(fixedTick: tick)
                }
            },
            to: folder.appending(path: "phase5-lab-ticks-0-15.png"),
            scale: 2
        )

        let labCloudTicks = [0, 85, 170, 255, 320, 400, 555]
        try write(
            VStack(spacing: 0) {
                ForEach(labCloudTicks, id: \.self) { tick in
                    LabSceneView(fixedTick: tick)
                }
            },
            to: folder.appending(path: "phase5-clouds-lab.png"),
            scale: 2
        )
    }

    @MainActor private func write(_ view: some View, to url: URL, scale: CGFloat) throws {
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        let image = try #require(renderer.cgImage)
        try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])).write(to: url)
    }
}

/// macOS holds back updates to windows behind the lock screen, so clicks sent
/// to one land late.
var screenIsLocked: Bool {
    (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
}
