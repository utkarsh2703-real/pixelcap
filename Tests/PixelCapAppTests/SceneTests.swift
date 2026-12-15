import AppKit
import PixelCapCore
import SwiftUI
import Testing
@testable import PixelCap

@Suite struct SceneTests {
    private static var repoRoot: URL {
        URL(filePath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private static var resources: URL {
        repoRoot.appending(path: "Resources")
    }

    private static var sceneValuesJSON: [String: Any] {
        let url = repoRoot.appending(path: "Design/Phase4/scene-values.json")
        let data = try! Data(contentsOf: url)
        return try! JSONSerialization.jsonObject(with: data) as! [String: Any]
    }

    @Test func sceneValuesJSONParity() throws {
        let root = Self.sceneValuesJSON
        let periods = try #require(root["periods"] as? [[String: Any]])
        #expect(periods.count == TimeOfDay.allCases.count)

        let expectedByName: [String: TimeOfDay] = [
            "morning": .morning,
            "afternoon": .afternoon,
            "evening": .evening,
            "night": .night,
        ]
        for (index, entry) in periods.enumerated() {
            let name = try #require(entry["name"] as? String)
            let startHour = try #require(entry["startHour"] as? Int)
            let filename = try #require(entry["filename"] as? String)
            let time = try #require(expectedByName[name])
            #expect(TimeOfDay.allCases[index] == time)
            #expect(time.rawValue == startHour, "\(name) startHour")
            #expect(filename == "scene-\(name).png", "\(name) filename")
            #expect(Art.skyName(time) == "sky-\(name)")
            #expect(Art.cloudsName(time) == "clouds-\(name)")
            #expect(Art.cityName(time) == "city-\(name)")
        }

        let transition = try #require(root["transition"] as? [String: Any])
        #expect((transition["durationMs"] as? Int) == Motion.sceneFadeMs)
        let curve = try #require(transition["cubicBezier"] as? [NSNumber]).map(\.doubleValue)
        #expect(curve == [Motion.sceneFadeCurve.0, Motion.sceneFadeCurve.1, Motion.sceneFadeCurve.2, Motion.sceneFadeCurve.3])
        #expect((transition["reduceMotionDurationMs"] as? Int) == 0)
        let stops = try #require(transition["storyboardIncomingOpacity"] as? [NSNumber]).map(\.doubleValue)
        #expect(stops == [0, 0.25, 0.5, 0.75, 1])

        let sourcePx = try #require(root["sourcePx"] as? [Int])
        #expect(sourcePx == [640, 320])
        let visibleRectPx = try #require(root["visibleRectPx"] as? [Int])
        #expect(visibleRectPx == [0, 8, 640, 304])
        let panelSceneRectPt = try #require(root["panelSceneRectPt"] as? [NSNumber]).map(\.doubleValue)
        #expect(panelSceneRectPt == [0, 44, 320, 152])
        let spriteRectPt = try #require(root["spriteRectPt"] as? [NSNumber]).map(\.doubleValue)
        #expect(spriteRectPt == [85.5, 42, 149, 149])
    }

    @Test @MainActor func shippedArtMatchesDesignByteForByteIs640x320AndOpaque() throws {
        let artDir = Self.resources.appending(path: "Art")
        let designArtDir = Self.repoRoot.appending(path: "Design/Phase5/art")
        Art.folder = artDir

        #expect(Art.names.count == 61)
        #expect(!Art.names.contains("scene-day"))
        #expect(!FileManager.default.fileExists(atPath: artDir.appending(path: "scene-day.png").path))

        for time in TimeOfDay.allCases {
            let skyName = Art.skyName(time)
            let cloudsName = Art.cloudsName(time)
            let cityName = Art.cityName(time)
            #expect(Art.names.contains(skyName))
            #expect(Art.names.contains(cloudsName))
            #expect(Art.names.contains(cityName))

            for (name, w, h, opaqueOnly) in [(skyName, 640, 320, true), (cloudsName, 1280, 320, false), (cityName, 640, 320, false)] {
                let shippedData = try Data(contentsOf: artDir.appending(path: "\(name).png"))
                let designData = try Data(contentsOf: designArtDir.appending(path: "\(name).png"))
                #expect(shippedData == designData, "\(name).png must be byte-identical to Design/Phase5/art")

                let image = try #require(Art.image(name), "failed to load \(name)")
                let rep = try #require(image.representations.first)
                #expect(rep.pixelsWide == w, "\(name) width")
                #expect(rep.pixelsHigh == h, "\(name) height")
                if opaqueOnly {
                    let bmp = try #require(rep as? NSBitmapImageRep)
                    let ptr = try #require(bmp.bitmapData)
                    if bmp.samplesPerPixel >= 4 {
                        var minAlpha: UInt8 = 255
                        for y in 0..<bmp.pixelsHigh {
                            for x in 0..<bmp.pixelsWide {
                                minAlpha = min(minAlpha, ptr[y * bmp.bytesPerRow + x * bmp.samplesPerPixel + 3])
                            }
                        }
                        #expect(minAlpha == 255, "\(name) must be opaque")
                    }
                } else {
                    #expect(rep.hasAlpha, "\(name) alpha")
                }
            }
        }
    }

    @Test @MainActor func allFourTimesWithAllFourPosesRender() throws {
        Art.folder = Self.resources.appending(path: "Art")
        var skyByTime: [TimeOfDay: (Double, Double, Double)] = [:]

        for time in TimeOfDay.allCases {
            for pose in Pose.allCases {
                let state = Self.panelState(time: time, pose: pose)
                let renderer = ImageRenderer(content: PanelView(state: state))
                renderer.scale = 2
                let image = try #require(renderer.cgImage, "failed to render \(time) \(pose)")
                #expect(image.width == 640 && image.height == 1032)

                let left = Self.averageRGB(in: image, rect: CGRect(x: 12, y: 48, width: 28, height: 10))
                let right = Self.averageRGB(in: image, rect: CGRect(x: 280, y: 48, width: 28, height: 10))
                if pose == .holding {
                    skyByTime[time] = left
                } else if let ref = skyByTime[time] {
                    #expect(Self.rgbDistance(left, ref) < 1, "\(time) \(pose) sky should match holding")
                }
                #expect(right.0 >= 0 && right.1 >= 0 && right.2 >= 0)
            }
        }

        // Every pair of times has a clearly distinct sky.
        let times = TimeOfDay.allCases
        for i in 0..<times.count {
            for j in (i + 1)..<times.count {
                let a = try #require(skyByTime[times[i]])
                let b = try #require(skyByTime[times[j]])
                #expect(Self.rgbDistance(a, b) > 50, "\(times[i]) and \(times[j]) should have distinct skies")
            }
        }
    }

    static func panelState(time: TimeOfDay, fades: Bool = false, pose: Pose = .holding, lowPowerMode: Bool = false) -> PanelState {
        let battery: BatteryInfo
        let status: StatusLabel
        let temp: Double
        let mode: Mode
        let limit: Int?
        let topUp: Bool
        switch pose {
        case .holding:
            battery = BatteryInfo(percent: 85, onAC: true, isCharging: false)
            status = .holding; temp = 29.5; mode = .manual; limit = 85; topUp = false
        case .charging:
            battery = BatteryInfo(percent: 67, onAC: true, isCharging: true)
            status = .charging; temp = 32.5; mode = .auto; limit = 100; topUp = true
        case .hot:
            battery = BatteryInfo(percent: 85, onAC: true, isCharging: false)
            status = .holding; temp = 59.5; mode = .manual; limit = 85; topUp = false
        case .low:
            battery = BatteryInfo(percent: 17, onAC: false, isCharging: false)
            status = .onBattery; temp = 28.5; mode = .off; limit = nil; topUp = false
        }
        return PanelState(
            battery: battery,
            status: status,
            health: 96,
            cycles: 127,
            temperature: temp,
            mode: mode,
            limit: limit,
            reason: "80% IS ENOUGH TODAY",
            toppingUp: topUp,
            launchAtLogin: true,
            sceneTime: SceneTime(time, fades: fades),
            insight: LimitPlanner.explain(history: UsageHistory(), now: .now, calendar: .current),
            charts: UsageCharts(history: UsageHistory(), now: .now, calendar: .current),
            lowPowerMode: lowPowerMode
        )
    }

    static func srgbPixels(of image: CGImage) -> (width: Int, height: Int, bytes: [UInt8]) {
        let width = image.width
        let height = image.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let ctx = CGContext(
            data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return (width, height, bytes)
    }

    static func averageRGB(in image: CGImage, rect: CGRect) -> (Double, Double, Double) {
        let (width, height, bytes) = srgbPixels(of: image)
        let scaleX = CGFloat(width) / 320
        let scaleY = CGFloat(height) / 516
        let x0 = max(0, Int(floor(rect.minX * scaleX)))
        let x1 = min(width, Int(ceil(rect.maxX * scaleX)))
        let y0 = max(0, Int(floor(rect.minY * scaleY)))
        let y1 = min(height, Int(ceil(rect.maxY * scaleY)))
        var r = 0.0, g = 0.0, b = 0.0, count = 0.0
        for y in y0..<y1 {
            for x in x0..<x1 {
                let i = (y * width + x) * 4
                r += Double(bytes[i])
                g += Double(bytes[i + 1])
                b += Double(bytes[i + 2])
                count += 1
            }
        }
        guard count > 0 else { return (0, 0, 0) }
        return (r / count, g / count, b / count)
    }

    static func maxChannelDiff(_ a: CGImage, _ b: CGImage, rect: CGRect) -> Int {
        guard a.width == b.width, a.height == b.height else { return 255 }
        let pa = srgbPixels(of: a)
        let pb = srgbPixels(of: b)
        let scaleX = CGFloat(pa.width) / 320
        let scaleY = CGFloat(pa.height) / 516
        let x0 = max(0, Int(floor(rect.minX * scaleX)))
        let x1 = min(pa.width, Int(ceil(rect.maxX * scaleX)))
        let y0 = max(0, Int(floor(rect.minY * scaleY)))
        let y1 = min(pa.height, Int(ceil(rect.maxY * scaleY)))
        var worst = 0
        for y in y0..<y1 {
            for x in x0..<x1 {
                let i = (y * pa.width + x) * 4
                worst = max(worst, abs(Int(pa.bytes[i]) - Int(pb.bytes[i])))
                worst = max(worst, abs(Int(pa.bytes[i + 1]) - Int(pb.bytes[i + 1])))
                worst = max(worst, abs(Int(pa.bytes[i + 2]) - Int(pb.bytes[i + 2])))
            }
        }
        return worst
    }

    static func rgbDistance(_ a: (Double, Double, Double), _ b: (Double, Double, Double)) -> Double {
        let dr = a.0 - b.0, dg = a.1 - b.1, db = a.2 - b.2
        return (dr * dr + dg * dg + db * db).squareRoot()
    }
}

// MARK: - Live-window Phase 4 scene tests (serialized in AppTests)

extension AppTests {
    private static var sceneDisplayAwake: Bool { !NSScreen.screens.isEmpty && Notifier.ownerCanSee && !screenIsLocked }

    private static var sceneResources: URL {
        URL(filePath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Resources")
    }

    // Cloud-free sky bands (image rows 20..26) so Phase 4 fade checks stay exact while clouds drift.
    private static let leftSkyRect = CGRect(x: 12, y: 50, width: 28, height: 3)
    private static let rightSkyRect = CGRect(x: 280, y: 50, width: 28, height: 3)

    private final class SceneHarness: ObservableObject {
        @Published var state: PanelState
        @Published var events = EventQueue()
        @Published var reduceMotion: Bool? = false
        var isFading = false
        var fadeLog: [Bool] = []
        var activeReaction: ActiveReaction?
        var activeReactionLog: [ActiveReaction?] = []

        init(_ state: PanelState) { self.state = state }

        func enqueue(_ event: VoltEvent) {
            events.add(event, at: .now)
        }

        func take() -> VoltEvent? {
            events.take(at: .now)
        }
    }

    private struct SceneHarnessPanel: View {
        @ObservedObject var harness: SceneHarness

        var body: some View {
            PanelView(
                state: harness.state,
                events: harness.events,
                takeEvent: { harness.take() },
                reduceMotionOverride: harness.reduceMotion,
                onActiveReactionChange: { active in
                    harness.activeReaction = active
                    harness.activeReactionLog.append(active)
                },
                onSceneFadeChange: { fading in
                    harness.isFading = fading
                    harness.fadeLog.append(fading)
                }
            )
        }
    }

    @MainActor
    private func waitScene(timeoutMs: Int = 3500, stepMs: Int = 15, _ condition: @escaping () -> Bool) async -> Bool {
        let steps = max(1, timeoutMs / stepMs)
        for _ in 0..<steps {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(stepMs))
        }
        return condition()
    }

    @MainActor
    private func referencePictures(for times: [TimeOfDay], pose: Pose = .holding) async throws -> [TimeOfDay: CGImage] {
        let visible = try #require(NSScreen.screens.first).visibleFrame
        let icon = NSRect(x: visible.midX, y: visible.maxY, width: 22, height: 22)
        var pictures: [TimeOfDay: CGImage] = [:]
        for time in times {
            let harness = SceneHarness(SceneTests.panelState(time: time, fades: false, pose: pose, lowPowerMode: false))
            harness.reduceMotion = true
            let panel = PanelWindow(rootView: SceneHarnessPanel(harness: harness))
            panel.show(below: icon, visible: visible, animated: false)
            _ = await waitScene(timeoutMs: 1000) { panel.session.isLanded }
            try await Task.sleep(for: .milliseconds(40))
            pictures[time] = try #require(panel.picture())
            panel.hide(animated: false)
        }
        return pictures
    }

    private func skyMatchesExact(_ image: CGImage, reference: CGImage) -> Bool {
        SceneTests.maxChannelDiff(image, reference, rect: Self.leftSkyRect) == 0
            && SceneTests.maxChannelDiff(image, reference, rect: Self.rightSkyRect) == 0
    }

    private func isGenuineMixture(_ image: CGImage, from: CGImage, to: CGImage) -> Bool {
        for rect in [Self.leftSkyRect, Self.rightSkyRect] {
            let cur = SceneTests.averageRGB(in: image, rect: rect)
            let a = SceneTests.averageRGB(in: from, rect: rect)
            let b = SceneTests.averageRGB(in: to, rect: rect)
            guard SceneTests.rgbDistance(cur, a) > 12, SceneTests.rgbDistance(cur, b) > 12 else { return false }
            // Projection along segment a -> b must lie strictly inside (0.05, 0.95).
            let dx = b.0 - a.0, dy = b.1 - a.1, dz = b.2 - a.2
            let denom = dx * dx + dy * dy + dz * dz
            guard denom > 1 else { return false }
            let t = ((cur.0 - a.0) * dx + (cur.1 - a.1) * dy + (cur.2 - a.2) * dz) / denom
            guard t > 0.05 && t < 0.95 else { return false }
        }
        return true
    }

    @Test(.enabled(if: sceneDisplayAwake)) @MainActor func sceneFadeBlendsMidwayAndEndsOnExactNewScene() async throws {
        Art.folder = Self.sceneResources.appending(path: "Art")
        let refs = try await referencePictures(for: [.afternoon, .evening])
        let afternoonRef = try #require(refs[.afternoon])
        let eveningRef = try #require(refs[.evening])

        let visible = try #require(NSScreen.screens.first).visibleFrame
        let icon = NSRect(x: visible.midX, y: visible.maxY, width: 22, height: 22)
        let harness = SceneHarness(SceneTests.panelState(time: .afternoon, fades: false, lowPowerMode: false))
        harness.reduceMotion = false
        let panel = PanelWindow(rootView: SceneHarnessPanel(harness: harness))
        defer { panel.hide(animated: false) }

        panel.show(below: icon, visible: visible, animated: false)
        let landed = await waitScene { panel.session.isLanded }
        #expect(landed)
        let startMatches = await waitScene {
            guard let img = panel.picture() else { return false }
            return self.skyMatchesExact(img, reference: afternoonRef)
        }
        #expect(startMatches)

        harness.state.sceneTime = SceneTime(.evening, fades: true)

        let sawMidwayBlend = await waitScene(timeoutMs: 2500, stepMs: 15) {
            guard let img = panel.picture() else { return false }
            return self.isGenuineMixture(img, from: afternoonRef, to: eveningRef)
        }
        #expect(sawMidwayBlend, "expected genuine sky mixture on both sides during 600 ms fade")

        let fadeFinished = await waitScene(timeoutMs: 3000) {
            guard !harness.isFading, let img = panel.picture() else { return false }
            return self.skyMatchesExact(img, reference: eveningRef)
        }
        #expect(fadeFinished, "expected fade to finish on exact evening sky")
        #expect(harness.fadeLog == [true, false])
    }

    @Test(.enabled(if: sceneDisplayAwake)) @MainActor func sceneSwitchesInstantlyWhenFadeConditionsAreNotMet() async throws {
        Art.folder = Self.sceneResources.appending(path: "Art")
        let refs = try await referencePictures(for: TimeOfDay.allCases)

        let visible = try #require(NSScreen.screens.first).visibleFrame
        let icon = NSRect(x: visible.midX, y: visible.maxY, width: 22, height: 22)
        let harness = SceneHarness(SceneTests.panelState(time: .morning, fades: false, lowPowerMode: false))
        harness.reduceMotion = false
        let panel = PanelWindow(rootView: SceneHarnessPanel(harness: harness))
        defer { panel.hide(animated: false) }

        panel.show(below: icon, visible: visible, animated: false)
        #expect(await waitScene { panel.session.isLanded })

        // 1. fades == false
        harness.state.sceneTime = SceneTime(.afternoon, fades: false)
        #expect(await waitScene {
            guard let img = panel.picture() else { return false }
            return self.skyMatchesExact(img, reference: refs[.afternoon]!)
        })
        #expect(harness.fadeLog.isEmpty)

        // 2. Reduce Motion on
        harness.reduceMotion = true
        try await Task.sleep(for: .milliseconds(30))
        harness.state.sceneTime = SceneTime(.evening, fades: true)
        #expect(await waitScene {
            guard let img = panel.picture() else { return false }
            return self.skyMatchesExact(img, reference: refs[.evening]!)
        })
        #expect(harness.fadeLog.isEmpty)
        harness.reduceMotion = false

        // 3. Low Power Mode on
        harness.state.lowPowerMode = true
        try await Task.sleep(for: .milliseconds(30))
        harness.state.sceneTime = SceneTime(.night, fades: true)
        #expect(await waitScene {
            guard let img = panel.picture() else { return false }
            return self.skyMatchesExact(img, reference: refs[.night]!)
        })
        #expect(harness.fadeLog.isEmpty)
        harness.state.lowPowerMode = false

        // 4. Panel not landed (closed), and genie's opening picture already shows the current scene.
        panel.hide(animated: false)
        #expect(await waitScene { !panel.session.isLanded })
        harness.state.sceneTime = SceneTime(.morning, fades: true)
        try await Task.sleep(for: .milliseconds(50))
        #expect(harness.fadeLog.isEmpty)

        panel.show(below: icon, visible: visible, animated: true)
        let openingPicture = try #require(panel.genie?.picture)
        #expect(skyMatchesExact(openingPicture, reference: refs[.morning]!), "genie opening picture must already show current scene")
        #expect(await waitScene(timeoutMs: 3000) { panel.genie == nil && panel.session.isLanded })
        try await Task.sleep(for: .milliseconds(80))
        #expect(harness.fadeLog.isEmpty)
        let landedPicture = try #require(panel.picture())
        #expect(skyMatchesExact(landedPicture, reference: refs[.morning]!))
    }

    @Test(.enabled(if: sceneDisplayAwake)) @MainActor func sceneFadeEndsImmediatelyOnInterruptionAndNeverResumesOnReopen() async throws {
        Art.folder = Self.sceneResources.appending(path: "Art")
        let refs = try await referencePictures(for: TimeOfDay.allCases)

        let visible = try #require(NSScreen.screens.first).visibleFrame
        let icon = NSRect(x: visible.midX, y: visible.maxY, width: 22, height: 22)
        let harness = SceneHarness(SceneTests.panelState(time: .morning, fades: false, lowPowerMode: false))
        harness.reduceMotion = false
        let panel = PanelWindow(rootView: SceneHarnessPanel(harness: harness))
        defer { panel.hide(animated: false) }

        panel.show(below: icon, visible: visible, animated: false)
        #expect(await waitScene { panel.session.isLanded })

        // 1. sceneTime.fades turns false mid-fade.
        harness.state.sceneTime = SceneTime(.evening, fades: true)
        #expect(await waitScene { harness.isFading })
        harness.state.sceneTime = SceneTime(.evening, fades: false)
        #expect(await waitScene {
            guard !harness.isFading, let img = panel.picture() else { return false }
            return self.skyMatchesExact(img, reference: refs[.evening]!)
        })

        // 2. Reduce Motion turns on mid-fade.
        harness.state.sceneTime = SceneTime(.morning, fades: true)
        #expect(await waitScene { harness.isFading })
        harness.reduceMotion = true
        #expect(await waitScene {
            guard !harness.isFading, let img = panel.picture() else { return false }
            return self.skyMatchesExact(img, reference: refs[.morning]!)
        })
        harness.reduceMotion = false
        try await Task.sleep(for: .milliseconds(40))

        // 3. Low Power Mode turns on mid-fade.
        harness.state.sceneTime = SceneTime(.afternoon, fades: true)
        #expect(await waitScene { harness.isFading })
        harness.state.lowPowerMode = true
        #expect(await waitScene {
            guard !harness.isFading, let img = panel.picture() else { return false }
            return self.skyMatchesExact(img, reference: refs[.afternoon]!)
        })
        harness.state.lowPowerMode = false
        try await Task.sleep(for: .milliseconds(40))

        // 4. Closing the panel mid-fade ends it at once; reopening shows current scene with no fade.
        harness.state.sceneTime = SceneTime(.night, fades: true)
        #expect(await waitScene { harness.isFading })
        panel.hide(animated: true)
        let closingPicture = try #require(panel.genie?.picture)
        #expect(skyMatchesExact(closingPicture, reference: refs[.night]!))
        #expect(await waitScene(timeoutMs: 3000) { panel.genie == nil && !panel.isOpen && !harness.isFading })

        harness.fadeLog.removeAll()
        panel.show(below: icon, visible: visible, animated: false)
        #expect(await waitScene { panel.session.isLanded })
        try await Task.sleep(for: .milliseconds(100))
        #expect(harness.fadeLog.isEmpty)
        let reopenedPicture = try #require(panel.picture())
        #expect(skyMatchesExact(reopenedPicture, reference: refs[.night]!))
    }

    @Test(.enabled(if: sceneDisplayAwake)) @MainActor func sceneSecondChangeMidFadeAndHiddenNerdsPage() async throws {
        Art.folder = Self.sceneResources.appending(path: "Art")
        let refs = try await referencePictures(for: TimeOfDay.allCases)

        let visible = try #require(NSScreen.screens.first).visibleFrame
        let icon = NSRect(x: visible.midX, y: visible.maxY, width: 22, height: 22)
        let harness = SceneHarness(SceneTests.panelState(time: .morning, fades: false, lowPowerMode: false))
        harness.reduceMotion = false
        let panel = PanelWindow(rootView: SceneHarnessPanel(harness: harness))
        defer { panel.hide(animated: false) }

        panel.show(below: icon, visible: visible, animated: false)
        #expect(await waitScene { panel.session.isLanded })

        // Second change mid-fade ends cleanly on the newest scene.
        harness.state.sceneTime = SceneTime(.afternoon, fades: true)
        #expect(await waitScene { harness.isFading })
        try await Task.sleep(for: .milliseconds(80))
        harness.state.sceneTime = SceneTime(.night, fades: true)
        #expect(await waitScene(timeoutMs: 3000) {
            guard !harness.isFading, let img = panel.picture() else { return false }
            return self.skyMatchesExact(img, reference: refs[.night]!)
        })

        // Change while For the Nerds hides the main page: returning shows the current scene.
        func click(_ x: CGFloat, _ yFromTop: CGFloat) async throws {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let event = try #require(NSEvent.mouseEvent(
                    with: type, location: NSPoint(x: x, y: 516 - yFromTop), modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                    context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
                panel.sendEvent(event)
                try await Task.sleep(for: .milliseconds(35))
            }
        }
        try await click(284, 22)   // open menu
        try await click(200, 132)  // FOR THE NERDS
        try await Task.sleep(for: .milliseconds(320))

        harness.state.sceneTime = SceneTime(.morning, fades: true)
        try await Task.sleep(for: .milliseconds(60))

        try await click(26, 19)    // back to main page
        let returnedMorning = await waitScene(timeoutMs: 2500) {
            guard !harness.isFading, let img = panel.picture() else { return false }
            return self.skyMatchesExact(img, reference: refs[.morning]!)
        }
        #expect(returnedMorning, "returning from For the Nerds must show the current scene")
    }

    @Test(.enabled(if: sceneDisplayAwake)) @MainActor func sceneFadeDoesNotRestartOrInterruptRunningReaction() async throws {
        Art.folder = Self.sceneResources.appending(path: "Art")
        let refs = try await referencePictures(for: [.night, .evening])

        let visible = try #require(NSScreen.screens.first).visibleFrame
        let icon = NSRect(x: visible.midX, y: visible.maxY, width: 22, height: 22)
        let harness = SceneHarness(SceneTests.panelState(time: .night, fades: false, pose: .holding, lowPowerMode: false))
        harness.reduceMotion = false
        let panel = PanelWindow(rootView: SceneHarnessPanel(harness: harness))
        defer { panel.hide(animated: false) }

        panel.show(below: icon, visible: visible, animated: false)
        #expect(await waitScene { panel.session.isLanded })

        harness.enqueue(.updated(to: "0.9.0")) // 900 ms reaction
        #expect(await waitScene { harness.activeReaction?.reaction == .systemUpgrade })
        let initialReaction = try #require(harness.activeReaction)

        harness.state.sceneTime = SceneTime(.evening, fades: true)
        #expect(await waitScene { harness.isFading })
        #expect(harness.activeReaction == initialReaction)

        let bothDone = await waitScene(timeoutMs: 3500) {
            !harness.isFading && harness.activeReaction == nil
        }
        #expect(bothDone)
        #expect(harness.activeReactionLog == [initialReaction, nil])
        let finalImg = try #require(panel.picture())
        #expect(skyMatchesExact(finalImg, reference: refs[.evening]!))
    }
}
