import AppKit
import PixelCapCore
import SwiftUI
import Testing
@testable import PixelCap

@Suite struct ReactionTests {
    private static var repoRoot: URL {
        URL(filePath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private static var phase3JSON: [String: Any] {
        let url = repoRoot.appending(path: "Design/Phase3/motion-values.json")
        let data = try! Data(contentsOf: url)
        return try! JSONSerialization.jsonObject(with: data) as! [String: Any]
    }

    private static func pose(named name: String) -> Pose {
        switch name {
        case "holding": .holding
        case "charging": .charging
        case "low": .low
        case "hot": .hot
        default: fatalError("Unknown pose \(name)")
        }
    }

    private static func reaction(id: String) -> VoltReaction {
        VoltReaction.allCases.first { $0.id == id }!
    }

    private static func event(named name: String) -> VoltEvent {
        switch name {
        case "batteryLow": .batteryLow(17)
        case "updated": .updated(to: "0.9.0")
        case "learned": .learned(.weekdaysReady)
        case "topUpCompleted": .topUpCompleted
        case "limitReached": .limitReached(85)
        case "topUpStarted": .topUpStarted
        case "topUpCancelled": .topUpCancelled
        case "chargerConnected": .chargerConnected
        case "chargerDisconnected": .chargerDisconnected
        case "limitApplied": .limitApplied(85)
        default: fatalError("Unknown event \(name)")
        }
    }

    // MARK: - Parity with Design/Phase3/motion-values.json

    @Test func sharedConstantsGridsRanksAndHelmetsMatchJSON() throws {
        let root = Self.phase3JSON
        let shared = try #require(root["shared"] as? [String: Any])

        #expect(VoltReaction.landingDelayMs == (shared["landingDelayMs"] as? Int))
        #expect(VoltReaction.maxDurationMs == (shared["maxDurationMs"] as? Int))
        #expect(VoltReaction.eurekaBottomMaxPt == CGFloat((shared["eurekaBottomMaxPt"] as? NSNumber)?.doubleValue ?? -1))
        #expect(VoltReaction.minInsetPt == CGFloat((shared["minInsetPt"] as? NSNumber)?.doubleValue ?? -1))

        let scenePt = try #require(shared["scenePt"] as? [NSNumber]).map { CGFloat($0.doubleValue) }
        #expect(VoltReaction.sceneRect == CGRect(x: scenePt[0], y: scenePt[1], width: scenePt[2], height: scenePt[3]))

        let spritePt = try #require(shared["spritePt"] as? [NSNumber]).map { CGFloat($0.doubleValue) }
        #expect(VoltReaction.spriteRestOrigin == CGPoint(x: spritePt[0], y: spritePt[1]))
        #expect(VoltReaction.spriteSize == CGSize(width: spritePt[2], height: spritePt[3]))

        let outlinePt = CGFloat(try #require(shared["outlinePt"] as? NSNumber).doubleValue)
        let glintOutlinePt = CGFloat(try #require(shared["glintOutlinePt"] as? NSNumber).doubleValue)
        #expect(VoltReaction.Grid.glint.outlinePt == glintOutlinePt)
        for grid in VoltReaction.Grid.allCases where grid != .glint {
            #expect(grid.outlinePt == outlinePt)
        }

        let outlineHex = try #require(shared["outlineHex"] as? String)
        #expect(Theme.inkRGB.hexString == outlineHex)

        let poseOrder = try #require(shared["poseOrder"] as? [String])
        let glowHexes = try #require(shared["glow"] as? [String])
        let helmetBoxes = try #require(shared["helmetBoxesPanelPt"] as? [[NSNumber]])
        #expect(poseOrder.count == 4 && glowHexes.count == 4 && helmetBoxes.count == 4)
        for i in 0..<4 {
            let p = Self.pose(named: poseOrder[i])
            #expect(Glow(p).mainRGB.hexString == glowHexes[i])
            let box = helmetBoxes[i].map { CGFloat($0.doubleValue) }
            #expect(VoltReaction.helmetOrigin(for: p) == CGPoint(x: box[0], y: box[1]))
            #expect(box[2] == 5 && box[3] == 5)
        }

        let grids = try #require(shared["grids"] as? [String: [String]])
        #expect(grids.count == VoltReaction.Grid.allCases.count)
        for (name, rows) in grids {
            let grid = try #require(VoltReaction.Grid(rawValue: name))
            #expect(grid.rows == rows, "grid \(name)")
        }

        let rankOrder = try #require(shared["rankOrder"] as? [[String]])
        for (expectedRank, names) in rankOrder.enumerated() {
            for name in names {
                let ev = Self.event(named: name)
                #expect(VoltReaction.eventRank(ev) == expectedRank, "\(name) rank")
            }
        }

        let silent = try #require(shared["silent"] as? [String])
        #expect(Set(silent) == ["topUpCancelled", "chargerDisconnected", "limitApplied"])
        for name in silent {
            #expect(VoltReaction(event: Self.event(named: name)) == nil, "\(name) must be silent")
        }
        #expect(VoltReaction(event: .limitApplied(nil)) == nil)
    }

    @Test func allSevenVariantsKeysAndFramesMatchJSON() throws {
        let root = Self.phase3JSON

        func verifyFrames(_ rawFrames: [[String: Any]], for reaction: VoltReaction, label: String) throws {
            for rawFrame in rawFrames {
                let ms = try #require(rawFrame["ms"] as? NSNumber).doubleValue
                let poseName = try #require(rawFrame["pose"] as? String)
                let expectedDX = CGFloat(try #require(rawFrame["dx"] as? NSNumber).doubleValue)
                let expectedDY = CGFloat(try #require(rawFrame["dy"] as? NSNumber).doubleValue)
                let rawEffects = try #require(rawFrame["effects"] as? [[String: Any]])

                let actual = VoltReaction.frame(reaction: reaction, pose: Self.pose(named: poseName), elapsedMs: ms)
                #expect(actual.offset.x == expectedDX, "\(label) @ \(ms)ms dx")
                #expect(actual.offset.y == expectedDY, "\(label) @ \(ms)ms dy")
                #expect(actual.effects.count == rawEffects.count, "\(label) @ \(ms)ms effect count")

                for (actualEff, rawEff) in zip(actual.effects, rawEffects) {
                    let expectedIndex = try #require(rawEff["index"] as? Int)
                    let expectedX = CGFloat(try #require(rawEff["x"] as? NSNumber).doubleValue)
                    let expectedY = CGFloat(try #require(rawEff["y"] as? NSNumber).doubleValue)
                    let expectedOutline = CGFloat(try #require(rawEff["outline"] as? NSNumber).doubleValue)
                    #expect(actualEff.index == expectedIndex, "\(label) @ \(ms)ms E\(expectedIndex) index")
                    #expect(actualEff.origin.x == expectedX, "\(label) @ \(ms)ms E\(expectedIndex) x")
                    #expect(actualEff.origin.y == expectedY, "\(label) @ \(ms)ms E\(expectedIndex) y")
                    #expect(actualEff.outlinePt == expectedOutline, "\(label) @ \(ms)ms E\(expectedIndex) outline")
                }
            }
        }

        for id in ["01", "02", "03", "04", "05", "06", "07"] {
            let section = try #require(root[id] as? [String: Any])
            let reaction = Self.reaction(id: id)

            let trigger = try #require(section["trigger"] as? String)
            #expect(VoltReaction(event: Self.event(named: trigger)) == reaction, "\(id) trigger")

            let durations = try #require(section["durationsMs"] as? [String: Any])
            let total = try #require(durations["total"] as? Int)
            let peak = try #require(section["peakMs"] as? Int)
            #expect(reaction.durationMs == total, "\(id) duration")
            #expect(reaction.peakMs == peak, "\(id) peak")
            #expect(reaction.durationMs <= VoltReaction.maxDurationMs, "\(id) <= 1200ms")

            let spriteKeys = try #require(section["spriteKeys"] as? [String: [[NSNumber]]])
            for (poseName, rawKeys) in spriteKeys {
                let expectedKeys = rawKeys.map {
                    VoltReaction.Key($0[0].doubleValue, CGFloat($0[1].doubleValue), CGFloat($0[2].doubleValue))
                }
                #expect(reaction.spriteKeys(for: Self.pose(named: poseName)) == expectedKeys, "\(id) \(poseName) spriteKeys")
            }

            let rawEffects = try #require(section["effects"] as? [[String: Any]])
            #expect(reaction.effects.count == rawEffects.count, "\(id) effect spec count")
            for (actualSpec, rawSpec) in zip(reaction.effects, rawEffects) {
                let shapeName = try #require(rawSpec["shape"] as? String)
                let cellPt = CGFloat(try #require(rawSpec["cellPt"] as? NSNumber).doubleValue)
                let sizePt = try #require(rawSpec["sizePt"] as? [NSNumber]).map { CGFloat($0.doubleValue) }
                let fromMs = try #require(rawSpec["fromMs"] as? NSNumber).doubleValue
                let untilMs = try #require(rawSpec["untilMs"] as? NSNumber).doubleValue
                let rawKeys = try #require(rawSpec["keys"] as? [[NSNumber]])
                let expectedKeys = rawKeys.map {
                    VoltReaction.Key($0[0].doubleValue, CGFloat($0[1].doubleValue), CGFloat($0[2].doubleValue))
                }
                #expect(actualSpec.grid.rawValue == shapeName)
                #expect(actualSpec.cellPt == cellPt)
                #expect(actualSpec.sizePt == CGSize(width: sizePt[0], height: sizePt[1]))
                #expect(actualSpec.fromMs == fromMs)
                #expect(actualSpec.untilMs == untilMs)
                #expect(actualSpec.keys == expectedKeys)
            }

            let frames = try #require(section["frames"] as? [[String: Any]])
            try verifyFrames(frames, for: reaction, label: id)

            if let chargingFrames = section["chargingFrames"] as? [[String: Any]] {
                try verifyFrames(chargingFrames, for: reaction, label: "\(id)-charging")
            }
        }

        // Verify shared.extraBoards (08-connection-swap and 09-eureka-charging).
        let shared = try #require(root["shared"] as? [String: Any])
        let extraBoards = try #require(shared["extraBoards"] as? [[String: Any]])
        #expect(extraBoards.count == 2)
        for board in extraBoards {
            let id = try #require(board["id"] as? String)
            let name = try #require(board["storyboard"] as? String)
            let frames = try #require(board["frames"] as? [[String: Any]])
            try verifyFrames(frames, for: Self.reaction(id: id), label: name)
        }
    }

    // MARK: - Geometry, boundaries, snapping, visibility edges

    @Test func everyReactionInEveryPoseStaysInsideSceneWithInsetAndEurekaClearsBanner() throws {
        let root = Self.phase3JSON
        let shared = try #require(root["shared"] as? [String: Any])
        let poseOrder = try #require(shared["poseOrder"] as? [String])
        let alphaBoundsPx = try #require(shared["alphaBoundsLocalPx"] as? [[NSNumber]])

        var visibleBoundsByPose: [Pose: CGRect] = [:]
        for i in 0..<poseOrder.count {
            let b = alphaBoundsPx[i].map { CGFloat($0.doubleValue) / 2.0 }
            visibleBoundsByPose[Self.pose(named: poseOrder[i])] = CGRect(x: b[0], y: b[1], width: b[2] - b[0], height: b[3] - b[1])
        }

        let allowedScene = VoltReaction.sceneRect.insetBy(dx: VoltReaction.minInsetPt, dy: VoltReaction.minInsetPt)

        for reaction in VoltReaction.allCases {
            #expect(reaction.durationMs > 0 && reaction.durationMs <= VoltReaction.maxDurationMs)
            for pose in Pose.allCases {
                let localVisible = try #require(visibleBoundsByPose[pose])

                // Rest at 0 ms and at total ms.
                let startFrame = VoltReaction.frame(reaction: reaction, pose: pose, elapsedMs: 0)
                let endFrame = VoltReaction.frame(reaction: reaction, pose: pose, elapsedMs: Double(reaction.durationMs))
                #expect(startFrame.offset == .zero && startFrame.effects.isEmpty)
                #expect(endFrame.offset == .zero && endFrame.effects.isEmpty)

                for ms in 0...reaction.durationMs {
                    let frame = VoltReaction.frame(reaction: reaction, pose: pose, elapsedMs: Double(ms))
                    // Sprite visible alpha bounds stay inside scene with >= 1 pt inset.
                    let spriteVisible = CGRect(
                        x: VoltReaction.spriteRestOrigin.x + frame.offset.x + localVisible.minX,
                        y: VoltReaction.spriteRestOrigin.y + frame.offset.y + localVisible.minY,
                        width: localVisible.width,
                        height: localVisible.height
                    )
                    #expect(allowedScene.contains(spriteVisible), "\(reaction.id) \(pose) @ \(ms)ms sprite out of bounds: \(spriteVisible)")

                    // Every visible effect (with outline) stays inside scene with >= 1 pt inset.
                    for effect in frame.effects {
                        let box = effect.visualBounds
                        #expect(allowedScene.contains(box), "\(reaction.id) \(pose) @ \(ms)ms E\(effect.index) out of bounds: \(box)")
                        if reaction == .eureka {
                            #expect(box.maxY <= VoltReaction.eurekaBottomMaxPt, "Eureka E\(effect.index) @ \(ms)ms maxY \(box.maxY) > 162")
                        }
                    }
                }
            }
        }
    }

    @Test func visibilityIntervalsAreHalfOpenAndGlintRelocatesAcrossAllPoses() {
        for reaction in VoltReaction.allCases {
            for (index, spec) in reaction.effects.enumerated() {
                let beforeStart = VoltReaction.frame(reaction: reaction, pose: .holding, elapsedMs: spec.fromMs - 0.001)
                let atStart = VoltReaction.frame(reaction: reaction, pose: .holding, elapsedMs: spec.fromMs)
                let beforeEnd = VoltReaction.frame(reaction: reaction, pose: .holding, elapsedMs: spec.untilMs - 0.001)
                let atEnd = VoltReaction.frame(reaction: reaction, pose: .holding, elapsedMs: spec.untilMs)
                #expect(!beforeStart.effects.contains { $0.index == index }, "\(reaction.id) E\(index) before fromMs")
                #expect(atStart.effects.contains { $0.index == index }, "\(reaction.id) E\(index) at fromMs")
                #expect(beforeEnd.effects.contains { $0.index == index }, "\(reaction.id) E\(index) before untilMs")
                #expect(!atEnd.effects.contains { $0.index == index }, "\(reaction.id) E\(index) at untilMs")
            }
        }

        // Glint relocates to each pose's helmet registration at unchanged elapsed time.
        for pose in Pose.allCases {
            let frame = VoltReaction.frame(reaction: .systemUpgrade, pose: pose, elapsedMs: 560)
            let glint = frame.effects.first { $0.grid == .glint }
            #expect(glint?.origin == VoltReaction.helmetOrigin(for: pose))
            #expect(glint?.outlinePt == 1)
        }
    }

    @Test func snappingHandlesNegativeHalvesTowardPositiveInfinity() {
        #expect(Motion.snap(0) == 0)
        #expect(Motion.snap(0.25) == 0.5)
        #expect(Motion.snap(0.75) == 1.0)
        #expect(Motion.snap(-0.25) == 0)
        #expect(Motion.snap(-0.5) == -0.5)
        #expect(Motion.snap(-0.75) == -0.5)
        #expect(Motion.snap(-1.25) == -1.0)
        #expect(Motion.snap(-1.75) == -1.5)

        // Power struggle crosses dx = 0 between 220 ms (-1) and 300 ms (+1):
        // At 250 ms, t = 30/80 = 0.375, dx = -1 + 2*0.375 = -0.25 -> snaps to 0!
        let at250 = VoltReaction.frame(reaction: .powerStruggle, pose: .low, elapsedMs: 250)
        #expect(at250.offset.x == 0)
        // At 230 ms, t = 10/80 = 0.125, dx = -1 + 0.25 = -0.75 -> snaps to -0.5!
        let at230 = VoltReaction.frame(reaction: .powerStruggle, pose: .low, elapsedMs: 230)
        #expect(at230.offset.x == -0.5)
    }

    // MARK: - Pure ReactionQueue dispatch rules

    @Test func queueBatchSelectsHighestPriorityDropsRestAndSkipsSilent() {
        var q = ReactionQueue(pose: .holding)

        // Silent events alone do nothing.
        let silentOut = q.processBatch([.topUpCancelled, .chargerDisconnected, .limitApplied(85), .limitApplied(nil)], pose: .holding, motionSuppressed: false)
        #expect(silentOut == .init())
        #expect(q.activeReaction == nil && q.activeBanner == nil && q.pendingBanners.isEmpty)

        // Silent events ahead of a real event don't spend the opening allowance.
        let withSilent = q.processBatch([.topUpCancelled, .chargerDisconnected, .limitApplied(80), .chargerConnected], pose: .charging, motionSuppressed: false)
        #expect(withSilent == .init(startReaction: .tinyPowerSurge))
        q.reactionFinished()

        // Multiple reactions at once: highest priority plays, others dropped.
        let multi = q.processBatch([.chargerConnected, .topUpStarted, .topUpCompleted, .limitReached(80)], pose: .holding, motionSuppressed: false)
        #expect(multi == .init(startReaction: .victory))
        #expect(q.activeReaction == .victory)
    }

    @Test func queuePreservesAllLearnedBannersInOrderAndGivesEurekaOnlyToWinner() {
        // Two milestones at once: first gets Eureka + banner, second waits without Eureka.
        var q = ReactionQueue(pose: .holding)
        let out1 = q.processBatch([.learned(.weekdaysHalfway), .learned(.weekdaysReady), .topUpCompleted], pose: .holding, motionSuppressed: false)
        #expect(out1 == .init(startReaction: .eureka, startBanner: .weekdaysHalfway))
        #expect(q.pendingBanners == [.weekdaysReady])

        q.reactionFinished()
        let out2 = q.bannerFinished(eligible: true)
        #expect(out2 == .init(startBanner: .weekdaysReady))
        #expect(q.activeReaction == nil && q.activeBanner == .weekdaysReady && q.pendingBanners.isEmpty)

        // batteryLow + learned in same batch: powerStruggle plays, learned keeps banner only (no Eureka).
        var q2 = ReactionQueue(pose: .low)
        let out3 = q2.processBatch([.learned(.weekendHalfway), .batteryLow(18), .learned(.weekendReady)], pose: .low, motionSuppressed: false)
        #expect(out3 == .init(startReaction: .powerStruggle, startBanner: .weekendHalfway))
        #expect(q2.pendingBanners == [.weekendReady])
    }

    @Test func queueMidReactionPriorityReplacementEqualLowerAndSilent() {
        var q = ReactionQueue(pose: .holding)
        _ = q.processBatch([.limitReached(80)], pose: .holding, motionSuppressed: false)
        #expect(q.activeReaction == .tinyVictory)

        // Equal importance ignored.
        let equalOut = q.processBatch([.limitReached(85)], pose: .holding, motionSuppressed: false)
        #expect(equalOut == .init())
        #expect(q.activeReaction == .tinyVictory)

        // Lower importance ignored.
        let lowerOut = q.processBatch([.topUpStarted, .chargerConnected], pose: .holding, motionSuppressed: false)
        #expect(lowerOut == .init())
        #expect(q.activeReaction == .tinyVictory)

        // Silent events never interrupt.
        let silentOut = q.processBatch([.topUpCancelled, .chargerDisconnected, .limitApplied(85)], pose: .holding, motionSuppressed: false)
        #expect(silentOut == .init())
        #expect(q.activeReaction == .tinyVictory)

        // Higher importance replaces at 0 ms.
        let higherOut = q.processBatch([.updated(to: "0.9.0")], pose: .holding, motionSuppressed: false)
        #expect(higherOut == .init(startReaction: .systemUpgrade, cancelReaction: true))
        #expect(q.activeReaction == .systemUpgrade)

        // Lower-priority learned during systemUpgrade keeps banner only and does not interrupt systemUpgrade.
        let learnedLower = q.processBatch([.learned(.weekdaysHalfway)], pose: .holding, motionSuppressed: false)
        #expect(learnedLower == .init(startBanner: .weekdaysHalfway))
        #expect(q.activeReaction == .systemUpgrade && q.activeBanner == .weekdaysHalfway)

        // Fresh learned while idle (after both finish) earns its own Eureka.
        q.reactionFinished()
        _ = q.bannerFinished(eligible: true)
        let freshIdle = q.processBatch([.learned(.weekdaysReady)], pose: .holding, motionSuppressed: false)
        #expect(freshIdle == .init(startReaction: .eureka, startBanner: .weekdaysReady))
    }

    @Test func queueLearnedOutrankingRunningReactionRespectsBannerSlot() {
        // Case 1: Banner slot is free -> learned replaces lower-rank running reaction with Eureka + banner together.
        var qFree = ReactionQueue(pose: .holding)
        _ = qFree.processBatch([.topUpCompleted], pose: .holding, motionSuppressed: false)
        #expect(qFree.activeReaction == .victory)
        let replaceOut = qFree.processBatch([.learned(.routineFound)], pose: .holding, motionSuppressed: false)
        #expect(replaceOut == .init(startReaction: .eureka, cancelReaction: true, startBanner: .routineFound))
        #expect(qFree.activeReaction == .eureka && qFree.activeBanner == .routineFound)

        // Case 2: Previous banner still occupies slot -> serialize banner, drop blocked extra Eureka, don't interrupt running reaction!
        var qBusy = ReactionQueue(pose: .holding)
        _ = qBusy.processBatch([.learned(.weekdaysHalfway)], pose: .holding, motionSuppressed: false)
        qBusy.reactionFinished() // Eureka finished, banner still showing for 3 s.
        _ = qBusy.processBatch([.topUpCompleted], pose: .holding, motionSuppressed: false)
        #expect(qBusy.activeReaction == .victory && qBusy.activeBanner == .weekdaysHalfway)

        let blockedLearned = qBusy.processBatch([.learned(.weekdaysReady)], pose: .holding, motionSuppressed: false)
        #expect(blockedLearned == .init())
        #expect(qBusy.activeReaction == .victory)
        #expect(qBusy.activeBanner == .weekdaysHalfway)
        #expect(qBusy.pendingBanners == [.weekdaysReady])

        // When previous banner finishes, queued banner shows without late Eureka.
        qBusy.reactionFinished()
        let nextBanner = qBusy.bannerFinished(eligible: true)
        #expect(nextBanner == .init(startBanner: .weekdaysReady))
        #expect(qBusy.activeReaction == nil)
    }

    @Test func queuePoseChangesAndWarningCancellationRules() {
        // holding <-> charging continues without cancellation.
        var q = ReactionQueue(pose: .holding)
        _ = q.processBatch([.chargerConnected], pose: .holding, motionSuppressed: false)
        #expect(q.poseChanged(to: .charging) == .init())
        #expect(q.activeReaction == .tinyPowerSurge)
        #expect(q.poseChanged(to: .holding) == .init())
        #expect(q.activeReaction == .tinyPowerSurge)

        // Entering hot cancels ANY reaction, including batteryLow.
        #expect(q.poseChanged(to: .hot) == .init(cancelReaction: true))
        #expect(q.activeReaction == nil)

        // Stable hot allows starting a new reaction.
        let inStableHot = q.processBatch([.batteryLow(15)], pose: .hot, motionSuppressed: false)
        #expect(inStableHot == .init(startReaction: .powerStruggle))
        _ = q.poseChanged(to: .low) // entering low keeps powerStruggle!
        #expect(q.activeReaction == .powerStruggle)
        #expect(q.poseChanged(to: .hot) == .init(cancelReaction: true)) // entering hot cancels powerStruggle!
        #expect(q.activeReaction == nil)

        // Entering low cancels any reaction EXCEPT batteryLow.
        var qLow = ReactionQueue(pose: .holding)
        _ = qLow.processBatch([.topUpCompleted], pose: .holding, motionSuppressed: false)
        #expect(qLow.poseChanged(to: .low) == .init(cancelReaction: true))
        #expect(qLow.activeReaction == nil)

        // Simultaneous pose change to hot + new event: pose change cancels old reaction first, then evaluates new event.
        var qSim = ReactionQueue(pose: .holding)
        _ = qSim.processBatch([.updated(to: "0.9.0")], pose: .holding, motionSuppressed: false)
        let simOut = qSim.processBatch([.chargerConnected], pose: .hot, motionSuppressed: false)
        #expect(simOut == .init(startReaction: .tinyPowerSurge, cancelReaction: true))
        #expect(qSim.activeReaction == .tinyPowerSurge && qSim.pose == .hot)
    }

    @Test func queueInterruptionsPreservePendingBannersWithoutReplayingVisibleOne() {
        var q = ReactionQueue(pose: .holding)
        let start = q.processBatch([.learned(.weekdaysHalfway), .learned(.weekdaysReady)], pose: .holding, motionSuppressed: false)
        #expect(start == .init(startReaction: .eureka, startBanner: .weekdaysHalfway))

        // Close panel mid-playback: cancels active reaction & active banner, keeps waiting banner.
        let interrupted = q.interrupt()
        #expect(interrupted == .init(cancelReaction: true, cancelBanner: true))
        #expect(q.activeReaction == nil && q.activeBanner == nil && q.pendingBanners == [.weekdaysReady])

        // Reopen with no new events: shows waiting banner without Eureka, never replays .weekdaysHalfway.
        let reopen = q.processBatch([], pose: .holding, motionSuppressed: false)
        #expect(reopen == .init(startBanner: .weekdaysReady))
        #expect(q.activeReaction == nil && q.activeBanner == .weekdaysReady && q.pendingBanners.isEmpty)
    }

    @Test func queueMotionSuppressionBeforeAndDuringConsumesOpportunityWithoutCatchUp() {
        // Suppressed before: no reaction, banner still starts, opportunity consumed.
        var q = ReactionQueue(pose: .holding)
        let supOut = q.processBatch([.batteryLow(15), .learned(.weekdaysHalfway), .learned(.weekdaysReady)], pose: .low, motionSuppressed: true)
        #expect(supOut == .init(startBanner: .weekdaysHalfway))
        #expect(q.activeReaction == nil && q.pendingBanners == [.weekdaysReady])

        // Exiting suppression does not catch up.
        #expect(q.motionSuppressionChanged(suppressed: false) == .init())
        #expect(q.activeReaction == nil)

        // Turning suppression on mid-reaction ends reaction at once while keeping active banner.
        var qMid = ReactionQueue(pose: .holding)
        _ = qMid.processBatch([.learned(.weekendReady)], pose: .holding, motionSuppressed: false)
        #expect(qMid.activeReaction == .eureka && qMid.activeBanner == .weekendReady)
        let midOut = qMid.motionSuppressionChanged(suppressed: true)
        #expect(midOut == .init(cancelReaction: true))
        #expect(qMid.activeReaction == nil && qMid.activeBanner == .weekendReady)
    }

    @Test func uiHasSingleTakeEventConsumerAndNoCanvasInReactions() throws {
        let uiFolder = Self.repoRoot.appending(path: "Sources/PixelCap/UI")
        let files = try FileManager.default.contentsOfDirectory(at: uiFolder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
        var callCount = 0
        for file in files {
            let source = try String(contentsOf: file, encoding: .utf8)
            if file.lastPathComponent == "VoltReactionView.swift" {
                #expect(!source.contains("Canvas("), "VoltReactionView must animate Shapes, never Canvas")
            }
            // Count actual invocations of takeEvent() (excluding LivePanel forwarding closure `model.takeEvent()`).
            let lines = source.components(separatedBy: .newlines)
            for line in lines where line.contains("takeEvent()") && !line.contains("model.takeEvent()") {
                callCount += 1
            }
        }
        #expect(callCount == 1, "expected exactly one takeEvent() consumer in UI/, found \(callCount)")
    }
}

// MARK: - Live-window Phase 3 UI tests (serialized in AppTests)

extension AppTests {
    private static var phase3DisplayAwake: Bool { !NSScreen.screens.isEmpty && Notifier.ownerCanSee }

    private static var phase3Resources: URL {
        URL(filePath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Resources")
    }

    private final class ReactionHarness: ObservableObject {
        @Published var state: PanelState
        @Published var events = EventQueue()
        @Published var reduceMotion: Bool? = false
        var taken: [VoltEvent] = []
        var reactionLog: [VoltReaction?] = []
        var activeReaction: VoltReaction? = nil
        var shownBanners: [LearningMilestone] = []
        var actionLog: [String] = []

        init(_ state: PanelState) { self.state = state }

        func enqueue(_ event: VoltEvent) {
            events.add(event, at: .now)
        }

        func take() -> VoltEvent? {
            guard let next = events.take(at: .now) else { return nil }
            taken.append(next)
            return next
        }
    }

    private struct ReactionHarnessPanel: View {
        @ObservedObject var harness: ReactionHarness
        var bannerHoldMs: Int = 220
        var landingDelayMs: Int = VoltReaction.landingDelayMs

        var body: some View {
            PanelView(
                state: harness.state,
                actions: PanelActions(select: { harness.actionLog.append($0.rawValue) }),
                events: harness.events,
                takeEvent: { harness.take() },
                reduceMotionOverride: harness.reduceMotion,
                bannerHoldMs: bannerHoldMs,
                landingDelayMs: landingDelayMs,
                onReactionChange: { reaction in
                    harness.activeReaction = reaction
                    harness.reactionLog.append(reaction)
                },
                onBannerStart: { milestone in
                    harness.shownBanners.append(milestone)
                }
            )
        }
    }

    private func reactionTestState(
        pose: Pose = .holding,
        problem: PanelState.Problem? = nil,
        lowPowerMode: Bool = false
    ) -> PanelState {
        let insight = LimitPlanner.explain(history: UsageHistory(), now: .now, calendar: .current)
        let charts = UsageCharts(history: UsageHistory(), now: .now, calendar: .current)
        let battery: BatteryInfo
        let status: StatusLabel
        let temp: Double
        switch pose {
        case .holding:
            battery = BatteryInfo(percent: 85, onAC: true, isCharging: false)
            status = .holding
            temp = 29.5
        case .charging:
            battery = BatteryInfo(percent: 62, onAC: true, isCharging: true)
            status = .charging
            temp = 32.5
        case .low:
            battery = BatteryInfo(percent: 17, onAC: false, isCharging: false)
            status = .onBattery
            temp = 28.5
        case .hot:
            battery = BatteryInfo(percent: 72, onAC: true, isCharging: true)
            status = .charging
            temp = 41.5
        }
        return PanelState(
            battery: battery,
            status: status,
            health: 96,
            cycles: 127,
            temperature: temp,
            mode: .auto,
            limit: 85,
            reason: "80% IS ENOUGH TODAY",
            toppingUp: false,
            launchAtLogin: true,
            problem: problem,
            sceneTime: SceneTime(.night),
            insight: insight,
            charts: charts,
            lowPowerMode: lowPowerMode
        )
    }

    @MainActor
    private func waitForCondition(timeoutMs: Int = 3500, _ condition: @escaping () -> Bool) async -> Bool {
        let steps = max(1, timeoutMs / 15)
        for _ in 0..<steps {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(15))
        }
        return condition()
    }

    @MainActor
    private func clickPanel(_ panel: PanelWindow, x: CGFloat, yFromTop: CGFloat, delayMs: Int = 30) async throws {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try #require(NSEvent.mouseEvent(
                with: type,
                location: NSPoint(x: x, y: 516 - yFromTop),
                modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: panel.windowNumber,
                context: nil,
                eventNumber: 0,
                clickCount: 1,
                pressure: 1
            ))
            panel.sendEvent(event)
            try await Task.sleep(for: .milliseconds(delayMs))
        }
    }

    private func reactionPixels(in image: CGImage, rect: CGRect, target: Motion.RGB, tolerance: Int = 20) -> Int {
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

    @Test(.enabled(if: phase3DisplayAwake)) @MainActor func reactionOpeningDelayReversedOpeningPixelsClickThroughAndCleanup() async throws {
        Art.folder = Self.phase3Resources.appending(path: "Art")
        let visible = try #require(NSScreen.screens.first).visibleFrame
        let icon = NSRect(x: visible.midX, y: visible.maxY, width: 22, height: 22)

        let harness = ReactionHarness(reactionTestState(pose: .holding))
        harness.enqueue(.updated(to: "0.9.0"))
        let panel = PanelWindow(rootView: ReactionHarnessPanel(harness: harness))
        defer { panel.hide(animated: false) }

        let cyan = Glow(.holding).mainRGB
        // Chevron lane on night sky (no cyan in night backdrop at x 60..82, y 58..130).
        let chevronRect = CGRect(x: 60, y: 58, width: 22, height: 72)

        // 1. Reversed opening cancels before landing: never takes event or starts reaction.
        panel.show(below: icon, visible: visible, animated: true)
        let openingPic = try #require(panel.genie?.picture)
        #expect(reactionPixels(in: openingPic, rect: chevronRect, target: cyan) == 0)
        try await Task.sleep(for: .milliseconds(60))
        panel.hide(animated: true)
        let reverseDone = await waitForCondition(timeoutMs: 2500) { panel.genie == nil && !panel.isOpen }
        #expect(reverseDone)
        try await Task.sleep(for: .milliseconds(320))
        #expect(harness.taken.isEmpty && harness.reactionLog.isEmpty)

        // 2. Full animated opening waits 240 ms AFTER landing (session.isLanded), not from click.
        panel.show(below: icon, visible: visible, animated: true)
        let geniePic = try #require(panel.genie?.picture)
        #expect(reactionPixels(in: geniePic, rect: chevronRect, target: cyan) == 0)
        #expect(harness.taken.isEmpty)

        let landed = await waitForCondition(timeoutMs: 2500) { panel.session.isLanded }
        #expect(landed)
        let landedAt = Date()
        // Immediately on landing, 240 ms delay has not elapsed yet -> must not have consumed yet.
        #expect(harness.taken.isEmpty)

        let started = await waitForCondition(timeoutMs: 2500) { harness.activeReaction == .systemUpgrade }
        let waitedMs = Date().timeIntervalSince(landedAt) * 1000
        #expect(started)
        #expect(waitedMs >= 180, "expected >= 240ms landing wait (with margin), got \(waitedMs)ms")
        #expect(harness.taken == [.updated(to: "0.9.0")])

        // Mid-reaction: chevron pixels actually render on screen, and clicks pass through to controls!
        let sawChevrons = await waitForCondition(timeoutMs: 1500) {
            guard let img = panel.picture() else { return false }
            return self.reactionPixels(in: img, rect: chevronRect, target: cyan) > 0
        }
        #expect(sawChevrons)
        try await clickPanel(panel, x: 66, yFromTop: 409) // AUTO
        #expect(harness.actionLog == ["auto"])

        // After 900 ms reaction completes: activeReaction returns to nil and effects unmount completely.
        let finished = await waitForCondition(timeoutMs: 2500) {
            guard harness.activeReaction == nil, let img = panel.picture() else { return false }
            return self.reactionPixels(in: img, rect: chevronRect, target: cyan) == 0
        }
        #expect(finished)

        // 3. Already open and settled: fresh event starts immediately (no 240 ms wait).
        let freshSentAt = Date()
        harness.enqueue(.topUpCompleted)
        let freshStarted = await waitForCondition(timeoutMs: 1500) { harness.activeReaction == .victory }
        #expect(freshStarted)
        #expect(Date().timeIntervalSince(freshSentAt) < 1)
    }

    /// The wait after landing must see what's true when it ends, not when it began.
    @Test(.enabled(if: phase3DisplayAwake)) @MainActor func errorDuringTheOpeningWaitKeepsTheMilestone() async throws {
        Art.folder = Self.phase3Resources.appending(path: "Art")
        let visible = try #require(NSScreen.screens.first).visibleFrame
        let icon = NSRect(x: visible.midX, y: visible.maxY, width: 22, height: 22)
        let harness = ReactionHarness(reactionTestState(pose: .holding))
        harness.enqueue(.learned(.weekdaysReady))
        let panel = PanelWindow(rootView: ReactionHarnessPanel(harness: harness))
        defer { panel.hide(animated: false) }

        panel.show(below: icon, visible: visible, animated: true)
        let landed = await waitForCondition { panel.session.isLanded }
        #expect(landed && harness.taken.isEmpty)
        harness.state = reactionTestState(pose: .holding, problem: .limitNotSet)
        try await Task.sleep(for: .milliseconds(700))
        #expect(harness.taken.isEmpty && harness.reactionLog.isEmpty)

        harness.state = reactionTestState(pose: .holding)
        let shown = await waitForCondition { harness.activeReaction == .eureka }
        #expect(shown)
    }

    @Test(.enabled(if: phase3DisplayAwake)) @MainActor func reactionMidwayPoseSwapsAndWarningCancellations() async throws {
        Art.folder = Self.phase3Resources.appending(path: "Art")
        let visible = try #require(NSScreen.screens.first).visibleFrame
        let icon = NSRect(x: visible.midX, y: visible.maxY, width: 22, height: 22)

        let harness = ReactionHarness(reactionTestState(pose: .holding))
        let panel = PanelWindow(rootView: ReactionHarnessPanel(harness: harness))
        defer { panel.hide(animated: false) }
        panel.show(below: icon, visible: visible, animated: false)
        let landed = await waitForCondition { panel.session.isLanded }
        #expect(landed)

        let cyan = Glow(.holding).mainRGB
        let lime = Glow(.charging).mainRGB
        let chevronRect = CGRect(x: 60, y: 58, width: 22, height: 72)

        // 1. holding -> charging mid-reaction continues on original timeline and recolours immediately to lime!
        harness.enqueue(.updated(to: "0.9.0"))
        let sawCyanChevrons = await waitForCondition(timeoutMs: 1500) {
            guard harness.activeReaction == .systemUpgrade, let img = panel.picture() else { return false }
            return self.reactionPixels(in: img, rect: chevronRect, target: cyan) > 0
        }
        #expect(sawCyanChevrons)

        let startsBeforeSwap = harness.reactionLog.compactMap { $0 }.count
        harness.state = reactionTestState(pose: .charging)
        let sawLimeChevrons = await waitForCondition(timeoutMs: 1500) {
            guard harness.activeReaction == .systemUpgrade, let img = panel.picture() else { return false }
            return self.reactionPixels(in: img, rect: chevronRect, target: lime) > 0
                && self.reactionPixels(in: img, rect: chevronRect, target: cyan) == 0
        }
        #expect(sawLimeChevrons)
        #expect(harness.reactionLog.compactMap { $0 }.count == startsBeforeSwap) // no restart!

        // Wait for finish.
        let upgradeDone = await waitForCondition(timeoutMs: 2500) { harness.activeReaction == nil }
        #expect(upgradeDone)

        // 2. chargerConnected (holding -> charging at ~120 ms) continues without restart.
        harness.state = reactionTestState(pose: .holding)
        try await Task.sleep(for: .milliseconds(30))
        harness.enqueue(.chargerConnected)
        let surgeStarted = await waitForCondition(timeoutMs: 1000) { harness.activeReaction == .tinyPowerSurge }
        #expect(surgeStarted)
        let surgeStarts = harness.reactionLog.compactMap { $0 }.count
        try await Task.sleep(for: .milliseconds(120))
        harness.state = reactionTestState(pose: .charging)
        let surgeDone = await waitForCondition(timeoutMs: 1500) { harness.activeReaction == nil }
        #expect(surgeDone)
        #expect(harness.reactionLog.compactMap { $0 }.count == surgeStarts)

        // 3. Entering hot ends ANY running reaction immediately.
        harness.state = reactionTestState(pose: .holding)
        try await Task.sleep(for: .milliseconds(30))
        harness.enqueue(.topUpCompleted)
        let victoryStarted = await waitForCondition(timeoutMs: 1500) { harness.activeReaction == .victory }
        #expect(victoryStarted)
        harness.state = reactionTestState(pose: .hot)
        let hotCancelled = await waitForCondition(timeoutMs: 1000) { harness.activeReaction == nil }
        #expect(hotCancelled)

        // 4. Entering low ends non-batteryLow reactions, but preserves batteryLow!
        harness.state = reactionTestState(pose: .holding)
        try await Task.sleep(for: .milliseconds(30))
        harness.enqueue(.topUpCompleted)
        let victory2 = await waitForCondition(timeoutMs: 1500) { harness.activeReaction == .victory }
        #expect(victory2)
        harness.state = reactionTestState(pose: .low)
        let lowCancelledVictory = await waitForCondition(timeoutMs: 1000) { harness.activeReaction == nil }
        #expect(lowCancelledVictory)

        harness.state = reactionTestState(pose: .holding)
        try await Task.sleep(for: .milliseconds(30))
        harness.enqueue(.batteryLow(18))
        let struggleStarted = await waitForCondition(timeoutMs: 1500) { harness.activeReaction == .powerStruggle }
        #expect(struggleStarted)
        harness.state = reactionTestState(pose: .low)
        try await Task.sleep(for: .milliseconds(80))
        #expect(harness.activeReaction == .powerStruggle) // NOT cancelled by entering low!
        harness.state = reactionTestState(pose: .hot)
        let hotCancelledStruggle = await waitForCondition(timeoutMs: 1000) { harness.activeReaction == nil }
        #expect(hotCancelledStruggle) // IS cancelled by entering hot!
    }

    @Test(.enabled(if: phase3DisplayAwake)) @MainActor func reactionInterruptionsPriorityReplacementCloseReopenAndSuppression() async throws {
        Art.folder = Self.phase3Resources.appending(path: "Art")
        let visible = try #require(NSScreen.screens.first).visibleFrame
        let icon = NSRect(x: visible.midX, y: visible.maxY, width: 22, height: 22)

        let harness = ReactionHarness(reactionTestState(pose: .holding))
        let panel = PanelWindow(rootView: ReactionHarnessPanel(harness: harness, bannerHoldMs: 250))
        defer { panel.hide(animated: false) }
        panel.show(below: icon, visible: visible, animated: false)
        let landed = await waitForCondition { panel.session.isLanded }
        #expect(landed)

        let cyan = Glow(.holding).mainRGB
        let leftStarRect = CGRect(x: 38, y: 80, width: 46, height: 50)
        let chevronRect = CGRect(x: 60, y: 58, width: 22, height: 72)

        // 1. Mid-reaction priority: equal/lower/silent ignored; higher replaces immediately.
        harness.enqueue(.topUpCompleted) // rank 3, 960 ms
        let victoryUp = await waitForCondition(timeoutMs: 1500) { harness.activeReaction == .victory }
        #expect(victoryUp)
        harness.enqueue(.limitReached(85))     // lower
        harness.enqueue(.topUpCancelled)       // silent
        harness.enqueue(.chargerDisconnected)  // silent
        harness.enqueue(.limitApplied(85))     // silent
        try await Task.sleep(for: .milliseconds(80))
        #expect(harness.activeReaction == .victory)

        harness.enqueue(.updated(to: "0.9.0")) // higher (rank 1)
        let replacedByUpgrade = await waitForCondition(timeoutMs: 1500) { harness.activeReaction == .systemUpgrade }
        #expect(replacedByUpgrade)

        // 2. Opening menu ends reaction at once; events arriving while menu is open wait until closed.
        try await clickPanel(panel, x: 284, yFromTop: 22) // open menu
        let menuStopped = await waitForCondition(timeoutMs: 1500) {
            guard harness.activeReaction == nil, let img = panel.picture() else { return false }
            return self.reactionPixels(in: img, rect: chevronRect, target: cyan) == 0
        }
        #expect(menuStopped)
        harness.enqueue(.limitReached(85))
        try await Task.sleep(for: .milliseconds(80))
        #expect(!harness.taken.contains(.limitReached(85)))

        // 3. Navigate to For the Nerds -> still blocked during slide and on Nerds; plays upon return to Main!
        try await clickPanel(panel, x: 200, yFromTop: 132)
        try await Task.sleep(for: .milliseconds(250))
        #expect(!harness.taken.contains(.limitReached(85)))
        try await clickPanel(panel, x: 20, yFromTop: 19) // Back
        let playedAfterNerds = await waitForCondition(timeoutMs: 2500) {
            harness.taken.contains(.limitReached(85)) && harness.reactionLog.contains(.tinyVictory)
        }
        #expect(playedAfterNerds)
        let tinyDone = await waitForCondition(timeoutMs: 1500) { harness.activeReaction == nil }
        #expect(tinyDone)

        // 4. Error ends reaction immediately and defers new events until cleared.
        harness.enqueue(.topUpCompleted)
        let victoryForError = await waitForCondition(timeoutMs: 1500) {
            guard harness.activeReaction == .victory, let img = panel.picture() else { return false }
            return self.reactionPixels(in: img, rect: leftStarRect, target: cyan) > 0
        }
        #expect(victoryForError)
        harness.state.problem = .limitNotSet
        let errorStopped = await waitForCondition(timeoutMs: 1500) {
            guard harness.activeReaction == nil, let img = panel.picture() else { return false }
            return self.reactionPixels(in: img, rect: leftStarRect, target: cyan) == 0
        }
        #expect(errorStopped)
        harness.enqueue(.topUpStarted)
        try await Task.sleep(for: .milliseconds(80))
        #expect(!harness.taken.contains(.topUpStarted))
        harness.state.problem = nil
        let surgeAfterError = await waitForCondition(timeoutMs: 1500) { harness.taken.contains(.topUpStarted) }
        #expect(surgeAfterError)
        let surgeFinished = await waitForCondition(timeoutMs: 1500) { harness.activeReaction == nil }
        #expect(surgeFinished)

        // 5. Two milestones -> Eureka + first banner together; close panel mid-banner -> second banner survives reopen without Eureka!
        harness.reactionLog.removeAll()
        harness.shownBanners.removeAll()
        harness.enqueue(.learned(.weekdaysHalfway))
        harness.enqueue(.learned(.weekdaysReady))
        let eurekaStarted = await waitForCondition(timeoutMs: 1500) {
            harness.activeReaction == .eureka && harness.shownBanners == [.weekdaysHalfway]
        }
        #expect(eurekaStarted)
        // Animated close: closing Genie picture must show VOLT at rest without effects!
        panel.hide(animated: true)
        let closingPic = try #require(panel.genie?.picture)
        let eurekaStarRect = CGRect(x: 235, y: 70, width: 40, height: 48)
        #expect(reactionPixels(in: closingPic, rect: eurekaStarRect, target: cyan) == 0)
        let closedDone = await waitForCondition(timeoutMs: 2500) { panel.genie == nil && !panel.isOpen && harness.activeReaction == nil }
        #expect(closedDone)

        // Reopen: pending .weekdaysReady displays WITHOUT Eureka, and .weekdaysHalfway is NEVER replayed!
        harness.reactionLog.removeAll()
        panel.show(below: icon, visible: visible, animated: false)
        let reopenedPending = await waitForCondition(timeoutMs: 1500) {
            harness.shownBanners == [.weekdaysHalfway, .weekdaysReady]
        }
        #expect(reopenedPending)
        #expect(harness.reactionLog.compactMap { $0 }.isEmpty)
        let pendingDone = await waitForCondition(timeoutMs: 2000) {
            guard let img = panel.picture() else { return false }
            return self.reactionPixels(in: img, rect: CGRect(x: 4, y: 164, width: 312, height: 1), target: cyan) == 0
        }
        #expect(pendingDone)

        // 6. Low Power Mode & Reduce Motion: before (no reaction, banner still shows, no catch-up) and during (ends immediately).
        harness.reactionLog.removeAll()
        harness.shownBanners.removeAll()
        harness.state.lowPowerMode = true
        try await Task.sleep(for: .milliseconds(30))
        harness.enqueue(.batteryLow(15))
        harness.enqueue(.learned(.weekendHalfway))
        let lpBannerShown = await waitForCondition(timeoutMs: 1500) { harness.shownBanners == [.weekendHalfway] }
        #expect(lpBannerShown)
        #expect(harness.reactionLog.compactMap { $0 }.isEmpty)
        // Turning Low Power Mode off does not catch up.
        harness.state.lowPowerMode = false
        try await Task.sleep(for: .milliseconds(100))
        #expect(harness.reactionLog.compactMap { $0 }.isEmpty)

        // Turning Low Power Mode ON mid-reaction ends it immediately.
        harness.enqueue(.topUpCompleted)
        let victoryBeforeLP = await waitForCondition(timeoutMs: 1500) { harness.activeReaction == .victory }
        #expect(victoryBeforeLP)
        harness.state.lowPowerMode = true
        let lpEndedMid = await waitForCondition(timeoutMs: 1000) { harness.activeReaction == nil }
        #expect(lpEndedMid)
        harness.state.lowPowerMode = false

        // Reduce Motion before: no reaction, banner shows immediately, no catch-up.
        harness.reactionLog.removeAll()
        harness.shownBanners.removeAll()
        harness.reduceMotion = true
        try await Task.sleep(for: .milliseconds(30))
        harness.enqueue(.updated(to: "0.9.1"))
        harness.enqueue(.learned(.weekendReady))
        let rmBannerShown = await waitForCondition(timeoutMs: 1500) { harness.shownBanners == [.weekendReady] }
        #expect(rmBannerShown)
        #expect(harness.reactionLog.compactMap { $0 }.isEmpty)
        harness.reduceMotion = false
        try await Task.sleep(for: .milliseconds(100))
        #expect(harness.reactionLog.compactMap { $0 }.isEmpty)

        // Reduce Motion ON mid-reaction ends it immediately.
        harness.enqueue(.updated(to: "0.9.2"))
        let upgradeBeforeRM = await waitForCondition(timeoutMs: 1500) { harness.activeReaction == .systemUpgrade }
        #expect(upgradeBeforeRM)
        harness.reduceMotion = true
        let rmEndedMid = await waitForCondition(timeoutMs: 1000) { harness.activeReaction == nil }
        #expect(rmEndedMid)
    }
}
