import AppKit
import CryptoKit
import Foundation
import Network
import PixelCapBridge
import PixelCapCore
import Testing
@testable import PixelCap

@Suite("Whole-Product Backend Tests")
struct BackendProductTests {

    private func temporaryStores() -> Stores {
        Stores(folder: FileManager.default.temporaryDirectory.appending(path: "PixelCapBackendTests-\(UUID().uuidString)"))
    }

    private final class MockLimiter: ChargeLimiting, @unchecked Sendable {
        struct Boom: Error {}
        private let lock = NSLock()
        private var _state: LimiterState
        private var _fail = false
        private var _writes: [String] = []

        init(limit: Int = 100, limitOn: Bool = false, optimizedOn: Bool = true) {
            _state = LimiterState(limit: limit, limitOn: limitOn, optimizedOn: optimizedOn)
        }

        var state: LimiterState { lock.withLock { _state } }
        var writes: [String] { lock.withLock { _writes } }
        var fail: Bool {
            get { lock.withLock { _fail } }
            set { lock.withLock { _fail = newValue } }
        }

        func read() throws -> LimiterState {
            try lock.withLock {
                if _fail { throw Boom() }
                return _state
            }
        }

        func setLimit(_ limit: Int) throws {
            try lock.withLock {
                if _fail { throw Boom() }
                _writes.append("set \(limit)")
                _state.limit = limit
                _state.limitOn = true
            }
        }

        func clearLimit() throws {
            try lock.withLock {
                if _fail { throw Boom() }
                _writes.append("clear")
                _state.limit = 100
                _state.limitOn = false
            }
        }

        func setOptimizedCharging(_ on: Bool) throws {
            try lock.withLock {
                if _fail { throw Boom() }
                _writes.append("optimized \(on)")
                _state.optimizedOn = on
            }
        }
    }

    /// Waits for `AppModel`'s background limiter queue to settle on a condition.
    @MainActor
    private func waitUntil(_ condition: () -> Bool, timeoutMs: Int = 2000) async {
        let steps = timeoutMs / 10
        for _ in 0..<steps {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    // MARK: - 1. AppModel End-to-End Backend Orchestration

    @Test @MainActor func appModelModeSwitchingManualStepTopUpAndQuit() async throws {
        let stores = temporaryStores()
        defer { try? FileManager.default.removeItem(at: stores.folder) }
        let limiter = MockLimiter(limit: 100, limitOn: false, optimizedOn: true)

        // Seed 28 days of history with heavy 75% drops every day at every hour? Simpler: heavy 75% drops
        // 2 hours from now on every past day so AUTO plans 95% right now!
        let calendar = Calendar.current
        let now = Date.now
        var days: [String] = []
        var sessions: [UnpluggedSession] = []
        for ago in 1...28 {
            let d = calendar.date(byAdding: .day, value: -ago, to: now)!
            let parts = calendar.dateComponents([.year, .month, .day], from: d)
            days.append(String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!))
            let start = d.addingTimeInterval(2 * 3600)
            sessions.append(UnpluggedSession(start: start, end: start.addingTimeInterval(4 * 3600), startPercent: 100, endPercent: 25))
        }
        try stores.save(UsageHistory(sessions: sessions, days: days))

        let model = AppModel(stores: stores, limiter: limiter)
        // On init, loads history and immediately computes AUTO plan (95%).
        #expect(model.settings.mode == .auto)
        #expect(model.insight.plan.limit == 95)
        #expect(model.panel.limit == 95)

        // Select AUTO -> applies planned limit 95 and disables Optimized Charging (saving true).
        model.select(.auto)
        await waitUntil { limiter.state.effectiveLimit == 95 && !limiter.state.optimizedOn }
        #expect(limiter.state == LimiterState(limit: 95, limitOn: true, optimizedOn: false))
        #expect(stores.loadSettings().savedOptimizedCharging == true)
        #expect(model.problem == nil)

        // Switch to MANUAL (default 80) -> applies 80.
        model.select(.manual)
        await waitUntil { limiter.state.effectiveLimit == 80 }
        #expect(limiter.state.effectiveLimit == 80)

        // Step manual limit down at 80 (clamped no-op), then up through 85, 90, 95, 100, then clamped at 100.
        model.stepManualLimit(-1)
        #expect(model.settings.manualLimit == 80)
        for expected in [85, 90, 95, 100] {
            model.stepManualLimit(1)
            #expect(model.settings.manualLimit == expected)
            await waitUntil { limiter.state.effectiveLimit == expected }
            #expect(limiter.state.effectiveLimit == expected)
        }
        model.stepManualLimit(1)
        #expect(model.settings.manualLimit == 100)
        model.stepManualLimit(-2) // 100 -> 90
        #expect(model.settings.manualLimit == 90)
        await waitUntil { limiter.state.effectiveLimit == 90 }
        #expect(limiter.state.effectiveLimit == 90)

        // Toggle Top Up ON in MANUAL -> raises target to 100 (clears cap), then OFF -> returns to 90.
        model.toggleTopUp()
        #expect(model.settings.topUp != nil && model.panel.limit == 100)
        await waitUntil { limiter.state.effectiveLimit == 100 }
        #expect(limiter.state.effectiveLimit == 100)

        model.toggleTopUp()
        #expect(model.settings.topUp == nil && model.panel.limit == 90)
        await waitUntil { limiter.state.effectiveLimit == 90 }
        #expect(limiter.state.effectiveLimit == 90)

        // Toggle Top Up ON then switch to OFF -> clears topUp, restores Optimized Charging, clears savedOptimizedCharging.
        model.toggleTopUp()
        model.select(.off)
        #expect(model.settings.topUp == nil && model.panel.limit == nil)
        await waitUntil { limiter.state.effectiveLimit == 100 && limiter.state.optimizedOn && stores.loadSettings().savedOptimizedCharging == nil }
        #expect(limiter.state == LimiterState(limit: 100, limitOn: false, optimizedOn: true))
        #expect(stores.loadSettings().savedOptimizedCharging == nil)

        // Back to AUTO + Top Up, then prepareToQuit -> drops topUp, leaves safe 80% cap, calls done!
        model.select(.auto)
        await waitUntil { limiter.state.effectiveLimit == 95 }
        model.toggleTopUp()
        await waitUntil { limiter.state.effectiveLimit == 100 }

        var quitCompleted = false
        model.prepareToQuit { quitCompleted = true }
        await waitUntil { quitCompleted }
        #expect(quitCompleted)
        #expect(limiter.state.effectiveLimit == 80)
        #expect(stores.loadSettings().topUp == nil)
    }

    @Test @MainActor func appModelErrorHandlingAndRetryRecovery() async throws {
        let stores = temporaryStores()
        defer { try? FileManager.default.removeItem(at: stores.folder) }
        let limiter = MockLimiter()
        limiter.fail = true

        let model = AppModel(stores: stores, limiter: limiter)
        model.select(.manual)
        await waitUntil { model.problem == .limitNotSet }
        #expect(model.problem == .limitNotSet)

        // Recover limiter and call retry() -> clears problem and applies 80%.
        limiter.fail = false
        model.retry()
        await waitUntil { model.problem == nil && limiter.state.effectiveLimit == 80 }
        #expect(model.problem == nil)
        #expect(limiter.state.effectiveLimit == 80)
    }

    @Test @MainActor func appModelStorageFailureSetsStorageProblem() async throws {
        // Point `Stores` at a regular file instead of a directory so writes fail.
        let blocker = FileManager.default.temporaryDirectory.appending(path: "PixelCapBlocker-\(UUID().uuidString)")
        try Data("not a directory".utf8).write(to: blocker)
        defer { try? FileManager.default.removeItem(at: blocker) }

        let stores = Stores(folder: blocker)
        let limiter = MockLimiter()
        let model = AppModel(stores: stores, limiter: limiter)
        model.select(.manual)
        #expect(model.problem == .storage)
        // Applying must not keep savedOptimizedCharging in memory when saving to disk fails.
        await waitUntil { model.problem == .limitNotSet }
        #expect(model.settings.savedOptimizedCharging == nil)
        #expect(limiter.writes.isEmpty)
    }

    @Test @MainActor func appModelSampleIntegrationWithMockLimiter() async throws {
        let stores = temporaryStores()
        defer { try? FileManager.default.removeItem(at: stores.folder) }
        let limiter = MockLimiter()
        let model = AppModel(stores: stores, limiter: limiter)

        // Runs the real sampling path against this machine's battery sensors, applying to MockLimiter.
        model.sample(recheck: true)
        if BatteryReader.battery() != nil {
            await waitUntil { limiter.state.effectiveLimit == 80 && !limiter.state.optimizedOn }
            #expect(model.battery != nil)
            #expect(limiter.state.effectiveLimit == 80)
            #expect(!stores.loadHistory().days.isEmpty)
        }
    }

    @Test(arguments: [Notification.Name.NSSystemClockDidChange, .NSSystemTimeZoneDidChange])
    @MainActor func appModelReplansWhenTheClockChanges(name: Notification.Name) async throws {
        guard BatteryReader.battery() != nil else { return }
        let stores = temporaryStores()
        defer { try? FileManager.default.removeItem(at: stores.folder) }
        let limiter = MockLimiter()
        let model = AppModel(stores: stores, limiter: limiter)
        model.start()
        await waitUntil { limiter.state.effectiveLimit == 80 && model.settings.savedOptimizedCharging != nil }
        // Something else moves the limit; only a fresh check puts it back this soon.
        try limiter.setLimit(90)
        NotificationCenter.default.post(name: name, object: nil)
        await waitUntil { limiter.state.effectiveLimit == 80 }
        #expect(limiter.state.effectiveLimit == 80)
    }

    // MARK: - 2. Stores Persistence & Restore Error Paths

    @Test func storesHandlesCorruptFilesAndLargeHistory() throws {
        let stores = temporaryStores()
        defer { try? FileManager.default.removeItem(at: stores.folder) }
        try FileManager.default.createDirectory(at: stores.folder, withIntermediateDirectories: true)

        // Corrupt JSON files fall back safely to defaults.
        try Data("{corrupt".utf8).write(to: stores.folder.appending(path: "settings.json"))
        try Data("not json".utf8).write(to: stores.folder.appending(path: "history.json"))
        #expect(stores.loadSettings() == .defaults)
        #expect(stores.loadHistory() == UsageHistory())

        // Large 8-week history round-trips intact.
        let cal = Calendar.current
        var days: [String] = []
        var sessions: [UnpluggedSession] = []
        for ago in 0..<56 {
            let d = cal.startOfDay(for: cal.date(byAdding: .day, value: -ago, to: .now)!)
            let p = cal.dateComponents([.year, .month, .day], from: d)
            days.append(String(format: "%04d-%02d-%02d", p.year!, p.month!, p.day!))
            for k in 0..<3 {
                let s = d.addingTimeInterval(Double(8 + k * 4) * 3600)
                sessions.append(UnpluggedSession(start: s, end: s.addingTimeInterval(3600), startPercent: 90, endPercent: 60))
            }
        }
        let big = UsageHistory(sessions: sessions, days: days)
        try stores.save(big)
        let loaded = stores.loadHistory()
        #expect(loaded.days.count == 56)
        #expect(loaded.sessions.count == 168)
        #expect(loaded == big)
    }

    @Test func restoreFirstRunAndFailurePaths() throws {
        // Missing settings.json: exit 0, still clears an active limit, does NOT create settings.json, leaves Optimized Charging untouched.
        do {
            let stores = temporaryStores()
            defer { try? FileManager.default.removeItem(at: stores.folder) }
            let limiter = MockLimiter(limit: 85, limitOn: true, optimizedOn: true)
            var output: [String] = []
            #expect(Restore.run(stores: stores, limiter: limiter, write: { output.append($0) }) == 0)
            #expect(limiter.state == LimiterState(limit: 100, limitOn: false, optimizedOn: true))
            #expect(limiter.writes == ["clear"])
            #expect(stores.isFirstRun)
            #expect(output.contains { $0.contains("Optimized Battery Charging") })
        }
        // Limiter failure during restore: exit 1, preserves saved settings so retry works.
        do {
            let stores = temporaryStores()
            defer { try? FileManager.default.removeItem(at: stores.folder) }
            try stores.save(try Settings(mode: .auto, savedOptimizedCharging: true))
            let limiter = MockLimiter(limit: 80, limitOn: true, optimizedOn: false)
            limiter.fail = true
            #expect(Restore.run(stores: stores, limiter: limiter) == 1)
            #expect(stores.loadSettings().mode == .auto)
            #expect(stores.loadSettings().savedOptimizedCharging == true)
            // Retry after recovery succeeds.
            limiter.fail = false
            #expect(Restore.run(stores: stores, limiter: limiter) == 0)
            #expect(limiter.state == LimiterState(limit: 100, limitOn: false, optimizedOn: true))
            #expect(stores.loadSettings().mode == .off)
            #expect(stores.loadSettings().savedOptimizedCharging == nil)
        }
    }

    // MARK: - 3. Updater HTTP Check & Tampered Install Tests

    private final class OneShotHTTPServer: @unchecked Sendable {
        let port: UInt16
        private let listener: NWListener

        /// `announced` is the size the reply claims; nil leaves it out.
        init(status: Int, body: String, headers: [String] = [], announced: ((Int) -> Int?) = { $0 }) async throws {
            let length = announced(body.utf8.count).map { "Content-Length: \($0)\r\n" } ?? ""
            let extra = headers.map { "\($0)\r\n" }.joined()
            let response = "HTTP/1.1 \(status) OK\r\n\(length)\(extra)Connection: close\r\n\r\n\(body)"
            let data = Data(response.utf8)
            // Having promised more, stay on the line as a real server would.
            let unfinished = (announced(body.utf8.count) ?? 0) > body.utf8.count
            let queue = DispatchQueue(label: "com.pixelcap.test.http")
            let listener = try NWListener(using: .tcp, on: .any)
            self.listener = listener
            listener.newConnectionHandler = { conn in
                conn.start(queue: queue)
                conn.receive(minimumIncompleteLength: 1, maximumLength: 4096) { _, _, _, _ in
                    conn.send(content: data, completion: .contentProcessed { _ in if !unfinished { conn.cancel() } })
                }
            }
            final class Once: @unchecked Sendable {
                private let lock = NSLock()
                private var done = false
                func claim() -> Bool {
                    lock.withLock {
                        if done { return false }
                        done = true
                        return true
                    }
                }
            }
            let once = Once()
            self.port = try await withCheckedThrowingContinuation { cont in
                listener.stateUpdateHandler = { state in
                    switch state {
                    case .ready where once.claim(): cont.resume(returning: listener.port!.rawValue)
                    case let .failed(err) where once.claim(): cont.resume(throwing: err)
                    default: break
                    }
                }
                listener.start(queue: queue)
            }
        }

        func stop() { listener.cancel() }
    }

    @Test func updaterHTTPCheckScenariosAndStandardBundle() async throws {
        // Test bundle lacks PixelCapUpdateFeed -> standard() returns nil.
        #expect(Updater.standard() == nil)

        // standard(bundle) accepts only https://api.github.com/repos/<owner>/<repo>/releases/latest.
        let files = FileManager.default
        let bundleRoot = files.temporaryDirectory.appending(path: "PixelCapBundle-\(UUID().uuidString)")
        defer { try? files.removeItem(at: bundleRoot) }
        func makeBundle(_ name: String, feed: String) throws -> Bundle {
            let dir = bundleRoot.appending(path: "\(name).bundle/Contents")
            try files.createDirectory(at: dir, withIntermediateDirectories: true)
            let plist: NSDictionary = [
                "CFBundleIdentifier": "com.pixelcap.test.\(name)",
                "CFBundleShortVersionString": "1.0.0",
                "PixelCapUpdateFeed": feed,
                "PixelCapUpdateKey": "AAAA",
            ]
            try plist.write(to: dir.appending(path: "Info.plist"))
            return try #require(Bundle(url: bundleRoot.appending(path: "\(name).bundle")))
        }
        #expect(Updater.standard(try makeBundle("good", feed: "https://api.github.com/repos/owner/pixelcap/releases/latest")) != nil)
        #expect(Updater.standard(try makeBundle("wronghost", feed: "https://evil.example/repos/owner/pixelcap/releases/latest")) == nil)
        #expect(Updater.standard(try makeBundle("githubhost", feed: "https://github.com/repos/owner/pixelcap/releases/latest")) == nil)
        #expect(Updater.standard(try makeBundle("httpfeed", feed: "http://api.github.com/repos/owner/pixelcap/releases/latest")) == nil)

        let pub = Curve25519.Signing.PrivateKey().publicKey.rawRepresentation.base64EncodedString()
        let v100 = try #require(AppVersion("1.0.0"))
        func localFeed(_ port: UInt16) -> URL {
            URL(string: "http://127.0.0.1:\(port)/repos/owner/pixelcap/releases/latest")!
        }

        // 404 -> nil (no release published yet).
        do {
            let srv = try await OneShotHTTPServer(status: 404, body: "{}")
            defer { srv.stop() }
            let updater = Updater(feed: localFeed(srv.port), publicKey: pub, current: v100)
            #expect(try await updater.check() == nil)
        }
        // 500 -> throws badReply.
        do {
            let srv = try await OneShotHTTPServer(status: 500, body: "error")
            defer { srv.stop() }
            let updater = Updater(feed: localFeed(srv.port), publicKey: pub, current: v100)
            await #expect(throws: Updater.Failure.self) { _ = try await updater.check() }
        }
        // 200 with invalid JSON -> throws badReply.
        do {
            let srv = try await OneShotHTTPServer(status: 200, body: "not-json")
            defer { srv.stop() }
            let updater = Updater(feed: localFeed(srv.port), publicKey: pub, current: v100)
            await #expect(throws: Updater.Failure.self) { _ = try await updater.check() }
        }
        // 200 with same version -> returns nil.
        do {
            let body = #"{"tag_name":"v1.0.0","assets":[{"name":"PixelCap-1.0.0.zip","browser_download_url":"https://github.com/owner/pixelcap/releases/download/v1.0.0/PixelCap-1.0.0.zip"},{"name":"PixelCap-1.0.0.zip.sig","browser_download_url":"https://github.com/owner/pixelcap/releases/download/v1.0.0/PixelCap-1.0.0.zip.sig"}]}"#
            let srv = try await OneShotHTTPServer(status: 200, body: body)
            defer { srv.stop() }
            let updater = Updater(feed: localFeed(srv.port), publicKey: pub, current: v100)
            #expect(try await updater.check() == nil)
        }
        // 200 with newer version -> returns Release.
        do {
            let body = #"{"tag_name":"v1.2.0","assets":[{"name":"PixelCap-1.2.0.zip","browser_download_url":"https://github.com/owner/pixelcap/releases/download/v1.2.0/PixelCap-1.2.0.zip"},{"name":"PixelCap-1.2.0.zip.sig","browser_download_url":"https://github.com/owner/pixelcap/releases/download/v1.2.0/PixelCap-1.2.0.zip.sig"}]}"#
            let srv = try await OneShotHTTPServer(status: 200, body: body)
            defer { srv.stop() }
            let updater = Updater(feed: localFeed(srv.port), publicKey: pub, current: v100)
            let release = try #require(try await updater.check())
            #expect(release.version == AppVersion("1.2.0"))
        }
        // 302 redirect to a non-GitHub host -> cancelled by RedirectGuard.
        do {
            let srv = try await OneShotHTTPServer(status: 302, body: "", headers: ["Location: https://evil.example/payload"])
            defer { srv.stop() }
            let updater = Updater(feed: localFeed(srv.port), publicKey: pub, current: v100)
            do {
                _ = try await updater.check()
                Issue.record("expected redirect to non-GitHub host to cancel")
            } catch let error as URLError {
                #expect(error.code == .cancelled)
            }
        }
    }

    @Test func updaterRejectsCorruptZipBrokenCodesignAndSameVersion() async throws {
        let files = FileManager.default
        let folder = files.temporaryDirectory.appending(path: "PixelCapUpdateEdge-\(UUID().uuidString)")
        defer { try? files.removeItem(at: folder) }
        try files.createDirectory(at: folder, withIntermediateDirectories: true)

        func run(_ path: String, _ args: String...) throws {
            let p = Process()
            p.executableURL = URL(filePath: path)
            p.arguments = args
            p.standardError = FileHandle.nullDevice
            try p.run()
            p.waitUntilExit()
            try #require(p.terminationStatus == 0)
        }

        func makeApp(_ version: String, in name: String, corruptSignature: Bool = false) throws -> URL {
            let app = folder.appending(path: "\(name)/PixelCap.app")
            try files.createDirectory(at: app.appending(path: "Contents/MacOS"), withIntermediateDirectories: true)
            try files.copyItem(atPath: "/usr/bin/true", toPath: app.appending(path: "Contents/MacOS/PixelCap").path)
            let info: NSDictionary = ["CFBundleIdentifier": "com.pixelcap.app", "CFBundleShortVersionString": version, "CFBundleExecutable": "PixelCap", "CFBundlePackageType": "APPL"]
            try info.write(to: app.appending(path: "Contents/Info.plist"))
            try run("/usr/bin/codesign", "--force", "--sign", "-", app.path)
            if corruptSignature {
                // Tamper with a resource inside the signed bundle to invalidate codesign.
                try Data("tampered".utf8).write(to: app.appending(path: "Contents/tamper.txt"))
            }
            return app
        }

        let key = Curve25519.Signing.PrivateKey()
        let updater = Updater(feed: folder, publicKey: key.publicKey.rawRepresentation.base64EncodedString(), current: try #require(AppVersion("1.0.0")))
        let installed = try makeApp("1.0.0", in: "installed")

        func signFile(_ dataURL: URL, version: String) throws -> Release {
            let sigURL = dataURL.appendingPathExtension("sig")
            try Data(key.signature(for: Data(contentsOf: dataURL)).base64EncodedString().utf8).write(to: sigURL)
            return Release(version: try #require(AppVersion(version)), archive: dataURL, signature: sigURL)
        }

        // 1. Validly signed corrupt zip -> fails in ditto, leaves installed app untouched.
        let badZip = folder.appending(path: "corrupt.zip")
        try Data("not a zip archive".utf8).write(to: badZip)
        await #expect(throws: Updater.Failure.self) {
            try await updater.install(try signFile(badZip, version: "1.1.0"), over: installed)
        }

        // 2. Validly signed zip whose app has a broken macOS code signature -> fails in codesign.
        let tamperedApp = try makeApp("1.1.0", in: "tampered", corruptSignature: true)
        let tamperedZip = folder.appending(path: "tampered.zip")
        try run("/usr/bin/ditto", "-c", "-k", "--keepParent", tamperedApp.path, tamperedZip.path)
        await #expect(throws: Updater.Failure.self) {
            try await updater.install(try signFile(tamperedZip, version: "1.1.0"), over: installed)
        }

        // 3. Same version (1.0.0 over 1.0.0) -> rejected.
        let sameApp = try makeApp("1.0.0", in: "same")
        let sameZip = folder.appending(path: "same.zip")
        try run("/usr/bin/ditto", "-c", "-k", "--keepParent", sameApp.path, sameZip.path)
        await #expect(throws: Updater.Failure.self) {
            try await updater.install(try signFile(sameZip, version: "1.0.0"), over: installed)
        }

        // 4. Validly signed zip whose PixelCap.app is a symlink -> rejected before codesign/swap.
        let realNew = try makeApp("1.1.0", in: "realNew")
        let symlinkStage = folder.appending(path: "symlinkStage")
        try files.createDirectory(at: symlinkStage, withIntermediateDirectories: true)
        let symlinkApp = symlinkStage.appending(path: "PixelCap.app")
        try files.createSymbolicLink(at: symlinkApp, withDestinationURL: realNew)
        let symlinkZip = folder.appending(path: "symlink.zip")
        try run("/usr/bin/ditto", "-c", "-k", symlinkStage.path, symlinkZip.path)
        await #expect(throws: Updater.Failure.badApp) {
            try await updater.install(try signFile(symlinkZip, version: "1.1.0"), over: installed)
        }

        // Verify original installed app is completely intact at 1.0.0.
        let ver = NSDictionary(contentsOf: installed.appending(path: "Contents/Info.plist"))?["CFBundleShortVersionString"] as? String
        #expect(ver == "1.0.0")
    }

    @Test func updaterRefusesOversizedDownloads() async throws {
        let updater = Updater(feed: URL(filePath: "/"), publicKey: "", current: try #require(AppVersion("1.0.0")))
        func fetch(_ size: Int, limit: Int, announced: @escaping (Int) -> Int? = { $0 }) async throws -> Int? {
            let server = try await OneShotHTTPServer(status: 200, body: String(repeating: "x", count: size), announced: announced)
            defer { server.stop() }
            return try await updater.fetch(URL(string: "http://127.0.0.1:\(server.port)/file")!, limit: limit)?.count
        }
        #expect(try await fetch(1000, limit: 1000) == 1000)
        await #expect(throws: Updater.Failure.tooBig) { _ = try await fetch(1001, limit: 1000) }
        // No size announced.
        #expect(try await fetch(1000, limit: 1000, announced: { _ in nil }) == 1000)
        await #expect(throws: Updater.Failure.tooBig) { _ = try await fetch(1001, limit: 1000, announced: { _ in nil }) }
        // Announced too big, though less than the limit has arrived: refused without waiting
        // for the rest. (URLSession holds back replies of under about 512 bytes.)
        await #expect(throws: Updater.Failure.tooBig) { _ = try await fetch(10_000, limit: 100_000, announced: { _ in 2_000_000_000 }) }
    }

    @Test func oversizedSignatureLeavesTheAppAlone() async throws {
        let files = FileManager.default
        let folder = files.temporaryDirectory.appending(path: "PixelCapBig-\(UUID().uuidString)")
        defer { try? files.removeItem(at: folder) }
        let app = folder.appending(path: "PixelCap.app")
        try files.createDirectory(at: app, withIntermediateDirectories: true)
        try Data("old".utf8).write(to: app.appending(path: "marker"))
        let signature = folder.appending(path: "big.sig")
        try Data(count: Updater.Limit.signature + 1).write(to: signature)
        let updater = Updater(feed: folder, publicKey: "", current: try #require(AppVersion("1.0.0")))
        let release = Release(version: try #require(AppVersion("1.1.0")), archive: signature, signature: signature)
        await #expect(throws: Updater.Failure.tooBig) { try await updater.install(release, over: app) }
        #expect(try String(contentsOf: app.appending(path: "marker"), encoding: .utf8) == "old")
    }

    @Test func swappingAppsNeverLosesOne() throws {
        let files = FileManager.default
        let folder = files.temporaryDirectory.appending(path: "PixelCapSwap-\(UUID().uuidString)")
        defer { try? files.removeItem(at: folder) }
        let app = folder.appending(path: "PixelCap.app"), new = folder.appending(path: "new.app"), old = folder.appending(path: "old.app")
        func make(_ url: URL, _ text: String) throws {
            try files.createDirectory(at: url, withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url.appending(path: "marker"))
        }
        func installed() -> String? { try? String(contentsOf: app.appending(path: "marker"), encoding: .utf8) }
        try make(app, "1")
        try make(new, "2")

        // In one step: the old app ends up where the new one was, never parked.
        try Updater.swap(app, with: new, parking: old)
        #expect(installed() == "2")
        #expect(files.fileExists(atPath: new.path) && !files.fileExists(atPath: old.path))

        // On a disk that can't, two renames.
        try Updater.swap(app, with: new, parking: old, inOneStep: { _, _ in false })
        #expect(installed() == "1")
        #expect(!files.fileExists(atPath: new.path) && files.fileExists(atPath: old.path))

        // Nothing to install: the app is put back.
        try files.removeItem(at: old)
        #expect(throws: (any Error).self) { try Updater.swap(app, with: new, parking: old) }
        #expect(installed() == "1")
    }

    // MARK: - 4. Live Hardware & C/ObjC Bridge Read-Only Verification

    @Test(.enabled(if: ProcessInfo.processInfo.environment["CI"] == nil))
    func liveHardwareSensorsAndPowerUIBridgeReadOnly() throws {
        // 1. PowerUI private framework & all 9 ObjC method type encodings verified on this Mac.
        #expect(PowerUILimiter.unsupportedReason() == nil)
        #expect(pixelcap_macos_major_version() > 0)
        if pixelcap_macos_major_version() == 27 {
            #expect(pixelcap_limit_enable_available())
        }

        // 2. Read-only query of macOS's current charge limit state.
        let limiter = PowerUILimiter()
        let state = try limiter.read()
        #expect((10...100).contains(state.limit))
        #expect((10...100).contains(state.effectiveLimit))

        // 3. Bounds validation in PowerUIClient.m still refuses < 80 and > 100 BEFORE calling macOS,
        // and PowerUILimiter refuses < 10 and > 100 before touching macOS or the helper.
        var bridgeError = [CChar](repeating: 0, count: 256)
        #expect(!pixelcap_limit_set(79, &bridgeError, bridgeError.count))
        #expect(!pixelcap_limit_set(101, &bridgeError, bridgeError.count))
        #expect(throws: PowerUILimiter.Failure.self) { try limiter.setLimit(9) }
        #expect(throws: PowerUILimiter.Failure.self) { try limiter.setLimit(101) }
        // Confirm macOS state was completely untouched.
        #expect(try limiter.read() == state)

        // 4. IOKit power sources, AppleSmartBattery cycles, SMC TB0T temperature, and system_profiler health.
        let battery = try #require(BatteryReader.battery())
        #expect((0...100).contains(battery.percent))

        let cycles = try #require(BatteryReader.cycles())
        #expect(cycles > 0 && cycles < 10_000)

        let temp = try #require(BatteryReader.temperature())
        #expect(temp > 0 && temp < 80)

        let health = try #require(BatteryReader.health())
        #expect((1...100).contains(health))
    }

    // MARK: - 5. Limits Below 80%, Helper Routing, Install Flows, XPC & Root Script Tests

    private final class FakeLowLimitRig: @unchecked Sendable {
        private let lock = NSLock()
        private var _state: LimiterState
        private var _log: [String] = []
        private var _majorVersion: Int
        private var _enableAvailable: Bool
        private var _helperStatus: HelperStatus
        private var _helperSetError: String?
        private var _installResult: HelperInstallResult = .installed
        private var _installCalls = 0
        private var _prompts = 0
        private var _installGate: DispatchSemaphore?
        private var _installEntered: DispatchSemaphore?

        init(
            limit: Int = 80,
            limitOn: Bool = true,
            optimizedOn: Bool = false,
            majorVersion: Int = 27,
            enableAvailable: Bool = true,
            helperStatus: HelperStatus = .ready
        ) {
            _state = LimiterState(limit: limit, limitOn: limitOn, optimizedOn: optimizedOn)
            _majorVersion = majorVersion
            _enableAvailable = enableAvailable
            _helperStatus = helperStatus
        }

        var state: LimiterState { lock.withLock { _state } }
        var log: [String] { lock.withLock { _log } }
        var installCalls: Int { lock.withLock { _installCalls } }
        /// Installs that got as far as the password window.
        var prompts: Int { lock.withLock { _prompts } }
        var helperStatus: HelperStatus {
            get { lock.withLock { _helperStatus } }
            set { lock.withLock { _helperStatus = newValue } }
        }
        var helperSetError: String? {
            get { lock.withLock { _helperSetError } }
            set { lock.withLock { _helperSetError = newValue } }
        }
        var installResult: HelperInstallResult {
            get { lock.withLock { _installResult } }
            set { lock.withLock { _installResult = newValue } }
        }
        func setInstallGate(_ gate: DispatchSemaphore?, entered: DispatchSemaphore?) {
            lock.withLock {
                _installGate = gate
                _installEntered = entered
            }
        }
        func clearLog() { lock.withLock { _log.removeAll() } }

        var helper: HelperClient {
            HelperClient(
                isSupported: { self.lock.withLock { self._majorVersion == 27 && self._enableAvailable } },
                status: { self.lock.withLock { self._helperStatus } },
                setLimit: { limit in
                    try self.lock.withLock {
                        self._log.append("helper.set \(limit)")
                        if let err = self._helperSetError {
                            throw PowerUILimiter.Failure(errorDescription: err)
                        }
                        self._state.limit = limit
                    }
                },
                remove: { self.lock.withLock { self._log.append("helper.remove") } },
                install: { stillWanted in
                    let (gate, entered): (DispatchSemaphore?, DispatchSemaphore?) = self.lock.withLock {
                        self._installCalls += 1
                        self._log.append("helper.install")
                        return (self._installGate, self._installEntered)
                    }
                    entered?.signal()
                    gate?.wait()
                    guard DispatchQueue.main.sync(execute: { stillWanted() }) else { return .cancelled }
                    return self.lock.withLock {
                        self._prompts += 1
                        if self._installResult == .installed {
                            self._helperStatus = .ready
                        }
                        return self._installResult
                    }
                },
                isInstalledOnDisk: { self.lock.withLock { self._helperStatus != .missing } }
            )
        }

        var backend: PowerUILimiter.Backend {
            PowerUILimiter.Backend(
                isAvailable: {},
                isEnableAvailable: { self.lock.withLock { self._enableAvailable } },
                macOSMajorVersion: { self.lock.withLock { self._majorVersion } },
                read: { self.lock.withLock { self._state } },
                setLimitHigh: { limit in
                    self.lock.withLock {
                        self._log.append("powerui.set \(limit)")
                        self._state.limit = limit
                        self._state.limitOn = true
                    }
                },
                enableLimit: {
                    self.lock.withLock {
                        self._log.append("powerui.enable")
                        self._state.limitOn = true
                    }
                },
                clearLimit: {
                    self.lock.withLock {
                        self._log.append("powerui.clear")
                        self._state.limit = 100
                        self._state.limitOn = false
                    }
                },
                setOptimized: { on in
                    self.lock.withLock {
                        self._log.append("powerui.optimized \(on)")
                        self._state.optimizedOn = on
                    }
                }
            )
        }

        var limiter: PowerUILimiter { PowerUILimiter(backend: backend, helper: helper) }
    }

    @Test func powerUILimiterRoutesEachLimitAndHandlesHelperFailures() throws {
        // 100 -> clearLimit (no helper); 80 -> setLimitHigh (no helper); 79, 50, 10 -> enableMCL if off, then helper.
        do {
            let rig = FakeLowLimitRig(limit: 100, limitOn: false, optimizedOn: true)
            let limiter = rig.limiter
            var saved: Bool?

            // 80 uses PowerUI directly.
            try LimitApplier.apply(target: 80, saved: saved, to: limiter, save: { saved = $0 }, wait: {})
            #expect(rig.log == ["powerui.set 80", "powerui.optimized false"])
            rig.clearLog()

            // 80 -> 50: limit is already on, so no enableMCL:, asks helper directly.
            try LimitApplier.apply(target: 50, saved: saved, to: limiter, save: { saved = $0 }, wait: {})
            #expect(rig.log == ["helper.set 50"])
            #expect(rig.state.effectiveLimit == 50)
            rig.clearLog()

            // 50 -> 80: back to PowerUI directly, no helper call.
            try LimitApplier.apply(target: 80, saved: saved, to: limiter, save: { saved = $0 }, wait: {})
            #expect(rig.log == ["powerui.set 80"])
            rig.clearLog()

            // 80 -> 100 (top up): clearLimit, no helper.
            try LimitApplier.apply(target: 100, saved: saved, to: limiter, save: { saved = $0 }, wait: {})
            #expect(rig.log == ["powerui.clear"])
            #expect(!rig.state.limitOn)
            rig.clearLog()

            // 100 (limit off) -> 79: turns MCL on first, then asks helper.
            try LimitApplier.apply(target: 79, saved: saved, to: limiter, save: { saved = $0 }, wait: {})
            #expect(rig.log == ["powerui.enable", "helper.set 79"])
            #expect(rig.state == LimiterState(limit: 79, limitOn: true, optimizedOn: false))
            rig.clearLog()

            // 79 -> OFF (nil): clearLimit + restore Optimized Charging.
            try LimitApplier.apply(target: nil, saved: saved, to: limiter, save: { saved = $0 }, wait: {})
            #expect(rig.log == ["powerui.clear", "powerui.optimized true"])
            #expect(saved == nil)
            rig.clearLog()

            // OFF -> 10: turns MCL on first, then asks helper.
            try LimitApplier.apply(target: 10, saved: saved, to: limiter, save: { saved = $0 }, wait: {})
            #expect(rig.log == ["powerui.enable", "helper.set 10", "powerui.optimized false"])
            #expect(rig.state.effectiveLimit == 10)
        }

        // Out-of-bounds limits rejected before touching backend or helper.
        do {
            let rig = FakeLowLimitRig(limit: 100, limitOn: false)
            #expect(throws: PowerUILimiter.Failure.self) { try rig.limiter.setLimit(9) }
            #expect(throws: PowerUILimiter.Failure.self) { try rig.limiter.setLimit(101) }
            #expect(rig.log.isEmpty)
        }

        // Missing enableMCL: only disables < 80, does NOT make the whole app UNSUPPORTED.
        do {
            let rig = FakeLowLimitRig(limit: 100, limitOn: false, enableAvailable: false)
            #expect(PowerUILimiter.unsupportedReason(rig.backend) == nil)
            #expect(!rig.limiter.lowLimitsSupported)
            try rig.limiter.setLimit(80)
            #expect(rig.log == ["powerui.set 80"])
            rig.clearLog()
            #expect(throws: PowerUILimiter.Failure.self) { try rig.limiter.setLimit(50) }
            #expect(rig.log.isEmpty)
        }

        // Non-27 macOS refuses < 80 while keeping 80+ working.
        for major in [26, 28] {
            let rig = FakeLowLimitRig(limit: 100, limitOn: false, majorVersion: major)
            #expect(!rig.limiter.lowLimitsSupported)
            try rig.limiter.setLimit(80)
            #expect(rig.log == ["powerui.set 80"])
            rig.clearLog()
            #expect(throws: PowerUILimiter.Failure.self) { try rig.limiter.setLimit(75) }
            #expect(rig.log.isEmpty)
        }

        // Helper missing, wrong version, timing out, refusing: none call enableMCL when status fails.
        for status in [HelperStatus.missing, .wrongVersion(99), .failed("helper timed out")] {
            let rig = FakeLowLimitRig(limit: 100, limitOn: false, helperStatus: status)
            #expect(throws: PowerUILimiter.Failure.self) { try rig.limiter.setLimit(50) }
            #expect(rig.log.isEmpty)
            #expect(!rig.state.limitOn)
        }
        do {
            let rig = FakeLowLimitRig(limit: 100, limitOn: false, helperStatus: .ready)
            rig.helperSetError = "refused"
            #expect(throws: PowerUILimiter.Failure.self) { try rig.limiter.setLimit(50) }
            #expect(rig.log == ["powerui.enable", "helper.set 50"])
        }
    }

    @Test @MainActor func appModelLowLimitInstallTransitionsAndNoBackgroundPrompts() async throws {
        // 1. Install granted + repeated presses ignored while install is in flight.
        do {
            let stores = temporaryStores()
            defer { try? FileManager.default.removeItem(at: stores.folder) }
            let rig = FakeLowLimitRig(limit: 80, limitOn: true, optimizedOn: false, helperStatus: .missing)
            let gate = DispatchSemaphore(value: 0)
            let entered = DispatchSemaphore(value: 0)
            rig.setInstallGate(gate, entered: entered)

            let model = AppModel(stores: stores, limiter: rig.limiter, helper: rig.helper)
            model.select(.manual)
            await waitUntil { rig.state.effectiveLimit == 80 }
            await waitUntil { model.minimumManualLimit == 10 }
            #expect(model.minimumManualLimit == 10)
            #expect(model.panel.minimumManualLimit == 10)

            model.stepManualLimit(-1)
            await waitUntil { model.limitAwaitingHelper == 75 }
            model.answerHelper(false)
            #expect(!model.panel.explainingHelper && rig.installCalls == 0 && model.settings.manualLimit == 80)
            model.stepManualLimit(-1)
            await waitUntil { model.limitAwaitingHelper == 75 }
            model.select(.auto)
            #expect(model.limitAwaitingHelper == nil, "changing mode drops the question")
            model.select(.manual)
            model.stepManualLimit(-1)
            await waitUntil { model.limitAwaitingHelper == 75 }
            #expect(model.panel.explainingHelper && rig.installCalls == 0, "explain before asking for a password")
            model.answerHelper(true)
            // Wait until background thread enters helper.install.
            await withCheckedContinuation { cont in
                DispatchQueue.global().async { entered.wait(); cont.resume() }
            }
            // Before install finishes, limit must NOT have been saved yet, and repeated presses are ignored.
            #expect(model.settings.manualLimit == 80)
            #expect(stores.loadSettings().manualLimit == 80)
            model.stepManualLimit(-1)
            model.stepManualLimit(-1)
            model.stepManualLimit(-1)
            #expect(rig.installCalls == 1)

            gate.signal()
            await waitUntil { model.settings.manualLimit == 75 && rig.state.effectiveLimit == 75 }
            #expect(rig.installCalls == 1)
            #expect(model.settings.manualLimit == 75)
            #expect(stores.loadSettings().manualLimit == 75)
            #expect(model.problem == nil)
        }

        // 2. Wrong helper version triggers install before saving.
        do {
            let stores = temporaryStores()
            defer { try? FileManager.default.removeItem(at: stores.folder) }
            let rig = FakeLowLimitRig(helperStatus: .wrongVersion(0))
            let model = AppModel(stores: stores, limiter: rig.limiter, helper: rig.helper)
            model.select(.manual)
            await waitUntil { rig.state.effectiveLimit == 80 }

            await waitUntil { model.minimumManualLimit == 10 }
            model.stepManualLimit(-1)
            await waitUntil { model.limitAwaitingHelper == 75 }
            #expect(model.panel.explainingHelper && rig.installCalls == 0, "explain before asking for a password")
            model.answerHelper(true)
            await waitUntil { model.settings.manualLimit == 75 && rig.state.effectiveLimit == 75 }
            #expect(rig.installCalls == 1)
            #expect(model.problem == nil)
        }

        // 3. Install cancelled: stays at 80, no error.
        do {
            let stores = temporaryStores()
            defer { try? FileManager.default.removeItem(at: stores.folder) }
            let rig = FakeLowLimitRig(helperStatus: .missing)
            rig.installResult = .cancelled
            let model = AppModel(stores: stores, limiter: rig.limiter, helper: rig.helper)
            model.select(.manual)
            await waitUntil { rig.state.effectiveLimit == 80 }

            await waitUntil { model.minimumManualLimit == 10 }
            model.stepManualLimit(-1)
            await waitUntil { model.limitAwaitingHelper == 75 }
            #expect(model.panel.explainingHelper && rig.installCalls == 0, "explain before asking for a password")
            model.answerHelper(true)
            await waitUntil { rig.installCalls == 1 }
            try? await Task.sleep(for: .milliseconds(50))
            #expect(model.settings.manualLimit == 80)
            #expect(stores.loadSettings().manualLimit == 80)
            #expect(model.problem == nil)
        }

        // 4. Install failed: stays at 80, shows HELPER NOT INSTALLED, and RETRY recovers.
        do {
            let stores = temporaryStores()
            defer { try? FileManager.default.removeItem(at: stores.folder) }
            let rig = FakeLowLimitRig(helperStatus: .missing)
            rig.installResult = .failed("auth failed")
            let model = AppModel(stores: stores, limiter: rig.limiter, helper: rig.helper)
            model.select(.manual)
            await waitUntil { rig.state.effectiveLimit == 80 }

            await waitUntil { model.minimumManualLimit == 10 }
            model.stepManualLimit(-1)
            await waitUntil { model.limitAwaitingHelper == 75 }
            #expect(model.panel.explainingHelper && rig.installCalls == 0, "explain before asking for a password")
            model.answerHelper(true)
            await waitUntil { model.problem == .helperNotInstalled }
            #expect(model.problem?.rawValue == "HELPER NOT INSTALLED")
            #expect(model.settings.manualLimit == 80)
            #expect(stores.loadSettings().manualLimit == 80)

            rig.installResult = .installed
            model.retry()
            await waitUntil { model.settings.manualLimit == 75 && rig.state.effectiveLimit == 75 && model.problem == nil }
            #expect(rig.installCalls == 2)
            #expect(model.settings.manualLimit == 75)
            #expect(model.problem == nil)
        }

        // 5. End-to-end transitions at 50: 80 -> 50 -> 80 -> 50 -> top up -> back to 50 -> OFF -> 50 -> quit leaves 50.
        do {
            let stores = temporaryStores()
            defer { try? FileManager.default.removeItem(at: stores.folder) }
            try stores.save(try Settings(mode: .manual, manualLimit: 50, savedOptimizedCharging: true))
            let rig = FakeLowLimitRig(limit: 80, limitOn: true, optimizedOn: false, helperStatus: .ready)
            let model = AppModel(stores: stores, limiter: rig.limiter, helper: rig.helper)

            model.select(.manual)
            await waitUntil { rig.state.effectiveLimit == 50 }
            #expect(rig.state.effectiveLimit == 50)

            // 50 -> 80
            model.stepManualLimit(6)
            await waitUntil { rig.state.effectiveLimit == 80 }
            #expect(model.settings.manualLimit == 80)

            // 80 -> 50
            model.stepManualLimit(-6)
            await waitUntil { rig.state.effectiveLimit == 50 }
            #expect(model.settings.manualLimit == 50)

            // Top up from 50 -> 100 -> back to 50 (re-enables MCL then calls helper).
            rig.clearLog()
            model.toggleTopUp()
            await waitUntil { rig.state.effectiveLimit == 100 }
            #expect(!rig.state.limitOn)
            model.toggleTopUp()
            await waitUntil { rig.state.effectiveLimit == 50 }
            #expect(rig.log.contains("powerui.enable"))
            #expect(rig.log.contains("helper.set 50"))

            // 50 -> OFF restores Optimized Charging.
            model.select(.off)
            await waitUntil { rig.state.effectiveLimit == 100 && rig.state.optimizedOn }
            #expect(rig.state == LimiterState(limit: 100, limitOn: false, optimizedOn: true))

            // Back to MANUAL 50 + top up, then quit leaves 50!
            model.select(.manual)
            await waitUntil { rig.state.effectiveLimit == 50 }
            model.toggleTopUp()
            await waitUntil { rig.state.effectiveLimit == 100 }
            var quitDone = false
            model.prepareToQuit { quitDone = true }
            await waitUntil { quitDone }
            #expect(quitDone)
            #expect(rig.state.effectiveLimit == 50)
        }

        // 6. Never prompt from launch, wake, clock/timezone, or background checks.
        do {
            let stores = temporaryStores()
            defer { try? FileManager.default.removeItem(at: stores.folder) }
            try stores.save(try Settings(mode: .manual, manualLimit: 50, savedOptimizedCharging: true))
            let rig = FakeLowLimitRig(limit: 80, limitOn: true, optimizedOn: false, helperStatus: .missing)
            let fakeBattery = BatteryInfo(percent: 60, onAC: true, isCharging: false)
            let model = AppModel(stores: stores, limiter: rig.limiter, helper: rig.helper, readBattery: { fakeBattery })

            model.sample(recheck: true)
            await waitUntil { model.problem == .limitNotSet }
            NotificationCenter.default.post(name: .NSSystemClockDidChange, object: nil)
            NotificationCenter.default.post(name: .NSSystemTimeZoneDidChange, object: nil)
            NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didWakeNotification, object: nil)
            try? await Task.sleep(for: .milliseconds(60))
            #expect(rig.installCalls == 0)
            #expect(model.problem == .limitNotSet)
        }

        // 7. On macOS other than 27 (or missing enableMCL:), minus stops at 80 without prompting.
        do {
            let stores = temporaryStores()
            defer { try? FileManager.default.removeItem(at: stores.folder) }
            let rig = FakeLowLimitRig(majorVersion: 26, helperStatus: .missing)
            let model = AppModel(stores: stores, limiter: rig.limiter, helper: rig.helper)
            model.select(.manual)
            await waitUntil { rig.state.effectiveLimit == 80 }
            #expect(model.minimumManualLimit == 80)
            #expect(model.panel.minimumManualLimit == 80)
            model.stepManualLimit(-1)
            #expect(model.settings.manualLimit == 80)
            #expect(rig.installCalls == 0)
        }
    }

    @Test @MainActor func changingModeDropsARequestBelow80() async throws {
        let stores = temporaryStores()
        defer { try? FileManager.default.removeItem(at: stores.folder) }
        let rig = FakeLowLimitRig(helperStatus: .missing)
        let model = AppModel(stores: stores, limiter: rig.limiter, helper: rig.helper)
        model.select(.manual)
        await waitUntil { model.minimumManualLimit == 10 }

        func ask() async {
            // A dropped request can take a moment to clear, and presses are ignored until then.
            await waitUntil {
                if model.limitAwaitingHelper == nil { model.stepManualLimit(-1) }
                return model.limitAwaitingHelper == 75
            }
            #expect(model.limitAwaitingHelper == 75)
        }

        // CONTINUE, then a change of mind before the password window: it never appears.
        let changes: [@MainActor () -> Void] = [
            { model.select(.off) },
            { model.select(.off); model.select(.manual) },
            { model.toggleTopUp(); model.toggleTopUp() },
        ]
        for change in changes {
            model.select(.manual)
            await ask()
            model.answerHelper(true)
            change()
            try await Task.sleep(for: .milliseconds(100))
            #expect(rig.installCalls == 0)
            #expect(model.settings.manualLimit == 80)
        }

        // Starting a top up also takes the question away.
        await ask()
        model.toggleTopUp()
        #expect(model.limitAwaitingHelper == nil)
        model.toggleTopUp()

        // A late failure doesn't bring back an old error.
        let gate = DispatchSemaphore(value: 0), entered = DispatchSemaphore(value: 0)
        rig.setInstallGate(gate, entered: entered)
        rig.installResult = .failed("late")
        await ask()
        model.answerHelper(true)
        let started = await withCheckedContinuation { cont in
            DispatchQueue.global().async { cont.resume(returning: entered.wait(timeout: .now() + 5) == .success) }
        }
        #expect(started)
        model.select(.auto)
        gate.signal()
        try await Task.sleep(for: .milliseconds(100))
        #expect(rig.installCalls == 1)
        #expect(rig.prompts == 0, "no password window for a request the owner dropped")
        #expect(model.problem == nil)
        #expect(model.settings.manualLimit == 80)
    }

    @Test @MainActor func installerAsksAgainJustBeforeThePasswordWindow() throws {
        let app = FileManager.default.temporaryDirectory.appending(path: "PixelCapAsk-\(UUID().uuidString).app")
        defer { try? FileManager.default.removeItem(at: app) }
        try FileManager.default.createDirectory(at: app.appending(path: "Contents"), withIntermediateDirectories: true)
        let info = try PropertyListSerialization.data(fromPropertyList: ["PixelCapHelperSHA256": "0"], format: .xml, options: 0)
        try info.write(to: app.appending(path: "Contents/Info.plist"))
        let bundle = try #require(Bundle(url: app))

        // A fake installer: nothing here can show a password window.
        var runs = 0
        func install(wanted: Bool) -> HelperInstallResult {
            HelperInstaller.install(bundle: bundle, stillWanted: { wanted },
                                    runScript: { _ in runs += 1; return .installed }, verifyStatus: { .ready })
        }
        #expect(install(wanted: false) == .cancelled)
        #expect(runs == 0)
        #expect(install(wanted: true) == .installed)
        #expect(runs == 1)
    }

    @Test @MainActor func steppingUpBeforeTheMacIsCheckedKeepsTheSavedLimit() async throws {
        let stores = temporaryStores()
        defer { try? FileManager.default.removeItem(at: stores.folder) }
        try stores.save(try Settings(mode: .manual, manualLimit: 50))
        let rig = FakeLowLimitRig()
        let model = AppModel(stores: stores, limiter: rig.limiter, helper: rig.helper)

        model.stepManualLimit(1)
        #expect(model.settings.manualLimit == 50)
        model.select(.manual)
        await waitUntil { model.minimumManualLimit == 10 }
        model.stepManualLimit(1)
        await waitUntil { model.settings.manualLimit == 55 }
        #expect(model.settings.manualLimit == 55)
    }

    @Test @MainActor func aSavedLowLimitTheMacCannotSetStepsBackUpWithoutAPassword() async throws {
        let stores = temporaryStores()
        defer { try? FileManager.default.removeItem(at: stores.folder) }
        try stores.save(try Settings(mode: .manual, manualLimit: 50))
        let rig = FakeLowLimitRig(majorVersion: 26, helperStatus: .missing)
        let model = AppModel(stores: stores, limiter: rig.limiter, helper: rig.helper)
        model.select(.manual)
        await waitUntil { model.problem == .limitNotSet }

        model.stepManualLimit(-1)
        #expect(model.settings.manualLimit == 50)
        model.stepManualLimit(1)
        #expect(model.settings.manualLimit == 80)
        await waitUntil { model.problem == nil }
        #expect(rig.installCalls == 0 && model.limitAwaitingHelper == nil)
    }

    @Test func restoreWithAndWithoutHelper() throws {
        // Without helper: no helper message, exit 0.
        do {
            let stores = temporaryStores()
            defer { try? FileManager.default.removeItem(at: stores.folder) }
            try stores.save(try Settings(mode: .manual, manualLimit: 50, savedOptimizedCharging: true))
            let limiter = MockLimiter(limit: 50, limitOn: true, optimizedOn: false)
            var removed = false
            var output: [String] = []
            let code = Restore.run(
                stores: stores, limiter: limiter,
                helperInstalled: { false },
                removeHelper: { removed = true },
                write: { output.append($0) }
            )
            #expect(code == 0)
            #expect(!removed)
            #expect(output == ["Normal charging restored."])
        }

        // With helper present: restores charging first, then removes helper and prints confirmation.
        do {
            let stores = temporaryStores()
            defer { try? FileManager.default.removeItem(at: stores.folder) }
            try stores.save(try Settings(mode: .manual, manualLimit: 50, savedOptimizedCharging: true))
            let limiter = MockLimiter(limit: 50, limitOn: true, optimizedOn: false)
            var sawRestoredBeforeRemove = false
            var output: [String] = []
            let code = Restore.run(
                stores: stores, limiter: limiter,
                helperInstalled: { true },
                removeHelper: { sawRestoredBeforeRemove = (limiter.state.effectiveLimit == 100 && limiter.state.optimizedOn) },
                write: { output.append($0) }
            )
            #expect(code == 0)
            #expect(sawRestoredBeforeRemove)
            #expect(output == ["Normal charging restored.", "Helper removed."])
        }

        // Helper removal failure: prints exact two paths and manual bootout/rm command, exits 1.
        do {
            let stores = temporaryStores()
            defer { try? FileManager.default.removeItem(at: stores.folder) }
            try stores.save(try Settings(mode: .manual, manualLimit: 50, savedOptimizedCharging: true))
            let limiter = MockLimiter(limit: 50, limitOn: true, optimizedOn: false)
            var output: [String] = []
            let code = Restore.run(
                stores: stores, limiter: limiter,
                helperInstalled: { true },
                removeHelper: { throw PowerUILimiter.Failure(errorDescription: "helper timed out") },
                write: { output.append($0) }
            )
            #expect(code == 1)
            #expect(output.first == "Normal charging restored.")
            let joined = output.joined(separator: "\n")
            #expect(joined.contains("sudo launchctl bootout system/com.pixelcap.helper"))
            #expect(joined.contains("/Library/LaunchDaemons/com.pixelcap.helper.plist"))
            #expect(joined.contains("/Library/PrivilegedHelperTools/com.pixelcap.helper"))
        }

        // Restoring charging fails: reports failure, keeps the helper and says how to remove it.
        do {
            let stores = temporaryStores()
            defer { try? FileManager.default.removeItem(at: stores.folder) }
            let limiter = MockLimiter(limit: 50, limitOn: true, optimizedOn: false)
            limiter.fail = true
            var removed = false
            var output: [String] = []
            let code = Restore.run(
                stores: stores, limiter: limiter,
                helperInstalled: { true },
                removeHelper: { removed = true },
                write: { output.append($0) }
            )
            #expect(code == 1)
            #expect(!removed)
            #expect(output.first?.hasPrefix("Couldn't restore normal charging:") == true)
            #expect(output.contains("  \(HelperClient.manualRemovalCommand)"), "the owner must be told the helper is still there")
        }
    }

    @Test func helperRequestValidationPeerAuthAndXPCTimeout() throws {
        // Pure request validation: non-dictionary, missing/wrong op, extra keys, wrong types, out-of-range limits.
        #expect(pixelcap_helper_parse_request(xpc_int64_create(42)).op == PIXELCAP_HELPER_OP_INVALID)
        #expect(pixelcap_helper_parse_request(xpc_string_create("version")).op == PIXELCAP_HELPER_OP_INVALID)
        #expect(pixelcap_helper_parse_request(xpc_array_create(nil, 0)).op == PIXELCAP_HELPER_OP_INVALID)

        func dict(_ build: (xpc_object_t) -> Void) -> xpc_object_t {
            let d = xpc_dictionary_create(nil, nil, 0)
            build(d)
            return d
        }

        #expect(pixelcap_helper_parse_request(dict { _ in }).op == PIXELCAP_HELPER_OP_INVALID)
        #expect(pixelcap_helper_parse_request(dict { xpc_dictionary_set_int64($0, "op", 1) }).op == PIXELCAP_HELPER_OP_INVALID)
        #expect(pixelcap_helper_parse_request(dict { xpc_dictionary_set_string($0, "op", "exec") }).op == PIXELCAP_HELPER_OP_INVALID)
        #expect(pixelcap_helper_parse_request(dict { xpc_dictionary_set_string($0, "op", "") }).op == PIXELCAP_HELPER_OP_INVALID)

        #expect(pixelcap_helper_parse_request(dict { xpc_dictionary_set_string($0, "op", "version") }).op == PIXELCAP_HELPER_OP_VERSION)
        #expect(pixelcap_helper_parse_request(dict {
            xpc_dictionary_set_string($0, "op", "version")
            xpc_dictionary_set_int64($0, "extra", 1)
        }).op == PIXELCAP_HELPER_OP_INVALID)

        #expect(pixelcap_helper_parse_request(dict { xpc_dictionary_set_string($0, "op", "remove") }).op == PIXELCAP_HELPER_OP_REMOVE)
        #expect(pixelcap_helper_parse_request(dict {
            xpc_dictionary_set_string($0, "op", "remove")
            xpc_dictionary_set_string($0, "path", "/tmp/x")
        }).op == PIXELCAP_HELPER_OP_INVALID)

        // set: missing limit, extra key, wrong types (uint64, double, string, bool).
        #expect(pixelcap_helper_parse_request(dict { xpc_dictionary_set_string($0, "op", "set") }).op == PIXELCAP_HELPER_OP_INVALID)
        #expect(pixelcap_helper_parse_request(dict {
            xpc_dictionary_set_string($0, "op", "set")
            xpc_dictionary_set_int64($0, "limit", 50)
            xpc_dictionary_set_string($0, "extra", "nope")
        }).op == PIXELCAP_HELPER_OP_INVALID)
        #expect(pixelcap_helper_parse_request(dict {
            xpc_dictionary_set_string($0, "op", "set")
            xpc_dictionary_set_uint64($0, "limit", 50)
        }).op == PIXELCAP_HELPER_OP_INVALID)
        #expect(pixelcap_helper_parse_request(dict {
            xpc_dictionary_set_string($0, "op", "set")
            xpc_dictionary_set_double($0, "limit", 50.0)
        }).op == PIXELCAP_HELPER_OP_INVALID)
        #expect(pixelcap_helper_parse_request(dict {
            xpc_dictionary_set_string($0, "op", "set")
            xpc_dictionary_set_string($0, "limit", "50")
        }).op == PIXELCAP_HELPER_OP_INVALID)
        #expect(pixelcap_helper_parse_request(dict {
            xpc_dictionary_set_string($0, "op", "set")
            xpc_dictionary_set_bool($0, "limit", true)
        }).op == PIXELCAP_HELPER_OP_INVALID)

        // set: out-of-range limits rejected; 10, 50, 79 accepted.
        for bad in [Int64.min, -1, 0, 5, 9, 80, 100, Int64.max] {
            let parsed = pixelcap_helper_parse_request(dict {
                xpc_dictionary_set_string($0, "op", "set")
                xpc_dictionary_set_int64($0, "limit", bad)
            })
            #expect(parsed.op == PIXELCAP_HELPER_OP_INVALID, "limit \(bad) must be rejected")
        }
        for good in [10, 50, 79] {
            let parsed = pixelcap_helper_parse_request(dict {
                xpc_dictionary_set_string($0, "op", "set")
                xpc_dictionary_set_int64($0, "limit", Int64(good))
            })
            #expect(parsed.op == PIXELCAP_HELPER_OP_SET)
            #expect(parsed.limit == good)
        }

        // Peer authorization and macOS major version parsing.
        #expect(pixelcap_helper_peer_allowed(0, false, 0))
        #expect(pixelcap_helper_peer_allowed(0, true, 501))
        #expect(pixelcap_helper_peer_allowed(501, true, 501))
        #expect(!pixelcap_helper_peer_allowed(502, true, 501))
        #expect(!pixelcap_helper_peer_allowed(501, false, 501))

        #expect(pixelcap_parse_major_version("27.2.1") == 27)
        #expect(pixelcap_parse_major_version("26.5") == 26)
        #expect(pixelcap_parse_major_version("28") == 28)
        #expect(pixelcap_parse_major_version("") == 0)
        #expect(pixelcap_parse_major_version("abc") == 0)
        #expect(pixelcap_parse_major_version("-27") == 0)
        #expect(pixelcap_parse_major_version("27a") == 0)

        // In-process anonymous XPC listener: OK, REFUSED, and TIMEOUT (dead/hung helper cannot hang the queue).
        let queue = DispatchQueue(label: "com.pixelcap.test.xpc")
        func withListener(handler: @escaping (xpc_connection_t, xpc_object_t) -> Void, body: (xpc_connection_t) -> Void) {
            let listener = xpc_connection_create(nil, queue)
            xpc_connection_set_event_handler(listener) { event in
                if xpc_get_type(event) == XPC_TYPE_CONNECTION {
                    let peer = event
                    xpc_connection_set_target_queue(peer, queue)
                    xpc_connection_set_event_handler(peer) { msg in
                        if xpc_get_type(msg) == XPC_TYPE_DICTIONARY { handler(peer, msg) }
                    }
                    xpc_connection_resume(peer)
                }
            }
            xpc_connection_resume(listener)
            defer { xpc_connection_cancel(listener) }
            let endpoint = xpc_endpoint_create(listener)
            let client = xpc_connection_create_from_endpoint(endpoint)
            body(client)
        }

        var errBuf = [CChar](repeating: 0, count: 128)
        // OK reply
        withListener(handler: { peer, msg in
            if let reply = xpc_dictionary_create_reply(msg) {
                xpc_dictionary_set_bool(reply, "ok", true)
                xpc_dictionary_set_int64(reply, "version", Int64(PIXELCAP_HELPER_VERSION))
                xpc_connection_send_message(peer, reply)
            }
        }) { client in
            var reply: xpc_object_t?
            let req = dict { xpc_dictionary_set_string($0, "op", "version") }
            let status = pixelcap_helper_send_connection(client, req, 1000, &reply, &errBuf, errBuf.count)
            #expect(status == PIXELCAP_HELPER_OK)
            #expect(reply.map { xpc_dictionary_get_int64($0, "version") } == Int64(PIXELCAP_HELPER_VERSION))
        }

        // Refused reply
        withListener(handler: { peer, msg in
            if let reply = xpc_dictionary_create_reply(msg) {
                xpc_dictionary_set_bool(reply, "ok", false)
                xpc_dictionary_set_string(reply, "error", "refused by peer")
                xpc_connection_send_message(peer, reply)
            }
        }) { client in
            let req = dict { xpc_dictionary_set_string($0, "op", "version") }
            let status = pixelcap_helper_send_connection(client, req, 1000, nil, &errBuf, errBuf.count)
            #expect(status == PIXELCAP_HELPER_REFUSED)
            #expect(String(cString: errBuf) == "refused by peer")
        }

        // Hanging listener (retains request without replying) -> times out promptly instead of hanging forever.
        var heldMessages: [xpc_object_t] = []
        let heldLock = NSLock()
        withListener(handler: { _, msg in
            heldLock.withLock { heldMessages.append(msg) }
        }) { client in
            let req = dict { xpc_dictionary_set_string($0, "op", "version") }
            let started = Date.now
            let status = pixelcap_helper_send_connection(client, req, 120, nil, &errBuf, errBuf.count)
            #expect(status == PIXELCAP_HELPER_TIMEOUT)
            #expect(Date.now.timeIntervalSince(started) < 2.0)
        }
        heldLock.withLock { heldMessages.removeAll() }
    }

    @Test @MainActor func helperInstallerScriptRefusalsAndStagingInTempFolder() throws {
        // The same call the installer makes, with a harmless script: arguments arrive intact, and cancelling isn't an error.
        let check = "on run argv\nif (item 2 of argv) is not \"a b'$(id)\" then error \"mangled\" number 9\nend run"
        #expect(HelperInstaller.runInstaller(["x", "a b'$(id)"], source: check) == .installed)
        #expect(HelperInstaller.runInstaller([], source: "error number -128") == .cancelled)
        #expect(HelperInstaller.runInstaller([], source: "error \"denied\" number 5") == .failed("denied"))
        #expect(NSAppleScript(source: HelperInstaller.appleScript)?.compileAndReturnError(nil) == true)

        let files = FileManager.default
        let root = files.temporaryDirectory.appending(path: "PixelCapScriptTest-\(UUID().uuidString)")
        defer { try? files.removeItem(at: root) }
        try files.createDirectory(at: root, withIntermediateDirectories: true)

        let goodSource = root.appending(path: "PixelCapHelper")
        try Data("#!/bin/sh\necho fake-helper\n".utf8).write(to: goodSource)
        let goodHash = SHA256.hash(data: try Data(contentsOf: goodSource)).map { String(format: "%02x", $0) }.joined()

        let symlinkSource = root.appending(path: "symlink-helper")
        try files.createSymbolicLink(at: symlinkSource, withDestinationURL: goodSource)
        // Without the hash written at build time, it gives up before asking for a password.
        #expect(HelperInstaller.install(bundle: Bundle(for: MockLimiter.self), stillWanted: { true }, verifyStatus: { .missing }) == .failed("no helper hash in this build"))

        func runSh(_ script: String, _ args: [String]) throws -> (status: Int32, stderr: String) {
            let p = Process()
            p.executableURL = URL(filePath: "/bin/sh")
            p.arguments = ["-c", script, "pixelcap-install"] + args
            let errPipe = Pipe()
            p.standardOutput = FileHandle.nullDevice
            p.standardError = errPipe
            try p.run()
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            return (p.terminationStatus, String(decoding: errData, as: UTF8.self))
        }

        // 1. Exact unmodified constant script refuses invalid arguments, hashes, and non-regular sources before touching /Library.
        #expect(try runSh(HelperInstaller.installScript, []).status != 0)
        #expect(try runSh(HelperInstaller.installScript, [goodSource.path]).status != 0)
        #expect(try runSh(HelperInstaller.installScript, [goodSource.path, goodHash, "extra"]).status != 0)
        #expect(try runSh(HelperInstaller.installScript, [goodSource.path, "abc"]).status != 0)
        #expect(try runSh(HelperInstaller.installScript, [goodSource.path, goodHash.uppercased()]).status != 0)
        #expect(try runSh(HelperInstaller.installScript, [goodSource.path, String(repeating: "z", count: 64)]).status != 0)
        #expect(try runSh(HelperInstaller.installScript, [root.appending(path: "missing").path, goodHash]).status != 0)
        #expect(try runSh(HelperInstaller.installScript, [root.path, goodHash]).status != 0)
        #expect(try runSh(HelperInstaller.installScript, [symlinkSource.path, goodHash]).status != 0)

        // 2. Relocate only the fixed /Library paths and chown/launchctl commands into our temp folder to test staging, hash check, and rollback.
        let helperDir = root.appending(path: "PrivilegedHelperTools")
        let plistDir = root.appending(path: "LaunchDaemons")
        let fakeBin = root.appending(path: "bin")
        try files.createDirectory(at: fakeBin, withIntermediateDirectories: true)

        let fakeChown = fakeBin.appending(path: "chown")
        try Data("#!/bin/sh\nexit 0\n".utf8).write(to: fakeChown)
        try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fakeChown.path)

        let launchctlLog = root.appending(path: "launchctl.log")
        let failFlag = root.appending(path: "fail-bootstrap")
        let fakeLaunchctl = fakeBin.appending(path: "launchctl")
        let launchctlBody = """
        #!/bin/sh
        echo "$@" >> "\(launchctlLog.path)"
        if [ "$1" = "bootstrap" ] && [ -f "\(failFlag.path)" ]; then
            exit 1
        fi
        exit 0
        """
        try Data(launchctlBody.utf8).write(to: fakeLaunchctl)
        try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fakeLaunchctl.path)

        var relocated = HelperInstaller.installScript
        let replacements: [(String, String)] = [
            (#"HELPER_DIR="/Library/PrivilegedHelperTools""#, #"HELPER_DIR="\#(helperDir.path)""#),
            (#"PLIST_DIR="/Library/LaunchDaemons""#, #"PLIST_DIR="\#(plistDir.path)""#),
            ("/usr/sbin/chown", fakeChown.path),
            ("/bin/launchctl", fakeLaunchctl.path),
        ]
        for (old, new) in replacements {
            try #require(relocated.contains(old), "expected script to contain \(old)")
            relocated = relocated.replacingOccurrences(of: old, with: new)
        }

        // Hash mismatch fails closed, cleans up staging dir, and installs nothing.
        let wrongHash = String(repeating: "0", count: 64)
        let badRun = try runSh(relocated, [goodSource.path, wrongHash])
        #expect(badRun.status != 0)
        #expect(badRun.stderr.contains("hash mismatch"))
        #expect((try? files.contentsOfDirectory(atPath: helperDir.path))?.isEmpty == true)
        #expect(!files.fileExists(atPath: plistDir.appending(path: "com.pixelcap.helper.plist").path))

        // Valid hash installs helper (755) + plist (644), calls bootout then bootstrap, and removes staging dir.
        let okRun = try runSh(relocated, [goodSource.path, goodHash])
        #expect(okRun.status == 0, "stderr: \(okRun.stderr)")
        let installedHelper = helperDir.appending(path: "com.pixelcap.helper")
        let installedPlist = plistDir.appending(path: "com.pixelcap.helper.plist")
        #expect(files.fileExists(atPath: installedHelper.path))
        #expect(files.fileExists(atPath: installedPlist.path))
        #expect(try files.contentsOfDirectory(atPath: helperDir.path) == ["com.pixelcap.helper"])
        let helperPerms = (try files.attributesOfItem(atPath: installedHelper.path)[.posixPermissions] as? NSNumber)?.intValue
        let plistPerms = (try files.attributesOfItem(atPath: installedPlist.path)[.posixPermissions] as? NSNumber)?.intValue
        #expect(helperPerms == 0o755)
        #expect(plistPerms == 0o644)
        let plistDict = try #require(NSDictionary(contentsOf: installedPlist))
        #expect(plistDict["Label"] as? String == "com.pixelcap.helper")
        #expect(plistDict["ProgramArguments"] as? [String] == ["/Library/PrivilegedHelperTools/com.pixelcap.helper"])
        #expect((plistDict["MachServices"] as? [String: Bool])?["com.pixelcap.helper"] == true)
        let launchctlLines = try String(contentsOf: launchctlLog, encoding: .utf8).split(separator: "\n").map(String.init)
        #expect(launchctlLines == [
            "bootout system/com.pixelcap.helper",
            "bootstrap system \(installedPlist.path)",
        ])

        // Bootstrap failure rolls back both files and cleans up staging dir (nothing half-installed).
        try files.removeItem(at: launchctlLog)
        try Data("1".utf8).write(to: failFlag)
        let failRun = try runSh(relocated, [goodSource.path, goodHash])
        #expect(failRun.status != 0)
        #expect(try String(contentsOf: launchctlLog, encoding: .utf8).split(separator: "\n").filter { $0.hasPrefix("bootstrap") }.count == 5)
        #expect(!files.fileExists(atPath: installedHelper.path))
        #expect(!files.fileExists(atPath: installedPlist.path))
        #expect((try? files.contentsOfDirectory(atPath: helperDir.path))?.isEmpty == true)
    }

    @Test func updaterCoversNestedHelperAndRejectsTamperedHelper() async throws {
        let files = FileManager.default
        let folder = files.temporaryDirectory.appending(path: "PixelCapNestedUpdate-\(UUID().uuidString)")
        defer { try? files.removeItem(at: folder) }
        try files.createDirectory(at: folder, withIntermediateDirectories: true)

        func run(_ path: String, _ args: String...) throws {
            let p = Process()
            p.executableURL = URL(filePath: path)
            p.arguments = args
            p.standardError = FileHandle.nullDevice
            try p.run()
            p.waitUntilExit()
            try #require(p.terminationStatus == 0)
        }

        func makeApp(_ version: String, in name: String, signHelper: Bool = true, tamperHelper: Bool = false) throws -> URL {
            let app = folder.appending(path: "\(name)/PixelCap.app")
            try files.createDirectory(at: app.appending(path: "Contents/MacOS"), withIntermediateDirectories: true)
            try files.createDirectory(at: app.appending(path: "Contents/Helpers"), withIntermediateDirectories: true)
            try files.copyItem(atPath: "/usr/bin/true", toPath: app.appending(path: "Contents/MacOS/PixelCap").path)
            let helper = app.appending(path: "Contents/Helpers/PixelCapHelper")
            try files.copyItem(atPath: "/usr/bin/true", toPath: helper.path)
            let info: NSDictionary = ["CFBundleIdentifier": "com.pixelcap.app", "CFBundleShortVersionString": version, "CFBundleExecutable": "PixelCap", "CFBundlePackageType": "APPL"]
            try info.write(to: app.appending(path: "Contents/Info.plist"))
            if signHelper {
                try run("/usr/bin/codesign", "--force", "--sign", "-", helper.path)
            }
            try run("/usr/bin/codesign", "--force", "--sign", "-", app.path)
            if tamperHelper {
                // Append a byte to the nested helper binary after signing.
                let handle = try FileHandle(forWritingTo: helper)
                try handle.seekToEnd()
                try handle.write(contentsOf: Data([0x00]))
                try handle.close()
            }
            return app
        }

        let key = Curve25519.Signing.PrivateKey()
        let updater = Updater(feed: folder, publicKey: key.publicKey.rawRepresentation.base64EncodedString(), current: try #require(AppVersion("1.0.0")))
        let installed = try makeApp("1.0.0", in: "installed")

        func publish(_ app: URL, version: String) throws -> Release {
            let zip = app.deletingLastPathComponent().appending(path: "app.zip")
            try run("/usr/bin/ditto", "-c", "-k", "--keepParent", app.path, zip.path)
            let sig = zip.appendingPathExtension("sig")
            try Data(key.signature(for: Data(contentsOf: zip)).base64EncodedString().utf8).write(to: sig)
            return Release(version: try #require(AppVersion(version)), archive: zip, signature: sig)
        }

        // Tampered nested helper is rejected, leaving installed app untouched.
        let tampered = try makeApp("1.1.0", in: "tampered", tamperHelper: true)
        await #expect(throws: Updater.Failure.self) {
            try await updater.install(try publish(tampered, version: "1.1.0"), over: installed)
        }
        #expect(NSDictionary(contentsOf: installed.appending(path: "Contents/Info.plist"))?["CFBundleShortVersionString"] as? String == "1.0.0")

        // Genuine bundle with signed nested helper installs cleanly and verifies --strict --deep.
        let genuine = try makeApp("1.1.0", in: "genuine")
        try await updater.install(try publish(genuine, version: "1.1.0"), over: installed)
        #expect(NSDictionary(contentsOf: installed.appending(path: "Contents/Info.plist"))?["CFBundleShortVersionString"] as? String == "1.1.0")
        try run("/usr/bin/codesign", "--verify", "--strict", "--deep", installed.path)
    }

    @Test @MainActor func autoNeverLeaksLowManualLimitAndNeverCallsHelper() async throws {
        // 1. Saved manualLimit 50 in AUTO with top up ending on launch, wake, and re-check -> always >= 80, never calls helper.
        do {
            let stores = temporaryStores()
            defer { try? FileManager.default.removeItem(at: stores.folder) }
            try stores.save(try Settings(mode: .auto, manualLimit: 50, topUp: TopUp(sawCharging: true), savedOptimizedCharging: true))
            let rig = FakeLowLimitRig(limit: 100, limitOn: false, optimizedOn: false, helperStatus: .ready)
            let fullBattery = BatteryInfo(percent: 100, onAC: true, isCharging: false)
            let model = AppModel(stores: stores, limiter: rig.limiter, helper: rig.helper, readBattery: { fullBattery })
            #expect(model.settings.mode == .auto && model.settings.manualLimit == 50)

            // Launch check (via start) ends top up and applies AUTO's 80 (never 50).
            model.start()
            await waitUntil { rig.state.effectiveLimit == 80 }
            #expect(model.settings.topUp == nil)
            #expect(rig.state.effectiveLimit == 80)
            #expect(rig.log == ["powerui.set 80"])
            #expect(!rig.log.contains { $0.hasPrefix("helper.") })
            #expect(rig.installCalls == 0)

            // Wake re-check after an outside drift reapplies 80 (never 50), never calling helper.
            try rig.limiter.setLimit(95)
            rig.clearLog()
            NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didWakeNotification, object: nil)
            await waitUntil { rig.state.effectiveLimit == 80 }
            #expect(rig.log == ["powerui.set 80"])

            // Clock / hourly re-check after an outside drift reapplies 80 (never 50), never calling helper.
            try rig.limiter.setLimit(95)
            rig.clearLog()
            NotificationCenter.default.post(name: .NSSystemClockDidChange, object: nil)
            await waitUntil { rig.state.effectiveLimit == 80 }
            #expect(rig.log == ["powerui.set 80"])
            #expect(!rig.log.contains { $0.hasPrefix("helper.") })

            // Quit from AUTO with saved manualLimit 50 leaves 80 (never 50) and never calls helper.
            rig.clearLog()
            var quitDone = false
            model.prepareToQuit { quitDone = true }
            await waitUntil { quitDone }
            #expect(rig.state.effectiveLimit == 80)
            #expect(!rig.log.contains { $0.hasPrefix("helper.") })
        }

        // 2. MANUAL 50 -> AUTO -> MANUAL returns to 50; MANUAL 50 -> OFF never calls helper.
        do {
            let stores = temporaryStores()
            defer { try? FileManager.default.removeItem(at: stores.folder) }
            try stores.save(try Settings(mode: .manual, manualLimit: 50, savedOptimizedCharging: true))
            let rig = FakeLowLimitRig(limit: 50, limitOn: true, optimizedOn: false, helperStatus: .ready)
            let model = AppModel(stores: stores, limiter: rig.limiter, helper: rig.helper)

            // Switching MANUAL 50 -> AUTO applies 80 via PowerUI, zero helper calls.
            model.select(.auto)
            await waitUntil { rig.state.effectiveLimit == 80 }
            #expect(rig.log == ["powerui.set 80"])
            #expect(!rig.log.contains { $0.hasPrefix("helper.") })

            // Switching back AUTO -> MANUAL returns to the owner's saved 50 (no password prompt).
            rig.clearLog()
            model.select(.manual)
            await waitUntil { rig.state.effectiveLimit == 50 }
            #expect(rig.log == ["helper.set 50"])
            #expect(rig.installCalls == 0)

            // Switching MANUAL 50 -> OFF clears via PowerUI and restores Optimized Charging, zero helper calls.
            rig.clearLog()
            model.select(.off)
            await waitUntil { rig.state.effectiveLimit == 100 && rig.state.optimizedOn }
            #expect(rig.log == ["powerui.clear", "powerui.optimized true"])
            #expect(!rig.log.contains { $0.hasPrefix("helper.") })
        }

        // 3. Fresh install and v0.12.0 settings still start as AUTO with manualLimit 80.
        do {
            let fresh = temporaryStores()
            defer { try? FileManager.default.removeItem(at: fresh.folder) }
            let rig = FakeLowLimitRig(limit: 100, limitOn: false, optimizedOn: true, helperStatus: .missing)
            let model = AppModel(stores: fresh, limiter: rig.limiter, helper: rig.helper)
            #expect(model.settings.mode == .auto)
            #expect(model.settings.manualLimit == 80)

            let v012 = temporaryStores()
            defer { try? FileManager.default.removeItem(at: v012.folder) }
            try FileManager.default.createDirectory(at: v012.folder, withIntermediateDirectories: true)
            let legacyJSON = #"{"version":1,"mode":"auto","manualLimit":80,"savedOptimizedCharging":true,"reminders":false,"milestones":["weekdaysReady"],"lastVersion":"0.12.0"}"#
            try Data(legacyJSON.utf8).write(to: v012.folder.appending(path: "settings.json"))
            // GitHub's test Mac has no battery, so give it one.
            let legacyModel = AppModel(stores: v012, limiter: rig.limiter, helper: rig.helper,
                                       readBattery: { BatteryInfo(percent: 80, onAC: true, isCharging: false) })
            #expect(legacyModel.settings.mode == .auto)
            #expect(legacyModel.settings.manualLimit == 80)
            #expect(legacyModel.settings.lastVersion == "0.12.0")
            legacyModel.sample(recheck: true)
            await waitUntil { rig.state.effectiveLimit == 80 }
            #expect(rig.log == ["powerui.set 80", "powerui.optimized false"])
            #expect(rig.installCalls == 0)
        }
    }

    @Test @MainActor func highManualOffTopUpAndQuitNeverTouchHelperOrPrompt() async throws {
        let stores = temporaryStores()
        defer { try? FileManager.default.removeItem(at: stores.folder) }
        let rig = FakeLowLimitRig(limit: 100, limitOn: false, optimizedOn: true, helperStatus: .missing)
        let model = AppModel(stores: stores, limiter: rig.limiter, helper: rig.helper)

        // MANUAL 80 -> 85 -> 90 -> 95 -> 100 -> 90: exact same PowerUI calls as before, zero helper calls, zero prompts.
        model.select(.manual)
        await waitUntil { rig.state.effectiveLimit == 80 && !rig.state.optimizedOn }
        #expect(rig.log == ["powerui.set 80", "powerui.optimized false"])

        rig.clearLog()
        for expected in [85, 90, 95, 100] {
            model.stepManualLimit(1)
            await waitUntil { rig.state.effectiveLimit == expected }
        }
        model.stepManualLimit(-2) // 100 -> 90
        await waitUntil { rig.state.effectiveLimit == 90 }
        #expect(rig.log == ["powerui.set 85", "powerui.set 90", "powerui.set 95", "powerui.clear", "powerui.set 90"])

        // Top up from 90 -> 100 and cancel -> 90.
        rig.clearLog()
        model.toggleTopUp()
        await waitUntil { rig.state.effectiveLimit == 100 }
        model.toggleTopUp()
        await waitUntil { rig.state.effectiveLimit == 90 }
        #expect(rig.log == ["powerui.clear", "powerui.set 90"])

        // OFF restores normal charging and Optimized Battery Charging.
        rig.clearLog()
        model.select(.off)
        await waitUntil { rig.state.effectiveLimit == 100 && rig.state.optimizedOn }
        #expect(rig.log == ["powerui.clear", "powerui.optimized true"])

        // Back to MANUAL 90 + top up, then quit leaves 90.
        rig.clearLog()
        model.select(.manual)
        await waitUntil { rig.state.effectiveLimit == 90 && !rig.state.optimizedOn }
        model.toggleTopUp()
        await waitUntil { rig.state.effectiveLimit == 100 }
        var quitDone = false
        model.prepareToQuit { quitDone = true }
        await waitUntil { quitDone }
        #expect(rig.log == ["powerui.set 90", "powerui.optimized false", "powerui.clear", "powerui.set 90"])
        #expect(!rig.log.contains { $0.hasPrefix("helper.") })
        #expect(rig.installCalls == 0)
    }
}
