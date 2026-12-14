import PixelCapCore

/// Pure decision engine for Phase 3 reaction dispatch, priority, pose cancellation,
/// motion suppression, and serialized Phase 2 milestone banners.
struct ReactionQueue: Equatable, Sendable {
    struct Output: Equatable, Sendable {
        var startReaction: VoltReaction? = nil
        var cancelReaction = false
        var startBanner: LearningMilestone? = nil
        var cancelBanner = false
    }

    private(set) var activeReaction: VoltReaction?
    private(set) var activeBanner: LearningMilestone?
    private(set) var pendingBanners: [LearningMilestone] = []
    private(set) var pose: Pose

    init(pose: Pose = .holding) {
        self.pose = pose
    }

    /// Updates pose first; entering hot cancels any reaction, entering low cancels any except batteryLow.
    mutating func poseChanged(to newPose: Pose) -> Output {
        guard newPose != pose else { return Output() }
        pose = newPose
        guard let running = activeReaction else { return Output() }
        let shouldCancel: Bool = switch newPose {
        case .hot: true
        case .low: running != .powerStruggle
        case .holding, .charging: false
        }
        guard shouldCancel else { return Output() }
        activeReaction = nil
        return Output(cancelReaction: true)
    }

    /// Turning Reduce Motion or Low Power Mode on mid-reaction ends the reaction at once.
    mutating func motionSuppressionChanged(suppressed: Bool) -> Output {
        guard suppressed, activeReaction != nil else { return Output() }
        activeReaction = nil
        return Output(cancelReaction: true)
    }

    /// Panel close, menu open, leaving main, or an error clears active playback without dropping pending banners.
    mutating func interrupt() -> Output {
        var out = Output()
        if activeReaction != nil {
            activeReaction = nil
            out.cancelReaction = true
        }
        if activeBanner != nil {
            activeBanner = nil
            out.cancelBanner = true
        }
        return out
    }

    mutating func reactionFinished() {
        activeReaction = nil
    }

    mutating func bannerFinished(eligible: Bool) -> Output {
        activeBanner = nil
        guard eligible, !pendingBanners.isEmpty else { return Output() }
        let next = pendingBanners.removeFirst()
        activeBanner = next
        return Output(startBanner: next)
    }

    /// Evaluates one synchronously drained batch of events when the main panel is eligible.
    mutating func processBatch(_ events: [VoltEvent], pose newPose: Pose, motionSuppressed: Bool) -> Output {
        var out = poseChanged(to: newPose)
        let ordered = events.enumerated()
            .sorted { lhs, rhs in
                let lRank = VoltReaction.eventRank(lhs.element)
                let rRank = VoltReaction.eventRank(rhs.element)
                return lRank != rRank ? lRank < rRank : lhs.offset < rhs.offset
            }
            .map(\.element)

        if motionSuppressed {
            if activeReaction != nil {
                activeReaction = nil
                out.cancelReaction = true
            }
            for event in ordered {
                if case let .learned(milestone) = event {
                    pendingBanners.append(milestone)
                }
            }
            if activeBanner == nil, !pendingBanners.isEmpty {
                let next = pendingBanners.removeFirst()
                activeBanner = next
                out.startBanner = next
            }
            return out
        }

        var winningReaction: VoltReaction?
        var canStartLearnedBannerNow = activeBanner == nil && pendingBanners.isEmpty

        for event in ordered {
            if case let .learned(milestone) = event {
                pendingBanners.append(milestone)
                let eligibleForEureka = canStartLearnedBannerNow
                canStartLearnedBannerNow = false
                if eligibleForEureka, winningReaction == nil, canStart(.eureka) {
                    winningReaction = .eureka
                }
                continue
            }
            guard let reaction = VoltReaction(event: event) else { continue }
            if winningReaction == nil, canStart(reaction) {
                winningReaction = reaction
            }
        }

        if let winner = winningReaction {
            if activeReaction != nil { out.cancelReaction = true }
            activeReaction = winner
            out.startReaction = winner
        }

        if activeBanner == nil, !pendingBanners.isEmpty {
            let next = pendingBanners.removeFirst()
            activeBanner = next
            out.startBanner = next
        }

        return out
    }

    private func canStart(_ reaction: VoltReaction) -> Bool {
        guard let running = activeReaction else { return true }
        return reaction.rank < running.rank
    }
}
