import AppKit
import PixelCapCore
import SwiftUI
import Testing
@testable import PixelCap

@Suite struct MotionTests {
    private static var repoRoot: URL {
        URL(filePath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private static var motionJSON: [String: Any] {
        let url = repoRoot.appending(path: "Design/Phase1/motion-values.json")
        let data = try! Data(contentsOf: url)
        return try! JSONSerialization.jsonObject(with: data) as! [String: Any]
    }

    private static var phase2MotionJSON: [String: Any] {
        let url = repoRoot.appending(path: "Design/Phase2/motion-values.json")
        let data = try! Data(contentsOf: url)
        return try! JSONSerialization.jsonObject(with: data) as! [String: Any]
    }

    private static var displayIsAwake: Bool { !NSScreen.screens.isEmpty && Notifier.ownerCanSee }

    // MARK: - Timing constants & JSON parity

    @Test func timingConstantsMatchMotionValuesJSON() throws {
        let root = Self.motionJSON

        func check(_ actual: Int, _ item: String, _ key: String) throws {
            let section = try #require(root[item] as? [String: Any])
            let durations = try #require(section["durationsMs"] as? [String: Any])
            let expected = try #require(durations[key] as? Int)
            #expect(actual == expected, "\(item).\(key)")
        }

        func curve(_ item: String) throws -> [Double] {
            let section = try #require(root[item] as? [String: Any])
            let raw = try #require(section["curve"] as? [NSNumber])
            return raw.map(\.doubleValue)
        }

        try check(Motion.genieOpenMs, "01", "open")
        try check(Motion.genieCloseMs, "01", "close")
        try check(Motion.pageSlideMs, "02", "either")
        try check(Motion.labTabMs, "03", "travelAndBlend")
        try check(Motion.hoverInMs, "04", "hoverIn")
        try check(Motion.hoverOutMs, "04", "hoverOut")
        try check(Motion.pressMs, "04", "press")
        try check(Motion.releaseMs, "04", "release")
        try check(Motion.toggleTravelMs, "04", "toggleTravel")
        try check(Motion.modeSlideMs, "05", "slide")
        try check(Motion.batteryOpenMs, "06", "opening")
        try check(Motion.batteryLiveMs, "06", "live")
        try check(Motion.limitTravelMs, "07", "travel")
        try check(Motion.glowTransitionMs, "08", "transition")
        try check(Motion.settingsOpenMs, "09", "open")
        try check(Motion.settingsCloseMs, "09", "close")
        try check(Motion.graphEntryMs, "10", "entry")
        try check(Motion.graphHighlightInMs, "10", "highlightIn")
        try check(Motion.graphHighlightOutMs, "10", "highlightOut")

        let genieC = try curve("01")
        #expect(genieC == [Motion.genieCurve.0, Motion.genieCurve.1, Motion.genieCurve.2, Motion.genieCurve.3])
        for item in ["03", "04", "05", "06", "07", "09", "10"] {
            let c = try curve(item)
            #expect(c == [Motion.standardCurve.0, Motion.standardCurve.1, Motion.standardCurve.2, Motion.standardCurve.3])
        }
    }

    @Test func allTwelveGlowTransitionsMatchJSONAtEveryStep() throws {
        let root = Self.motionJSON
        let section = try #require(root["08"] as? [String: Any])
        let frames = try #require(section["frames"] as? [String: [[Any]]])
        #expect(frames.count == 12)

        let poses: [String: Pose] = ["cyan": .holding, "lime": .charging, "orange": .hot, "red": .low]
        for (direction, steps) in frames {
            let parts = direction.components(separatedBy: " to ")
            try #require(parts.count == 2)
            let fromPose = try #require(poses[parts[0]])
            let toPose = try #require(poses[parts[1]])
            let fromGlow = Glow(fromPose)
            let toGlow = Glow(toPose)

            #expect(steps.count == 5)
            for (index, row) in steps.enumerated() {
                let ms = try #require(row[0] as? Int)
                let expectedMain = try #require(row[1] as? String)
                let expectedShade = try #require(row[2] as? String)
                #expect(ms == index * Motion.glowStepMs)
                let actual = Glow.stepped(fromGlow, to: toGlow, step: index)
                #expect(actual.mainRGB.hexString == expectedMain, "\(direction) @ \(ms) ms main")
                #expect(actual.shadeRGB.hexString == expectedShade, "\(direction) @ \(ms) ms shade")
            }
        }
    }

    // MARK: - Pure maths

    @Test func snappingAndCurves() {
        // Ties toward positive infinity.
        #expect(Motion.snap(0) == 0)
        #expect(Motion.snap(0.25) == 0.5)
        #expect(Motion.snap(-0.25) == 0)
        #expect(Motion.snap(-0.75) == -0.5)
        #expect(Motion.snap(113.333) == 113.5)
        #expect(Motion.snap(206.666) == 206.5)

        // Curve endpoints and monotonicity.
        #expect(Motion.ease(0) == 0)
        #expect(Motion.ease(1) == 1)
        #expect(Motion.ease(0.5, curve: Motion.genieCurve) == 0.5)
        var prev = -1.0
        for step in 0...20 {
            let y = Motion.ease(Double(step) / 20)
            #expect(y >= prev)
            prev = y
        }
        #expect(Motion.ease(0.5) > 0.5)
    }

    @Test func selectorBoundsMatchJSON() throws {
        let root = Self.motionJSON
        let section = try #require(root["05"] as? [String: Any])
        let bounds = try #require(section["boundsPt"] as? [String: [NSNumber]])

        for (name, mode) in [("AUTO", Mode.auto), ("MANUAL", .manual), ("OFF", .off)] {
            let expected = try #require(bounds[name]).map { CGFloat($0.doubleValue) }
            let actual = Motion.modeBounds(mode)
            #expect(actual.left == expected[0])
            #expect(actual.right == expected[1])
        }

        // Lab tabs (Phase 1 two tabs and Phase 2 three tabs).
        let leftTab = Motion.tabBounds(index: 0, count: 2, width: 284)
        let rightTab = Motion.tabBounds(index: 1, count: 2, width: 284)
        #expect(18 + leftTab.left == 18 && 18 + leftTab.right == 160)
        #expect(18 + rightTab.left == 160 && 18 + rightTab.right == 302)

        let threeEdges = Motion.tabEdges(count: 3, width: 284)
        #expect(threeEdges.map { 18 + $0 } == [18, 112.5, 207.5, 302])
        #expect(Motion.labTabPanelEdges == [18, 112.5, 207.5, 302])
        // Interpolated indicator passes cleanly through the middle tab edges at index 1.
        let at0 = Motion.tabIndicatorBounds(fractionalIndex: 0, edges: Motion.labTabPanelEdges)
        let at1 = Motion.tabIndicatorBounds(fractionalIndex: 1, edges: Motion.labTabPanelEdges)
        let at2 = Motion.tabIndicatorBounds(fractionalIndex: 2, edges: Motion.labTabPanelEdges)
        let atHalf = Motion.tabIndicatorBounds(fractionalIndex: 0.5, edges: Motion.labTabPanelEdges)
        #expect(at0 == (18, 112.5))
        #expect(at1 == (112.5, 207.5))
        #expect(at2 == (207.5, 302))
        #expect(atHalf == (65.5, 160))
    }

    @Test func phase2TimingConstantsAndMathsMatchMotionValuesJSON() throws {
        let root = Self.phase2MotionJSON

        func check(_ actual: Int, _ item: String, _ key: String) throws {
            let section = try #require(root[item] as? [String: Any])
            let durations = try #require(section["durationsMs"] as? [String: Any])
            let expected = try #require(durations[key] as? Int)
            #expect(actual == expected, "Phase 2 \(item).\(key)")
        }

        func curve(_ item: String) throws -> [Double] {
            let section = try #require(root[item] as? [String: Any])
            let raw = try #require(section["curve"] as? [NSNumber])
            return raw.map(\.doubleValue)
        }

        try check(Motion.labTabMs, "01", "slide")
        try check(Motion.labTabMs, "01", "blend")
        try check(Motion.findingsPageMs, "02", "travel")
        try check(Motion.findingsPageMs, "02", "blend")
        try check(Motion.progressFillMs, "03", "fill")
        try check(Motion.bannerEnterMs, "04", "enter")
        try check(Motion.bannerHoldMs, "04", "hold")
        try check(Motion.bannerExitMs, "04", "exit")

        for item in ["01", "02", "04"] {
            let c = try curve(item)
            #expect(c == [Motion.standardCurve.0, Motion.standardCurve.1, Motion.standardCurve.2, Motion.standardCurve.3])
        }

        // Findings page slide endpoints and midpoint.
        let p0 = Motion.findingsPageSlide(progress: 0)
        let pHalf = Motion.findingsPageSlide(progress: 0.5)
        let p1 = Motion.findingsPageSlide(progress: 1)
        #expect(p0.routineX == 0 && p0.routineOpacity == 1 && p0.habitsX == 16 && p0.habitsOpacity == 0)
        #expect(pHalf.routineX == -8 && pHalf.routineOpacity == 0.5 && pHalf.habitsX == 8 && pHalf.habitsOpacity == 0.5)
        #expect(p1.routineX == -16 && p1.routineOpacity == 0 && p1.habitsX == 0 && p1.habitsOpacity == 1)

        // Discrete progress reveal: 6 earned switches at 40/80/120/160/200/240 ms; 4 earned at 60/120/180/240 ms.
        #expect(Motion.progressLitBlocks(earned: 0, elapsedMs: 120) == 0)
        #expect(Motion.progressLitBlocks(earned: 6, elapsedMs: 0) == 0)
        #expect(Motion.progressLitBlocks(earned: 6, elapsedMs: 39) == 0)
        #expect(Motion.progressLitBlocks(earned: 6, elapsedMs: 40) == 1)
        #expect(Motion.progressLitBlocks(earned: 6, elapsedMs: 60) == 1)
        #expect(Motion.progressLitBlocks(earned: 6, elapsedMs: 120) == 3)
        #expect(Motion.progressLitBlocks(earned: 6, elapsedMs: 180) == 4)
        #expect(Motion.progressLitBlocks(earned: 6, elapsedMs: 240) == 6)
        #expect(Motion.progressLitBlocks(earned: 4, elapsedMs: 0) == 0)
        #expect(Motion.progressLitBlocks(earned: 4, elapsedMs: 60) == 1)
        #expect(Motion.progressLitBlocks(earned: 4, elapsedMs: 120) == 2)
        #expect(Motion.progressLitBlocks(earned: 4, elapsedMs: 180) == 3)
        #expect(Motion.progressLitBlocks(earned: 4, elapsedMs: 240) == 4)

        // Banner transform endpoints.
        let b0 = Motion.bannerTransform(progress: 0)
        let bHalf = Motion.bannerTransform(progress: 0.5)
        let b1 = Motion.bannerTransform(progress: 1)
        #expect(b0.offsetY == 8 && b0.opacity == 0)
        #expect(bHalf.offsetY == 4 && bHalf.opacity == 0.5)
        #expect(b1.offsetY == 0 && b1.opacity == 1)
    }

    @Test func meterFillAndMarkerMaths() {
        #expect(Motion.meterFillWidth(percent: nil) == 0)
        #expect(Motion.meterFillWidth(percent: 0) == 0)
        #expect(Motion.meterFillWidth(percent: 62) == 173.5)
        #expect(Motion.meterFillWidth(percent: 80) == 224)
        #expect(Motion.meterFillWidth(percent: 100) == 280)
        #expect(Motion.meterFillWidth(percent: 120) == 280)
        #expect(Motion.meterFillWidth(percent: -5) == 0)

        #expect(Motion.limitPanelX(10) == 48)
        #expect(Motion.limitPanelX(25) == 90)
        #expect(Motion.limitPanelX(50) == 160)
        #expect(Motion.limitPanelX(75) == 230)
        #expect(Motion.limitPanelX(80) == 244)
        #expect(Motion.limitPanelX(85) == 258)
        #expect(Motion.limitPanelX(90) == 272)
        #expect(Motion.limitPanelX(95) == 286)
        #expect(Motion.limitPanelX(100) == 300)
        #expect(Motion.limitPanelX(nil) == 300)

        // 20 segments span 0...280 with 2 pt gaps.
        let first = Motion.meterSegment(index: 0)
        let last = Motion.meterSegment(index: 19)
        #expect(first.left == 0)
        #expect(last.right == 280)
        for i in 0..<19 {
            let a = Motion.meterSegment(index: i)
            let b = Motion.meterSegment(index: i + 1)
            #expect(b.left - a.right == 2)
        }
    }

    @Test func pageSlideKeyframesMatchJSON() throws {
        let root = Self.motionJSON
        let section = try #require(root["02"] as? [String: Any])
        let forward = try #require(section["forward"] as? [[NSNumber]])
        let back = try #require(section["back"] as? [[NSNumber]])

        for row in forward {
            let ms = row[0].doubleValue
            let slide = Motion.pageSlide(progress: ms / Double(Motion.pageSlideMs))
            #expect(slide.mainX == CGFloat(row[1].doubleValue))
            #expect(abs(slide.mainOpacity - row[2].doubleValue) < 0.0001)
            #expect(slide.nerdsX == CGFloat(row[3].doubleValue))
            #expect(abs(slide.nerdsOpacity - row[4].doubleValue) < 0.0001)
        }
        for row in back {
            let ms = row[0].doubleValue
            let slide = Motion.pageSlide(progress: 1 - ms / Double(Motion.pageSlideMs))
            #expect(slide.nerdsX == CGFloat(row[1].doubleValue))
            #expect(abs(slide.nerdsOpacity - row[2].doubleValue) < 0.0001)
            #expect(slide.mainX == CGFloat(row[3].doubleValue))
            #expect(abs(slide.mainOpacity - row[4].doubleValue) < 0.0001)
        }
    }

    @Test func barChartMaths() {
        #expect(Motion.barHeight(value: nil) == nil)
        #expect(Motion.barHeight(value: 0) == 2)
        #expect(Motion.barHeight(value: 1) == 2)
        #expect(Motion.barHeight(value: 50) == 27.5)
        #expect(Motion.barHeight(value: 100) == 55)
        #expect(Motion.barHeight(value: 150) == 55)

        // Daily (28), weekday (7), hourly (24).
        #expect(Motion.barWidth(count: 28) == 8)
        #expect(Motion.barWidth(count: 7) == 26)
        #expect(Motion.barWidth(count: 24) == 9.5)

        #expect(Motion.slotIndex(localX: -5, count: 28) == 0)
        #expect(Motion.slotIndex(localX: 0, count: 28) == 0)
        #expect(Motion.slotIndex(localX: 95, count: 28) == 9)
        #expect(Motion.slotIndex(localX: 280, count: 28) == 27)
    }

    @Test func genieEndpointsAndReversalMaths() {
        let shape = Genie(icon: 148...172, panel: 0...320, gap: 4, height: 516)
        let containerHeight: CGFloat = 520

        // Hidden at progress == 0.
        for i in 0..<258 {
            #expect(shape.stripFrame(index: i, stripHeight: 2, containerHeight: containerHeight, progress: 0) == nil)
        }
        // Exact 320 x 516 landing at progress == 1.
        for i in 0..<258 {
            let rect = shape.stripFrame(index: i, stripHeight: 2, containerHeight: containerHeight, progress: 1)
            #expect(rect == CGRect(x: 0, y: 516 - CGFloat(i + 1) * 2, width: 320, height: 2))
        }
        // Reversal remaining duration matches distance * direction duration.
        #expect(abs(Genie.remainingDuration(progress: 0, opening: true) - 0.26) < 0.0001)
        #expect(abs(Genie.remainingDuration(progress: 1, opening: false) - 0.20) < 0.0001)
        #expect(abs(Genie.remainingDuration(progress: 0.5, opening: true) - 0.13) < 0.0001)
        #expect(abs(Genie.remainingDuration(progress: 0.5, opening: false) - 0.10) < 0.0001)
        #expect(abs(Genie.remainingDuration(progress: 0.25, opening: false) - 0.05) < 0.0001)
    }

    @Test func progressTrackResolvesWhenSettled() {
        let start = Date(timeIntervalSinceReferenceDate: 1000)
        let track = Motion.Track(from: 0, to: 1, startedAt: start, duration: 0.2, linear: true)
        #expect(track.value(at: start) == 0)
        #expect(abs(track.value(at: start.addingTimeInterval(0.1)) - 0.5) < 0.0001)
        #expect(track.value(at: start.addingTimeInterval(0.2)) == 1)
        #expect(track.value(at: start.addingTimeInterval(10)) == 1)
    }

    @Test func noIdleTimersOrRepeatingAnimationsInUI() throws {
        let uiFolder = Self.repoRoot.appending(path: "Sources/PixelCap/UI")
        let files = try FileManager.default.contentsOfDirectory(at: uiFolder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
        #expect(!files.isEmpty)
        for file in files {
            let source = try String(contentsOf: file, encoding: .utf8)
            #expect(!source.contains("repeatForever"), "\(file.lastPathComponent) must not use repeatForever")
            #expect(!source.contains("TimelineView"), "\(file.lastPathComponent) must not use TimelineView")
            #expect(!source.contains("Timer("), "\(file.lastPathComponent) must not create Timer")
            #expect(!source.contains("Timer.scheduledTimer"), "\(file.lastPathComponent) must not schedule Timer")
        }
    }
}

/// Live-window motion tests run serialized with AppTests's live-window tests so
/// AppKit windows in the same test process don't steal key-window focus from each other.
extension AppTests {
    private static var motionDisplayAwake: Bool { !NSScreen.screens.isEmpty && Notifier.ownerCanSee }

    /// Counts pixels close to `target` in `rect` (panel top-left pt coordinates).
    private func matchingPixels(in image: CGImage, rect: CGRect, target: Motion.RGB, tolerance: Int = 18) -> Int {
        let width = image.width
        let height = image.height
        let scaleX = CGFloat(width) / 320
        let scaleY = CGFloat(height) / 516
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let ctx = CGContext(
            data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

        let x0 = max(0, Int(floor(rect.minX * scaleX)))
        let x1 = min(width, Int(ceil(rect.maxX * scaleX)))
        let y0 = max(0, Int(floor(rect.minY * scaleY)))
        let y1 = min(height, Int(ceil(rect.maxY * scaleY)))
        var count = 0
        for y in y0..<y1 {
            for x in x0..<x1 {
                let offset = (y * width + x) * 4
                let dr = abs(Int(pixels[offset]) - Int(target.r))
                let dg = abs(Int(pixels[offset + 1]) - Int(target.g))
                let db = abs(Int(pixels[offset + 2]) - Int(target.b))
                if dr <= tolerance && dg <= tolerance && db <= tolerance { count += 1 }
            }
        }
        return count
    }

    private func sampleMotionState(percent: Int = 80, status: StatusLabel = .holding, mode: Mode = .auto, limit: Int? = 80) -> PanelState {
        let insight = LimitPlanner.explain(history: UsageHistory(), now: .now, calendar: .current)
        let charts = UsageCharts(history: UsageHistory(), now: .now, calendar: .current)
        return PanelState(
            battery: BatteryInfo(percent: percent, onAC: status != .onBattery, isCharging: status == .charging),
            status: status, health: 89, cycles: 340, temperature: 31.5,
            mode: mode, limit: limit, reason: "80% IS ENOUGH TODAY",
            toppingUp: false, launchAtLogin: true, sceneTime: SceneTime(.afternoon),
            insight: insight, charts: charts
        )
    }

    @Test(.enabled(if: motionDisplayAwake)) @MainActor func openingPictureHasEmptyMeterAndSettlesToRealCharge() async throws {
        let panel = PanelWindow(rootView: PanelView(state: sampleMotionState(percent: 80, status: .holding, mode: .auto, limit: 80)))
        let visible = try #require(NSScreen.screens.first).visibleFrame
        let icon = NSRect(x: visible.midX, y: visible.maxY, width: 22, height: 22)
        defer { panel.hide(animated: false) }

        let cyan = Glow(.holding).mainRGB
        let fillRect = CGRect(x: 20, y: 278, width: 220, height: 18)
        let beyondCapRect = CGRect(x: 250, y: 278, width: 50, height: 18)
        let markerRect = CGRect(x: 242, y: 273, width: 4, height: 28)
        let numberRect = CGRect(x: 20, y: 205, width: 120, height: 60)

        panel.show(below: icon, visible: visible, animated: true)
        let openingCapture = try #require(panel.genie?.picture)
        // Opening picture: empty meter, but white limit marker and charge number are visible.
        #expect(matchingPixels(in: openingCapture, rect: fillRect, target: cyan) == 0)
        #expect(matchingPixels(in: openingCapture, rect: markerRect, target: Theme.textRGB) > 20)
        #expect(matchingPixels(in: openingCapture, rect: numberRect, target: Theme.textRGB) > 50)

        // Wait for Genie (260 ms) to finish.
        for _ in 0..<80 where panel.genie != nil { try await Task.sleep(for: .milliseconds(20)) }
        let genieGone = panel.genie == nil
        #expect(genieGone && panel.isVisible)

        // Wait for opening fill (240 ms) to settle.
        try await Task.sleep(for: .milliseconds(380))
        let settledCapture = try #require(panel.picture())
        #expect(matchingPixels(in: settledCapture, rect: fillRect, target: cyan) > 500)
        #expect(matchingPixels(in: settledCapture, rect: beyondCapRect, target: cyan) == 0)

        // Closing captures the visible full meter; reopening mid-close preserves it without clearing.
        panel.hide(animated: true)
        let closingCapture = try #require(panel.genie?.picture)
        #expect(matchingPixels(in: closingCapture, rect: fillRect, target: cyan) > 500)
        panel.show(below: icon, visible: visible, animated: true)
        for _ in 0..<80 where panel.genie != nil { try await Task.sleep(for: .milliseconds(20)) }
        try await Task.sleep(for: .milliseconds(100))
        let reopenedCapture = try #require(panel.picture())
        #expect(matchingPixels(in: reopenedCapture, rect: fillRect, target: cyan) > 500)
    }

    /// The battery is read again as the panel opens, so it can change right then.
    @Test(.enabled(if: motionDisplayAwake)) @MainActor func openingPictureIsUpToDate() async throws {
        final class Box: ObservableObject {
            @Published var state: PanelState
            init(_ state: PanelState) { self.state = state }
        }
        struct DrivenPanel: View {
            @ObservedObject var box: Box
            var body: some View { PanelView(state: box.state) }
        }
        let box = Box(sampleMotionState(percent: 80, status: .holding, mode: .manual, limit: 80))
        let panel = PanelWindow(rootView: DrivenPanel(box: box))
        let visible = try #require(NSScreen.screens.first).visibleFrame
        let icon = NSRect(x: visible.midX, y: visible.maxY, width: 22, height: 22)
        defer { panel.hide(animated: false) }
        panel.show(below: icon, visible: visible, animated: false)
        try await Task.sleep(for: .milliseconds(100))
        panel.hide(animated: false)
        try await Task.sleep(for: .milliseconds(100))

        box.state = sampleMotionState(percent: 60, status: .charging, mode: .auto, limit: 95)
        panel.show(below: icon, visible: visible, animated: true)
        let picture = try #require(panel.genie?.picture)
        let button = CGRect(x: 30, y: 450, width: 260, height: 6)
        #expect(matchingPixels(in: picture, rect: button, target: Glow(.charging).mainRGB) > 500)
        #expect(matchingPixels(in: picture, rect: button, target: Glow(.holding).mainRGB) == 0)
        let marker = { (limit: Int) in CGRect(x: Motion.limitPanelX(limit) - 2, y: 273, width: 4, height: 28) }
        #expect(matchingPixels(in: picture, rect: marker(95), target: Theme.textRGB) > 50)
        #expect(matchingPixels(in: picture, rect: marker(80), target: Theme.textRGB) == 0)
        // AUTO's cell is tinted and MANUAL's isn't.
        let underline = { (mode: Mode) in CGRect(x: Motion.modeBounds(mode).left + 2, y: 425, width: 80, height: 1) }
        #expect(matchingPixels(in: picture, rect: underline(.auto), target: Glow(.charging).mainRGB) > 50)
        #expect(matchingPixels(in: picture, rect: underline(.manual), target: Glow(.charging).mainRGB) == 0)
    }

    @Test(.enabled(if: motionDisplayAwake)) @MainActor func cancelledOpeningNeverStartsFillAndStopsGenie() async throws {
        let panel = PanelWindow(rootView: PanelView(state: sampleMotionState()))
        let visible = try #require(NSScreen.screens.first).visibleFrame
        let icon = NSRect(x: visible.midX, y: visible.maxY, width: 22, height: 22)

        panel.show(below: icon, visible: visible, animated: true)
        let activeGenie = try #require(panel.genie)
        #expect(activeGenie.isRunning)
        try await Task.sleep(for: .milliseconds(60))
        panel.hide(animated: true)
        for _ in 0..<80 where panel.genie != nil { try await Task.sleep(for: .milliseconds(20)) }
        let settled = panel.genie == nil
        #expect(settled && !panel.isOpen && !panel.isVisible)
        #expect(!activeGenie.isRunning)
        #expect(panel.session.meterPhase == .settled)
    }

    @Test(.enabled(if: motionDisplayAwake)) @MainActor func reduceMotionShowsFullMeterImmediatelyWithoutGenie() async throws {
        let panel = PanelWindow(rootView: PanelView(state: sampleMotionState(percent: 80, status: .holding, mode: .auto, limit: 80)))
        let visible = try #require(NSScreen.screens.first).visibleFrame
        let icon = NSRect(x: visible.midX, y: visible.maxY, width: 22, height: 22)
        defer { panel.hide(animated: false) }

        panel.show(below: icon, visible: visible, animated: false)
        let noGenie = panel.genie == nil
        #expect(noGenie && panel.isVisible && panel.isOpen)
        let firstFrame = try #require(panel.picture())
        let cyan = Glow(.holding).mainRGB
        let fillRect = CGRect(x: 20, y: 278, width: 220, height: 18)
        #expect(matchingPixels(in: firstFrame, rect: fillRect, target: cyan) > 500)
    }

    @Test(.enabled(if: motionDisplayAwake)) @MainActor func clicksWorkDuringTransitionsFireOnceAndResetOnClose() async throws {
        final class Box: ObservableObject {
            @Published var state: PanelState
            init(_ state: PanelState) { self.state = state }
        }
        struct DrivenPanel: View {
            @ObservedObject var box: Box
            var actions: PanelActions
            var body: some View { PanelView(state: box.state, actions: actions) }
        }

        let box = Box(sampleMotionState(percent: 80, status: .holding, mode: .auto, limit: 80))
        var log: [String] = []
        let actions = PanelActions(
            select: { mode in
                log.append(mode.rawValue)
                box.state.mode = mode
                box.state.limit = mode == .off ? nil : 80
            },
            login: {
                log.append("login")
                box.state.launchAtLogin.toggle()
            }
        )
        let panel = PanelWindow(rootView: DrivenPanel(box: box, actions: actions))
        let visible = NSRect(x: 0, y: 0, width: 1440, height: 900)
        let icon = NSRect(x: 600, y: 876, width: 20, height: 24)
        panel.show(below: icon, visible: visible, animated: false)
        defer { panel.hide(animated: false) }

        func click(_ x: CGFloat, _ yFromTop: CGFloat, delayMs: Int = 25) async throws {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let event = try #require(NSEvent.mouseEvent(
                    with: type, location: NSPoint(x: x, y: 516 - yFromTop), modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                    context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
                panel.sendEvent(event)
                try await Task.sleep(for: .milliseconds(delayMs))
            }
        }

        try await Task.sleep(for: .milliseconds(150))

        // Quick mode switches during 150 ms selector slide fire once each and end on MANUAL.
        try await click(254, 409)  // OFF
        try await click(160, 409)  // MANUAL
        try await click(66, 409)   // AUTO
        try await click(160, 409)  // MANUAL
        #expect(log == ["off", "manual", "auto", "manual"])
        #expect(box.state.mode == .manual)
        log = []

        // Click a menu item immediately while the 140 ms settings reveal is still opening.
        try await click(284, 22, delayMs: 15)  // open menu
        try await click(200, 68, delayMs: 20)  // launch at login during reveal
        #expect(log == ["login"])
        log = []

        // Navigate to For the Nerds and immediately hit Back at destination x = 12 during the 200 ms slide.
        try await click(200, 132, delayMs: 25)  // FOR THE NERDS (menu removed at 0 ms, slide begins)
        try await click(66, 409, delayMs: 25)   // should NOT hit AUTO (we are on Nerds)
        #expect(log.isEmpty, "after entering Nerds, AUTO should not fire")
        try await click(12, 19, delayMs: 40)    // Back button at left destination edge (x = 12) during slide
        try await Task.sleep(for: .milliseconds(250))
        // Back on Main (and menu was NOT restored): clicking AUTO works immediately.
        try await click(66, 409)
        #expect(log == ["auto"])
        log = []

        // Closing the panel animated resets both menu and Nerds page.
        try await click(284, 22, delayMs: 20)
        try await click(200, 132, delayMs: 20)  // FOR THE NERDS
        try await Task.sleep(for: .milliseconds(250))
        panel.hide(animated: true)
        for _ in 0..<80 where panel.genie != nil { try await Task.sleep(for: .milliseconds(20)) }
        panel.show(below: icon, visible: visible, animated: false)
        try await Task.sleep(for: .milliseconds(150))
        try await click(160, 409)  // MANUAL on Main page
        #expect(log == ["manual"])
    }
}
