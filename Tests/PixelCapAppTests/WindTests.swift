import AppKit
import PixelCapCore
import SwiftUI
import Testing
@testable import PixelCap

@Suite struct WindTests {
    private static var repoRoot: URL {
        URL(filePath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private static var resourcesArt: URL {
        repoRoot.appending(path: "Resources/Art")
    }

    private static var designPhase5: URL {
        repoRoot.appending(path: "Design/Phase5")
    }

    private static var windJSON: [String: Any] {
        let data = try! Data(contentsOf: designPhase5.appending(path: "wind-values.json"))
        return try! JSONSerialization.jsonObject(with: data) as! [String: Any]
    }

    @Test func windValuesMatchJSON() throws {
        let root = Self.windJSON
        #expect((root["ticksPerSecond"] as? Int) == SceneWind.ticksPerSecond)
        #expect((root["cloudPxPerTick"] as? Int) == SceneWind.cloudPxPerTick)
        #expect((root["cloudLoopPx"] as? Int) == SceneWind.cloudLoopPx)
        #expect((root["direction"] as? String) == SceneWind.direction)

        for pose in Pose.allCases {
            let entry = try #require(root[pose.rawValue] as? [String: Any], "missing \(pose.rawValue)")
            let spec = SceneWind.capeSpec(for: pose)
            #expect((entry["framesCount"] as? Int) == spec.framesCount, "\(pose) framesCount")
            #expect((entry["ticksPerFrame"] as? Int) == spec.ticksPerFrame, "\(pose) ticksPerFrame")
            let box = try #require(entry["capeBox"] as? [Int], "\(pose) capeBox")
            #expect(box == [
                Int(spec.capeBox.origin.x),
                Int(spec.capeBox.origin.y),
                Int(spec.capeBox.size.width),
                Int(spec.capeBox.size.height),
            ], "\(pose) capeBox")
        }

        let lab = try #require(root["lab"] as? [String: Any])
        #expect((lab["cloudPxPerTick"] as? Int) == SceneWind.labCloudPxPerTick)
        let labChecks: [(String, SceneWind.LabTrack)] = [
            ("cape", SceneWind.labCape),
            ("bubbles", SceneWind.labBubbles),
            ("wave", SceneWind.labWave),
        ]
        for (key, track) in labChecks {
            let entry = try #require(lab[key] as? [String: Any], "missing lab.\(key)")
            let rect = try #require(entry["rect"] as? [Int], "missing lab.\(key).rect")
            #expect(rect == [
                Int(track.rectPx.origin.x),
                Int(track.rectPx.origin.y),
                Int(track.rectPx.size.width),
                Int(track.rectPx.size.height),
            ], "lab.\(key).rect")
            #expect((entry["framesCount"] as? Int) == track.framesCount, "lab.\(key).framesCount")
            #expect((entry["ticksPerFrame"] as? Int) == track.ticksPerFrame, "lab.\(key).ticksPerFrame")
        }
    }

    @Test @MainActor func shippedArtIsByteIdenticalToDesignPhase5AndOldFlatScenesRemoved() throws {
        Art.folder = Self.resourcesArt
        let designArt = Self.designPhase5.appending(path: "art")
        let fm = FileManager.default
        let designFiles = try fm.contentsOfDirectory(at: designArt, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "png" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        #expect(designFiles.count == 57)

        for file in designFiles {
            let name = file.deletingPathExtension().lastPathComponent
            #expect(Art.names.contains(name), "Art.names missing \(name)")
            let shippedURL = Self.resourcesArt.appending(path: file.lastPathComponent)
            #expect(fm.fileExists(atPath: shippedURL.path), "missing shipped \(file.lastPathComponent)")
            let designData = try Data(contentsOf: file)
            let shippedData = try Data(contentsOf: shippedURL)
            #expect(shippedData == designData, "\(file.lastPathComponent) must be byte-identical to Design/Phase5/art")
        }

        // Replaced flat backdrops must not remain in Resources/Art; scene-lab.png moved to Design/Phase5/reference/.
        for removed in ["scene-morning.png", "scene-afternoon.png", "scene-evening.png", "scene-night.png", "scene-lab.png"] {
            #expect(!fm.fileExists(atPath: Self.resourcesArt.appending(path: removed).path), "\(removed) should be removed from Resources/Art")
        }
        let refLab = Self.designPhase5.appending(path: "reference/scene-lab.png")
        #expect(fm.fileExists(atPath: refLab.path), "scene-lab.png must be in Design/Phase5/reference/")
        #expect(Art.names.count == 61)
    }

    @Test func offsetsFramesAndActivePageRules() {
        // Rooftop cloud offsets at 0, 1, 319, 320, and very large ticks.
        #expect(SceneWind.cloudOffsetPx(tick: 0) == 0)
        #expect(SceneWind.cloudOffsetPx(tick: 1) == 4)
        #expect(SceneWind.cloudOffsetPx(tick: 319) == 1276)
        #expect(SceneWind.cloudOffsetPx(tick: 320) == 0)
        #expect(SceneWind.cloudOffsetPx(tick: 1_000_000_000) == (1_000_000_000 % 320) * 4)
        #expect(SceneWind.cloudOffsetPx(tick: Int.max) == (Int.max % 320) * 4)

        // Whole device pixels on both 1x and 2x screens.
        for scale in [CGFloat(1), CGFloat(2)] {
            for tick in [0, 1, 80, 160, 240, 319, 320, Int.max] {
                let rooftopPt = SceneWind.cloudOffsetPt(tick: tick, scale: scale)
                #expect((rooftopPt * scale).rounded() == rooftopPt * scale)
                let labPt = SceneWind.cloudOffsetPt(tick: tick, pxPerTick: SceneWind.labCloudPxPerTick, scale: scale)
                #expect((labPt * scale).rounded() == labPt * scale)
            }
        }

        // Lab cloud offsets at 0, 1, 319, 320, 639, 640, and Int.max.
        #expect(SceneWind.cloudOffsetPx(tick: 0, pxPerTick: SceneWind.labCloudPxPerTick) == 0)
        #expect(SceneWind.cloudOffsetPx(tick: 1, pxPerTick: SceneWind.labCloudPxPerTick) == 2)
        #expect(SceneWind.cloudOffsetPx(tick: 319, pxPerTick: SceneWind.labCloudPxPerTick) == 638)
        #expect(SceneWind.cloudOffsetPx(tick: 320, pxPerTick: SceneWind.labCloudPxPerTick) == 640)
        #expect(SceneWind.cloudOffsetPx(tick: 639, pxPerTick: SceneWind.labCloudPxPerTick) == 1278)
        #expect(SceneWind.cloudOffsetPx(tick: 640, pxPerTick: SceneWind.labCloudPxPerTick) == 0)
        #expect(SceneWind.cloudOffsetPx(tick: Int.max, pxPerTick: SceneWind.labCloudPxPerTick) == (Int.max % 640) * 2)

        // Cape frames at 0, 1, 319, 320, and Int.max for every pose.
        #expect(SceneWind.capeFrame(tick: 0, pose: .holding) == 0)
        #expect(SceneWind.capeFrame(tick: 1, pose: .holding) == 0)
        #expect(SceneWind.capeFrame(tick: 2, pose: .holding) == 1)
        #expect(SceneWind.capeFrame(tick: 319, pose: .holding) == 3)
        #expect(SceneWind.capeFrame(tick: 320, pose: .holding) == 4)
        #expect(SceneWind.capeFrame(tick: Int.max, pose: .holding) == (Int.max / 2) % 6)

        #expect(SceneWind.capeFrame(tick: 0, pose: .charging) == 0)
        #expect(SceneWind.capeFrame(tick: 1, pose: .charging) == 1)
        #expect(SceneWind.capeFrame(tick: 319, pose: .charging) == 1)
        #expect(SceneWind.capeFrame(tick: 320, pose: .charging) == 2)
        #expect(SceneWind.capeFrame(tick: Int.max, pose: .charging) == Int.max % 6)

        #expect(SceneWind.capeFrame(tick: 0, pose: .low) == 0)
        #expect(SceneWind.capeFrame(tick: 1, pose: .low) == 0)
        #expect(SceneWind.capeFrame(tick: 3, pose: .low) == 1)
        #expect(SceneWind.capeFrame(tick: 319, pose: .low) == 4)
        #expect(SceneWind.capeFrame(tick: 320, pose: .low) == 4)
        #expect(SceneWind.capeFrame(tick: Int.max, pose: .low) == (Int.max / 3) % 6)

        #expect(SceneWind.capeFrame(tick: 0, pose: .hot) == 0)
        #expect(SceneWind.capeFrame(tick: 1, pose: .hot) == 0)
        #expect(SceneWind.capeFrame(tick: 319, pose: .hot) == 3)
        #expect(SceneWind.capeFrame(tick: 320, pose: .hot) == 4)
        #expect(SceneWind.capeFrame(tick: Int.max, pose: .hot) == (Int.max / 2) % 6)

        // Lab track frames.
        #expect(SceneWind.labFrame(tick: 0, track: SceneWind.labCape) == 0)
        #expect(SceneWind.labFrame(tick: 1, track: SceneWind.labCape) == 0)
        #expect(SceneWind.labFrame(tick: 319, track: SceneWind.labCape) == 3)
        #expect(SceneWind.labFrame(tick: 320, track: SceneWind.labCape) == 4)
        #expect(SceneWind.labFrame(tick: 0, track: SceneWind.labBubbles) == 0)
        #expect(SceneWind.labFrame(tick: 15, track: SceneWind.labBubbles) == 7)
        #expect(SceneWind.labFrame(tick: 16, track: SceneWind.labBubbles) == 0)
        #expect(SceneWind.labFrame(tick: 0, track: SceneWind.labWave) == 0)
        #expect(SceneWind.labFrame(tick: 1, track: SceneWind.labWave) == 1)
        #expect(SceneWind.labFrame(tick: 7, track: SceneWind.labWave) == 7)
        #expect(SceneWind.labFrame(tick: 8, track: SceneWind.labWave) == 0)

        // Active page rules.
        #expect(SceneWind.activePage(panelOpen: true, panelLanded: true, capturingOpen: false, windowVisible: true, reduceMotion: false, lowPowerMode: false, nerdsOpen: false, isPageSliding: false, hasNerds: true) == .rooftop)
        #expect(SceneWind.activePage(panelOpen: true, panelLanded: true, capturingOpen: false, windowVisible: true, reduceMotion: false, lowPowerMode: false, nerdsOpen: true, isPageSliding: false, hasNerds: true) == .lab)
        #expect(SceneWind.activePage(panelOpen: true, panelLanded: true, capturingOpen: false, windowVisible: true, reduceMotion: false, lowPowerMode: false, nerdsOpen: true, isPageSliding: false, hasNerds: false) == .rooftop)
        #expect(SceneWind.activePage(panelOpen: false, panelLanded: true, capturingOpen: false, windowVisible: true, reduceMotion: false, lowPowerMode: false, nerdsOpen: false, isPageSliding: false, hasNerds: true) == nil)
        #expect(SceneWind.activePage(panelOpen: true, panelLanded: false, capturingOpen: false, windowVisible: true, reduceMotion: false, lowPowerMode: false, nerdsOpen: false, isPageSliding: false, hasNerds: true) == nil)
        #expect(SceneWind.activePage(panelOpen: true, panelLanded: true, capturingOpen: true, windowVisible: true, reduceMotion: false, lowPowerMode: false, nerdsOpen: false, isPageSliding: false, hasNerds: true) == nil)
        #expect(SceneWind.activePage(panelOpen: true, panelLanded: true, capturingOpen: false, windowVisible: false, reduceMotion: false, lowPowerMode: false, nerdsOpen: false, isPageSliding: false, hasNerds: true) == nil)
        #expect(SceneWind.activePage(panelOpen: true, panelLanded: true, capturingOpen: false, windowVisible: true, reduceMotion: true, lowPowerMode: false, nerdsOpen: false, isPageSliding: false, hasNerds: true) == nil)
        #expect(SceneWind.activePage(panelOpen: true, panelLanded: true, capturingOpen: false, windowVisible: true, reduceMotion: false, lowPowerMode: true, nerdsOpen: false, isPageSliding: false, hasNerds: true) == nil)
        #expect(SceneWind.activePage(panelOpen: true, panelLanded: true, capturingOpen: false, windowVisible: true, reduceMotion: false, lowPowerMode: false, nerdsOpen: false, isPageSliding: true, hasNerds: true) == nil)
        #expect(SceneWind.activePage(panelOpen: true, panelLanded: true, capturingOpen: false, windowVisible: true, reduceMotion: false, lowPowerMode: false, nerdsOpen: true, isPageSliding: true, hasNerds: true) == nil)
    }

    @Test func sceneWindHasNoViewsCanvasOrForbiddenTimers() throws {
        let source = try String(
            contentsOf: Self.repoRoot.appending(path: "Sources/PixelCap/UI/SceneWind.swift"),
            encoding: .utf8
        )
        #expect(!source.contains(": View"))
        #expect(!source.contains("Canvas("))
        #expect(!source.contains("CADisplayLink"))
    }

    /// Reads unpremultiplied 8-bit sRGB RGBA bytes directly from a PNG file.
    private static func pngRGBA(_ url: URL) throws -> (width: Int, height: Int, bytes: [UInt8]) {
        let data = try Data(contentsOf: url)
        let rep = try #require(NSBitmapImageRep(data: data), "failed to decode \(url.lastPathComponent)")
        let width = rep.pixelsWide
        let height = rep.pixelsHigh
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let cgImage = try #require(rep.cgImage)
        let ctx = try #require(CGContext(
            data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        // For exact alpha+RGB inspection when images aren't premultiplied, also read raw pixels if needed.
        return (width, height, bytes)
    }

    /// Reads exact raw (non-premultiplied) RGBA samples directly via NSBitmapImageRep.getPixel.
    private static func rawPNGPixels(_ url: URL) throws -> (width: Int, height: Int, rgba: [UInt8]) {
        let data = try Data(contentsOf: url)
        let rep = try #require(NSBitmapImageRep(data: data), "failed to decode \(url.lastPathComponent)")
        let width = rep.pixelsWide
        let height = rep.pixelsHigh
        let spp = rep.samplesPerPixel
        let bpr = rep.bytesPerRow
        let ptr = try #require(rep.bitmapData)
        var out = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let src = y * bpr + x * spp
                let dst = (y * width + x) * 4
                out[dst] = ptr[src]
                out[dst + 1] = ptr[src + 1]
                out[dst + 2] = ptr[src + 2]
                out[dst + 3] = spp >= 4 ? ptr[src + 3] : 255
            }
        }
        return (width, height, out)
    }

    private static func isWithinTwoPxOfCloudEdge(x: Int, y: Int, clouds: (width: Int, height: Int, rgba: [UInt8])) -> Bool {
        let centerAlpha = clouds.rgba[(y * clouds.width + x) * 4 + 3]
        for dy in -2...2 {
            let ny = y + dy
            guard ny >= 0 && ny < clouds.height else { continue }
            for dx in -2...2 {
                if dx * dx + dy * dy > 4 { continue }
                let nx = x + dx
                guard nx >= 0 && nx < clouds.width else { continue }
                let neighborAlpha = clouds.rgba[(ny * clouds.width + nx) * 4 + 3]
                if neighborAlpha != centerAlpha { return true }
            }
        }
        return false
    }

    @Test @MainActor func tickZeroRooftopAndLabMatchOriginalsOutsideTwoPxCloudEdge() throws {
        Art.folder = Self.resourcesArt

        // Rooftop: all four times against Design/Phase4/art/scene-<time>.png (visible rows 8..<312).
        for time in TimeOfDay.allCases {
            let slug: String
            switch time {
            case .morning: slug = "morning"
            case .afternoon: slug = "afternoon"
            case .evening: slug = "evening"
            case .night: slug = "night"
            }
            let renderer = ImageRenderer(content: SceneBackdrop(time: time, fixedWindTick: 0))
            renderer.scale = 2
            let rendered = try #require(renderer.cgImage)
            #expect(rendered.width == 640 && rendered.height == 304)
            let renderedPx = SceneTests.srgbPixels(of: rendered)

            let phase4 = try Self.pngRGBA(Self.repoRoot.appending(path: "Design/Phase4/art/scene-\(slug).png"))
            let clouds = try Self.rawPNGPixels(Self.resourcesArt.appending(path: "clouds-\(slug).png"))

            var outsideBandDiffs = 0
            for y in 0..<304 {
                let srcY = y + 8
                for x in 0..<640 {
                    let ri = (y * 640 + x) * 4
                    let pi = (srcY * 640 + x) * 4
                    let dr = abs(Int(renderedPx.bytes[ri]) - Int(phase4.bytes[pi]))
                    let dg = abs(Int(renderedPx.bytes[ri + 1]) - Int(phase4.bytes[pi + 1]))
                    let db = abs(Int(renderedPx.bytes[ri + 2]) - Int(phase4.bytes[pi + 2]))
                    if max(dr, max(dg, db)) > 1 {
                        if !Self.isWithinTwoPxOfCloudEdge(x: x, y: srcY, clouds: clouds) {
                            outsideBandDiffs += 1
                        }
                    }
                }
            }
            #expect(outsideBandDiffs == 0, "\(slug) had \(outsideBandDiffs) diffs outside 2 px of cloud edge")
        }

        // Lab: tick 0 against Design/Phase5/reference/scene-lab.png (full 640x156).
        let labRenderer = ImageRenderer(content: LabSceneView(fixedTick: 0))
        labRenderer.scale = 2
        let labRendered = try #require(labRenderer.cgImage)
        #expect(labRendered.width == 640 && labRendered.height == 156)
        let labPx = SceneTests.srgbPixels(of: labRendered)
        let refLab = try Self.pngRGBA(Self.designPhase5.appending(path: "reference/scene-lab.png"))
        let labClouds = try Self.rawPNGPixels(Self.resourcesArt.appending(path: "lab-clouds.png"))

        var labOutsideDiffs = 0
        for y in 0..<156 {
            for x in 0..<640 {
                let i = (y * 640 + x) * 4
                let dr = abs(Int(labPx.bytes[i]) - Int(refLab.bytes[i]))
                let dg = abs(Int(labPx.bytes[i + 1]) - Int(refLab.bytes[i + 1]))
                let db = abs(Int(labPx.bytes[i + 2]) - Int(refLab.bytes[i + 2]))
                if max(dr, max(dg, db)) > 1 {
                    if !Self.isWithinTwoPxOfCloudEdge(x: x, y: y, clouds: labClouds) {
                        labOutsideDiffs += 1
                    }
                }
            }
        }
        #expect(labOutsideDiffs == 0, "lab had \(labOutsideDiffs) diffs outside 2 px of cloud edge")
    }

    @Test func everyCapeFrameMatchesFrameZeroOutsideCapeBox() throws {
        for pose in Pose.allCases {
            let spec = SceneWind.capeSpec(for: pose)
            let box = spec.capeBox
            let base = try Self.rawPNGPixels(Self.resourcesArt.appending(path: "\(Art.name(pose, frame: 0)).png"))
            #expect(base.width == 298 && base.height == 298)

            for frame in 1..<spec.framesCount {
                let name = Art.name(pose, frame: frame)
                let other = try Self.rawPNGPixels(Self.resourcesArt.appending(path: "\(name).png"))
                #expect(other.width == 298 && other.height == 298)

                var outsideDiffs = 0
                var insideDiffs = 0
                for y in 0..<298 {
                    for x in 0..<298 {
                        let i = (y * 298 + x) * 4
                        let same = base.rgba[i] == other.rgba[i]
                            && base.rgba[i + 1] == other.rgba[i + 1]
                            && base.rgba[i + 2] == other.rgba[i + 2]
                            && base.rgba[i + 3] == other.rgba[i + 3]
                        let inBox = x >= Int(box.minX) && x < Int(box.maxX)
                            && y >= Int(box.minY) && y < Int(box.maxY)
                        if !same {
                            if inBox { insideDiffs += 1 } else { outsideDiffs += 1 }
                        }
                    }
                }
                #expect(outsideDiffs == 0, "\(name) changed \(outsideDiffs) pixels outside capeBox")
                #expect(insideDiffs > 0, "\(name) should animate inside capeBox")
            }
        }
    }

    @Test @MainActor func fadeFlattensLayersWithCompositingGroupSoCityNeverShowsThrough() throws {
        Art.folder = Self.resourcesArt
        let tick = 40
        func render(_ view: some View) throws -> CGImage {
            let r = ImageRenderer(content: view)
            r.scale = 2
            return try #require(r.cgImage)
        }
        let outImg = try render(SceneBackdrop(time: .morning, fixedWindTick: tick))
        let inImg = try render(SceneBackdrop(time: .afternoon, fixedWindTick: tick))
        let midImg = try render(SceneView(
            sceneTime: SceneTime(.afternoon),
            pose: .holding,
            fadeOverride: SceneFadeSnapshot(from: .morning, to: .afternoon, opacity: 0.5),
            fixedWindTick: tick
        ))

        let pOut = SceneTests.srgbPixels(of: outImg)
        let pIn = SceneTests.srgbPixels(of: inImg)
        let pMid = SceneTests.srgbPixels(of: midImg)
        let city = try Self.rawPNGPixels(Self.resourcesArt.appending(path: "city-afternoon.png"))

        // Sample opaque city pixels clear of VOLT (left x 0..<160 and right x 480..<640).
        var checked = 0
        var worstError = 0
        for y in 0..<304 {
            let srcY = y + 8
            for x in (0..<160).map({ $0 }) + (480..<640).map({ $0 }) {
                guard city.rgba[(srcY * 640 + x) * 4 + 3] == 255 else { continue }
                let i = (y * 640 + x) * 4
                for c in 0..<3 {
                    let expected = (Int(pOut.bytes[i + c]) + Int(pIn.bytes[i + c])) / 2
                    worstError = max(worstError, abs(Int(pMid.bytes[i + c]) - expected))
                }
                checked += 1
            }
        }
        #expect(checked > 5000)
        #expect(worstError <= 2, "city fade error \(worstError) suggests layers were not flattened with compositingGroup")
    }
}

// MARK: - Live-window Phase 5 wind tests (serialized in AppTests)

extension AppTests {
    private static var windDisplayAwake: Bool { !NSScreen.screens.isEmpty && Notifier.ownerCanSee && !screenIsLocked }

    private static var windResources: URL {
        URL(filePath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Resources")
    }

    @MainActor
    private final class WindHarness: ObservableObject {
        @Published var state: PanelState
        @Published var events = EventQueue()
        @Published var reduceMotion: Bool? = false
        @Published var windowVisibleOverride: Bool? = nil
        let clock = WindClock()
        var isFading = false
        var activeReaction: ActiveReaction?
        var activeReactionLog: [ActiveReaction?] = []

        init(_ state: PanelState) { self.state = state }

        func enqueue(_ event: VoltEvent) { events.add(event, at: .now) }
        func take() -> VoltEvent? { events.take(at: .now) }
    }

    private struct WindHarnessPanel: View {
        @ObservedObject var harness: WindHarness
        var nerdsOpen: Bool = false

        var body: some View {
            PanelView(
                state: harness.state,
                events: harness.events,
                takeEvent: { harness.take() },
                nerdsOpen: nerdsOpen,
                reduceMotionOverride: harness.reduceMotion,
                windowVisibleOverride: harness.windowVisibleOverride,
                windClock: harness.clock,
                onActiveReactionChange: { active in
                    harness.activeReaction = active
                    harness.activeReactionLog.append(active)
                },
                onSceneFadeChange: { fading in
                    harness.isFading = fading
                }
            )
        }
    }

    @MainActor
    private func waitWind(timeoutMs: Int = 3500, stepMs: Int = 20, _ condition: @escaping () -> Bool) async -> Bool {
        let steps = max(1, timeoutMs / stepMs)
        for _ in 0..<steps {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(stepMs))
        }
        return condition()
    }

    @MainActor
    private func clickWind(_ panel: PanelWindow, x: CGFloat, yFromTop: CGFloat) async throws {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try #require(NSEvent.mouseEvent(
                with: type, location: NSPoint(x: x, y: 516 - yFromTop), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            panel.sendEvent(event)
            try await Task.sleep(for: .milliseconds(35))
        }
    }

    @Test(.enabled(if: windDisplayAwake)) @MainActor func liveRooftopMovesLeftAndRightCloudsAndCapeWhileBodyAndParentsStayStill() async throws {
        Art.folder = Self.windResources.appending(path: "Art")
        let visible = try #require(NSScreen.screens.first).visibleFrame
        let icon = NSRect(x: visible.midX, y: visible.maxY, width: 22, height: 22)

        let harness = WindHarness(SceneTests.panelState(time: .afternoon, fades: false, pose: .holding, lowPowerMode: false))
        let panel = PanelWindow(rootView: WindHarnessPanel(harness: harness))
        defer {
            SceneWind.onViewEvaluated = nil
            panel.hide(animated: false)
        }

        panel.show(below: icon, visible: visible, animated: false)
        #expect(await waitWind { panel.session.isLanded && harness.clock.rooftop.tick >= 1 })

        let shotA = try #require(panel.picture())
        let startTick = harness.clock.rooftop.tick

        // Measure body evaluations across at least 4 ticks.
        var evals: [String: Int] = [:]
        SceneWind.onViewEvaluated = { evals[$0, default: 0] += 1 }
        #expect(await waitWind(timeoutMs: 3000) { harness.clock.rooftop.tick >= startTick + 5 })
        SceneWind.onViewEvaluated = nil

        let shotB = try #require(panel.picture())

        // Left and right cloud bands (afternoon clouds occupy rows 57..186 -> panel y 68..130 pt).
        let leftClouds = CGRect(x: 4, y: 68, width: 76, height: 60)
        let rightClouds = CGRect(x: 240, y: 68, width: 76, height: 60)
        // VOLT's cape box for holding: native [15,85,93,96] inside sprite at (85.5, 42) pt -> panel (93..139.5, 84.5..132.5).
        let capeRect = CGRect(x: 93, y: 84, width: 47, height: 49)
        // VOLT's lower torso & boots (clear of cape box and below all clouds): exact 0 diff.
        let bodyRect = CGRect(x: 145, y: 138, width: 34, height: 42)
        // VOLT's visor & upper chest (sprite alpha is 251..255 over clouds, so <= 3 channel variance at most).
        let headRect = CGRect(x: 150, y: 84, width: 28, height: 40)

        #expect(SceneTests.maxChannelDiff(shotA, shotB, rect: leftClouds) > 0, "left sky clouds should move")
        #expect(SceneTests.maxChannelDiff(shotA, shotB, rect: rightClouds) > 0, "right sky clouds should move")
        #expect(SceneTests.maxChannelDiff(shotA, shotB, rect: capeRect) > 0, "VOLT's cape should move")
        #expect(SceneTests.maxChannelDiff(shotA, shotB, rect: bodyRect) == 0, "VOLT's body must not change")
        #expect(SceneTests.maxChannelDiff(shotA, shotB, rect: headRect) <= 3, "VOLT's head must not change")

        // Only rooftopClouds and voltSprite should evaluate on ticks; parents & lab must not.
        #expect((evals["rooftopClouds"] ?? 0) >= 4)
        #expect((evals["voltSprite"] ?? 0) >= 4)
        #expect((evals["panel"] ?? 0) == 0)
        #expect((evals["scene"] ?? 0) == 0)
        #expect((evals["labClouds"] ?? 0) == 0)
        #expect((evals["labCrop"] ?? 0) == 0)
        #expect(harness.clock.lab.tick == 0)
    }

    @Test(.enabled(if: windDisplayAwake)) @MainActor func liveLabMovesCloudsCapeBubblesAndWaveWithoutRedrawingTabsOrRooftop() async throws {
        Art.folder = Self.windResources.appending(path: "Art")
        let visible = try #require(NSScreen.screens.first).visibleFrame
        let icon = NSRect(x: visible.midX, y: visible.maxY, width: 22, height: 22)

        let harness = WindHarness(SceneTests.panelState(time: .afternoon, fades: false, pose: .holding, lowPowerMode: false))
        let panel = PanelWindow(rootView: WindHarnessPanel(harness: harness, nerdsOpen: true))
        defer {
            SceneWind.onViewEvaluated = nil
            panel.hide(animated: false)
        }

        panel.show(below: icon, visible: visible, animated: false)
        #expect(await waitWind { panel.session.isLanded && harness.clock.lab.tick >= 1 })

        let baseline = try #require(panel.picture())
        let startTick = harness.clock.lab.tick

        // Lab sits at panel y 38..116 pt.
        let labCloudWindow = CGRect(x: 0, y: 38, width: 320, height: 30)
        let labCapeRect = SceneWind.labCape.rectPt.offsetBy(dx: 0, dy: 38)
        let labBubblesRect = SceneWind.labBubbles.rectPt.offsetBy(dx: 0, dy: 38)
        let labWaveRect = SceneWind.labWave.rectPt.offsetBy(dx: 0, dy: 38)
        let belowLabRect = CGRect(x: 0, y: 118, width: 320, height: 396)

        var cloudsChanged = false
        var capeChanged = false
        var bubblesChanged = false
        var waveChanged = false

        var evals: [String: Int] = [:]
        SceneWind.onViewEvaluated = { evals[$0, default: 0] += 1 }

        let allChanged = await waitWind(timeoutMs: 3500, stepMs: 40) {
            guard harness.clock.lab.tick >= startTick + 4, let img = panel.picture() else { return false }
            if SceneTests.maxChannelDiff(baseline, img, rect: labCloudWindow) > 0 { cloudsChanged = true }
            if SceneTests.maxChannelDiff(baseline, img, rect: labCapeRect) > 0 { capeChanged = true }
            if SceneTests.maxChannelDiff(baseline, img, rect: labBubblesRect) > 0 { bubblesChanged = true }
            if SceneTests.maxChannelDiff(baseline, img, rect: labWaveRect) > 0 { waveChanged = true }
            return cloudsChanged && capeChanged && bubblesChanged && waveChanged
        }
        SceneWind.onViewEvaluated = nil

        let finalShot = try #require(panel.picture())
        #expect(allChanged, "clouds=\(cloudsChanged) cape=\(capeChanged) bubbles=\(bubblesChanged) wave=\(waveChanged)")
        #expect(SceneTests.maxChannelDiff(baseline, finalShot, rect: belowLabRect) == 0, "tabs and body below lab must not change")

        #expect((evals["labClouds"] ?? 0) >= 3)
        #expect((evals["labCrop"] ?? 0) >= 9)
        #expect((evals["panel"] ?? 0) == 0)
        #expect((evals["nerds"] ?? 0) == 0)
        #expect((evals["pixelTabs"] ?? 0) == 0)
        #expect((evals["rooftopClouds"] ?? 0) == 0)
        #expect((evals["voltSprite"] ?? 0) == 0)
        #expect(harness.clock.rooftop.tick == 0)
    }

    @Test(.enabled(if: windDisplayAwake)) @MainActor func clockStopsForEveryConditionShowsTickZeroWhenSuppressedAndResumesOnReopen() async throws {
        Art.folder = Self.windResources.appending(path: "Art")
        let visible = try #require(NSScreen.screens.first).visibleFrame
        let icon = NSRect(x: visible.midX, y: visible.maxY, width: 22, height: 22)

        // Capture a tick-0 reference in the same window configuration (Reduce Motion on).
        let refHarness = WindHarness(SceneTests.panelState(time: .afternoon, fades: false, pose: .holding, lowPowerMode: false))
        refHarness.reduceMotion = true
        let refPanel = PanelWindow(rootView: WindHarnessPanel(harness: refHarness))
        refPanel.show(below: icon, visible: visible, animated: false)
        #expect(await waitWind { refPanel.session.isLanded })
        try await Task.sleep(for: .milliseconds(40))
        let tickZeroRef = try #require(refPanel.picture())
        refPanel.hide(animated: false)

        let sceneRect = CGRect(x: 0, y: 44, width: 320, height: 152)

        let harness = WindHarness(SceneTests.panelState(time: .afternoon, fades: false, pose: .holding, lowPowerMode: false))
        let panel = PanelWindow(rootView: WindHarnessPanel(harness: harness))
        defer { panel.hide(animated: false) }

        panel.show(below: icon, visible: visible, animated: false)
        #expect(await waitWind { panel.session.isLanded && harness.clock.rooftop.tick >= 4 })

        // 1. Reduce Motion stops clock and shows tick 0.
        harness.reduceMotion = true
        #expect(await waitWind { !harness.clock.isRunning })
        let tickAtReduce = harness.clock.rooftop.tick
        let imgReduce = try #require(panel.picture())
        #expect(SceneTests.maxChannelDiff(imgReduce, tickZeroRef, rect: sceneRect) == 0, "Reduce Motion must show tick 0")
        try await Task.sleep(for: .milliseconds(350))
        #expect(harness.clock.rooftop.tick == tickAtReduce, "tick must not advance under Reduce Motion")

        harness.reduceMotion = false
        #expect(await waitWind { harness.clock.rooftop.tick > tickAtReduce })

        // 2. Low Power Mode stops clock and shows tick 0.
        harness.state.lowPowerMode = true
        #expect(await waitWind { !harness.clock.isRunning })
        let tickAtLowPower = harness.clock.rooftop.tick
        let imgLowPower = try #require(panel.picture())
        #expect(SceneTests.maxChannelDiff(imgLowPower, tickZeroRef, rect: sceneRect) == 0, "Low Power Mode must show tick 0")
        try await Task.sleep(for: .milliseconds(350))
        #expect(harness.clock.rooftop.tick == tickAtLowPower, "tick must not advance under Low Power Mode")

        harness.state.lowPowerMode = false
        #expect(await waitWind { harness.clock.rooftop.tick > tickAtLowPower })

        // 3. Window not visible. The occlusion notice must take visibility from occlusionState, whatever this
        // machine reports for it (GitHub's runner says visible, a test process here often says hidden).
        NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: panel)
        let reportedVisible = panel.isOpen && panel.occlusionState.contains(.visible)
        let sessionVisible = panel.session.isWindowVisible
        #expect(sessionVisible == reportedVisible, "the occlusion notice must update visibility")
        // What an occluded window, a sleeping display or the lock screen reports.
        panel.session.setWindowVisible(false)
        #expect(await waitWind { !harness.clock.isRunning })
        let tickWhenOccluded = harness.clock.rooftop.tick
        try await Task.sleep(for: .milliseconds(350))
        #expect(harness.clock.rooftop.tick == tickWhenOccluded, "tick must not advance when window occlusion reports hidden")
        panel.syncWindowVisibility(fromOcclusion: false)
        #expect(await waitWind { harness.clock.rooftop.tick > tickWhenOccluded })

        harness.windowVisibleOverride = false
        #expect(await waitWind { !harness.clock.isRunning })
        let tickWhenHidden = harness.clock.rooftop.tick
        try await Task.sleep(for: .milliseconds(350))
        #expect(harness.clock.rooftop.tick == tickWhenHidden, "tick must not advance when window is not visible")
        harness.windowVisibleOverride = nil
        #expect(await waitWind { harness.clock.rooftop.tick > tickWhenHidden })

        // 4. Page slide freezes both pages, then lab ticks while rooftop stays frozen.
        try await clickWind(panel, x: 284, yFromTop: 22) // open menu
        try await clickWind(panel, x: 200, yFromTop: 132) // FOR THE NERDS
        let sawSlideStop = await waitWind(timeoutMs: 1000, stepMs: 5) { !harness.clock.isRunning }
        #expect(sawSlideStop, "clock must stop during page slide")
        let frozenRooftopTick = harness.clock.rooftop.tick
        #expect(await waitWind(timeoutMs: 2500) { harness.clock.activePage == .lab && harness.clock.lab.tick >= 2 })
        #expect(harness.clock.rooftop.tick == frozenRooftopTick, "rooftop tick must stay frozen on For the Nerds")

        // Return to main page so we test closing and reopening from rooftop.
        try await clickWind(panel, x: 26, yFromTop: 19)
        #expect(await waitWind(timeoutMs: 2500) { harness.clock.activePage == .rooftop && harness.clock.rooftop.tick > frozenRooftopTick })

        // 5. Closing stops the clock; reopening continues from the old tick (not 0).
        let tickBeforeClose = harness.clock.rooftop.tick
        panel.hide(animated: false)
        let runningAfterClose = harness.clock.isRunning
        #expect(!runningAfterClose, "closing must stop the clock")
        try await Task.sleep(for: .milliseconds(350))
        #expect(harness.clock.rooftop.tick == tickBeforeClose, "tick must not advance while panel is closed")

        panel.show(below: icon, visible: visible, animated: false)
        #expect(await waitWind { panel.session.isLanded })
        #expect(harness.clock.rooftop.tick >= tickBeforeClose, "reopening must continue from old tick, not reset to 0")
        #expect(await waitWind { harness.clock.rooftop.tick > tickBeforeClose })
    }

    @Test(.enabled(if: windDisplayAwake)) @MainActor func reactionRunningDuringWindKeepsIdAndFinishesOnce() async throws {
        Art.folder = Self.windResources.appending(path: "Art")
        let visible = try #require(NSScreen.screens.first).visibleFrame
        let icon = NSRect(x: visible.midX, y: visible.maxY, width: 22, height: 22)

        let harness = WindHarness(SceneTests.panelState(time: .night, fades: false, pose: .holding, lowPowerMode: false))
        let panel = PanelWindow(rootView: WindHarnessPanel(harness: harness))
        defer {
            SceneWind.onViewEvaluated = nil
            panel.hide(animated: false)
        }

        panel.show(below: icon, visible: visible, animated: false)
        #expect(await waitWind { panel.session.isLanded && harness.clock.rooftop.tick >= 1 })

        harness.enqueue(.updated(to: "0.9.0")) // 900 ms reaction
        #expect(await waitWind { harness.activeReaction?.reaction == .systemUpgrade })
        let initial = try #require(harness.activeReaction)
        let startTick = harness.clock.rooftop.tick

        var runnerEvals = 0
        SceneWind.onViewEvaluated = { name in
            if name == "reactionRunner" { runnerEvals += 1 }
        }

        // Wait until at least 3 wind ticks pass while reaction is active, then finish.
        #expect(await waitWind(timeoutMs: 2500) { harness.clock.rooftop.tick >= startTick + 3 })
        let finished = await waitWind(timeoutMs: 3000) { harness.activeReaction == nil }
        SceneWind.onViewEvaluated = nil

        #expect(finished)
        #expect(runnerEvals == 0, "ReactionRunner must not re-evaluate on wind ticks")
        #expect(harness.activeReactionLog == [initial, nil], "reaction must keep its id and finish once")
        #expect(harness.clock.rooftop.tick >= startTick + 4)
    }

    @Test(.enabled(if: windDisplayAwake)) @MainActor func livePhase4FadeWhileMovingBlendsCleanlyAndEndsOnExactNewScene() async throws {
        Art.folder = Self.windResources.appending(path: "Art")
        let visible = try #require(NSScreen.screens.first).visibleFrame
        let icon = NSRect(x: visible.midX, y: visible.maxY, width: 22, height: 22)

        func windowRef(_ time: TimeOfDay, tick: Int) async throws -> CGImage {
            let refPanel = PanelWindow(rootView: PanelView(
                state: SceneTests.panelState(time: time, fades: false, pose: .holding, lowPowerMode: false),
                reduceMotionOverride: true,
                fixedWindTick: tick
            ))
            refPanel.show(below: icon, visible: visible, animated: false)
            _ = await waitWind(timeoutMs: 1000) { refPanel.session.isLanded }
            try await Task.sleep(for: .milliseconds(30))
            let pic = try #require(refPanel.picture())
            refPanel.hide(animated: false)
            return pic
        }
        let aftRef = try await windowRef(.afternoon, tick: 0)
        let eveRef = try await windowRef(.evening, tick: 0)

        let harness = WindHarness(SceneTests.panelState(time: .afternoon, fades: false, pose: .holding, lowPowerMode: false))
        let panel = PanelWindow(rootView: WindHarnessPanel(harness: harness))
        defer { panel.hide(animated: false) }

        panel.show(below: icon, visible: visible, animated: false)
        #expect(await waitWind { panel.session.isLanded && harness.clock.rooftop.tick >= 2 })

        let startTick = harness.clock.rooftop.tick
        harness.state.sceneTime = SceneTime(.evening, fades: true)

        // Cloud-free bands + left city block (x 10..60, y 150..180 pt -> well clear of VOLT).
        let leftSky = CGRect(x: 12, y: 50, width: 28, height: 3)
        let rightSky = CGRect(x: 280, y: 50, width: 28, height: 3)
        let cityBlock = CGRect(x: 10, y: 150, width: 50, height: 30)

        var sawMidway = false
        let foundMidway = await waitWind(timeoutMs: 2500, stepMs: 15) {
            guard harness.isFading, let img = panel.picture() else { return false }
            let curL = SceneTests.averageRGB(in: img, rect: leftSky)
            let aL = SceneTests.averageRGB(in: aftRef, rect: leftSky)
            let bL = SceneTests.averageRGB(in: eveRef, rect: leftSky)
            let curR = SceneTests.averageRGB(in: img, rect: rightSky)
            let aR = SceneTests.averageRGB(in: aftRef, rect: rightSky)
            let bR = SceneTests.averageRGB(in: eveRef, rect: rightSky)
            guard SceneTests.rgbDistance(curL, aL) > 12, SceneTests.rgbDistance(curL, bL) > 12,
                  SceneTests.rgbDistance(curR, aR) > 12, SceneTests.rgbDistance(curR, bR) > 12 else { return false }
            // Estimate alpha from leftSky and verify cityBlock lies on the true linear blend (no sky bleed through city).
            let dx = bL.0 - aL.0, dy = bL.1 - aL.1, dz = bL.2 - aL.2
            let t = ((curL.0 - aL.0) * dx + (curL.1 - aL.1) * dy + (curL.2 - aL.2) * dz) / (dx * dx + dy * dy + dz * dz)
            guard t > 0.15 && t < 0.85 else { return false }
            let curCity = SceneTests.averageRGB(in: img, rect: cityBlock)
            let aCity = SceneTests.averageRGB(in: aftRef, rect: cityBlock)
            let bCity = SceneTests.averageRGB(in: eveRef, rect: cityBlock)
            let expectedCity = (
                aCity.0 + (bCity.0 - aCity.0) * t,
                aCity.1 + (bCity.1 - aCity.1) * t,
                aCity.2 + (bCity.2 - aCity.2) * t
            )
            if SceneTests.rgbDistance(curCity, expectedCity) < 6 {
                sawMidway = true
                return true
            }
            return false
        }
        #expect(foundMidway && sawMidway, "expected true sky + city mixture midway through live fade")

        // Wait for fade to finish, then stop wind to compare exact scene at exact tick in the same window color space.
        #expect(await waitWind(timeoutMs: 3000) { !harness.isFading })
        #expect(harness.clock.rooftop.tick > startTick, "wind must keep ticking during fade")

        harness.windowVisibleOverride = false
        #expect(await waitWind { !harness.clock.isRunning })
        let finalTick = harness.clock.rooftop.tick
        let finalImg = try #require(panel.picture())
        let exactRef = try await windowRef(.evening, tick: finalTick)
        #expect(SceneTests.maxChannelDiff(finalImg, exactRef, rect: CGRect(x: 0, y: 44, width: 320, height: 152)) == 0)
    }

    @Test(.enabled(if: windDisplayAwake)) @MainActor func openingAndClosingGeniePicturesMatchPanelAtSameTick() async throws {
        Art.folder = Self.windResources.appending(path: "Art")
        let visible = try #require(NSScreen.screens.first).visibleFrame
        let icon = NSRect(x: visible.midX, y: visible.maxY, width: 22, height: 22)

        let harness = WindHarness(SceneTests.panelState(time: .afternoon, fades: false, pose: .holding, lowPowerMode: false))
        let panel = PanelWindow(rootView: WindHarnessPanel(harness: harness))
        defer { panel.hide(animated: false) }

        panel.show(below: icon, visible: visible, animated: false)
        #expect(await waitWind { panel.session.isLanded && harness.clock.rooftop.tick >= 6 })

        let sceneRect = CGRect(x: 0, y: 44, width: 320, height: 152)
        let savedTick = harness.clock.rooftop.tick
        let panelBeforeClose = try #require(panel.picture())

        panel.hide(animated: true)
        let closingGenie = try #require(panel.genie?.picture)
        #expect(harness.clock.rooftop.tick == savedTick)
        #expect(SceneTests.maxChannelDiff(panelBeforeClose, closingGenie, rect: sceneRect) == 0, "closing genie picture must match panel at the same tick")

        #expect(await waitWind(timeoutMs: 3000) { panel.genie == nil && !panel.isOpen })
        #expect(harness.clock.rooftop.tick == savedTick)

        panel.show(below: icon, visible: visible, animated: true)
        let openingGenie = try #require(panel.genie?.picture)
        #expect(SceneTests.maxChannelDiff(openingGenie, closingGenie, rect: sceneRect) == 0, "opening genie picture must match frozen tick without jumping")

        #expect(await waitWind(timeoutMs: 3000) { panel.genie == nil && panel.session.isLanded })
        #expect(await waitWind(timeoutMs: 2500) { harness.clock.rooftop.tick > savedTick })
    }
}
