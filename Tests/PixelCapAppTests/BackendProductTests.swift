import CryptoKit
import Foundation
import Network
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

        // 2. Read-only query of macOS's current charge limit state.
        let limiter = PowerUILimiter()
        let state = try limiter.read()
        #expect((80...100).contains(state.limit))
        #expect((80...100).contains(state.effectiveLimit))

        // 3. Bounds validation in PowerUIClient.m rejects < 80 and > 100 BEFORE calling macOS.
        #expect(throws: PowerUILimiter.Failure.self) { try limiter.setLimit(79) }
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
}
