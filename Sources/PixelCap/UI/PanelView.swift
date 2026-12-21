import PixelCapCore
import SwiftUI

/// Everything the panel shows, so it can be drawn without a live app.
struct PanelState {
    enum Problem: String {
        case unsupported = "UNSUPPORTED MACOS VERSION"
        case limitNotSet = "COULDN'T SET LIMIT"
        case helperNotInstalled = "HELPER NOT INSTALLED"
        case loginItem = "COULDN'T CHANGE LOGIN"
        case storage = "COULDN'T SAVE SETTINGS"
        case update = "COULDN'T UPDATE"
        case reminders = "NOTIFICATIONS BLOCKED"
    }

    enum Update: Equatable { case available(String), installing }

    var battery: BatteryInfo?
    var status: StatusLabel?
    var health: Int?
    var cycles: Int?
    var temperature: Double?
    var mode: Mode
    var limit: Int?
    var reason: String
    var toppingUp: Bool
    var launchAtLogin: Bool
    var reminders = false
    var problem: Problem?
    var sceneTime = SceneTime(.night)
    var insight: Insight?
    var charts: UsageCharts?
    var update: Update?
    var findings: UsageFindings? = nil
    var learning: LearningProgress? = nil
    var lowPowerMode = false
    var findingsDate: Date? = nil
    var findingsCalendar: Calendar? = nil
    var minimumManualLimit: Int = LimitPlanner.baseLimit
    /// Explaining the password before macOS asks for it.
    var explainingHelper = false

    var pose: Pose { Pose(battery: battery, temperature: temperature) }
}

struct PanelActions {
    var select: (Mode) -> Void = { _ in }
    var step: (Int) -> Void = { _ in }
    var answerHelper: (Bool) -> Void = { _ in }
    var topUp: () -> Void = {}
    var login: () -> Void = {}
    var reminders: () -> Void = {}
    var retry: () -> Void = {}
    var update: () -> Void = {}
    var quit: () -> Void = {}
}

struct LivePanel: View {
    @ObservedObject var model: AppModel

    var body: some View {
        var state = model.panel
        state.findings = model.findings
        state.learning = model.learning
        state.lowPowerMode = model.lowPowerMode
        return PanelView(
            state: state,
            actions: PanelActions(
                select: model.select,
                step: model.stepManualLimit,
                answerHelper: model.answerHelper,
                topUp: model.toggleTopUp,
                login: model.toggleLaunchAtLogin,
                reminders: model.toggleReminders,
                retry: model.retry,
                update: model.installUpdate,
                quit: { NSApp.terminate(nil) }),
            events: model.events,
            takeEvent: { model.takeEvent() })
    }
}

struct PanelView: View {
    var state: PanelState
    var actions = PanelActions()
    var events = EventQueue()
    var takeEvent: (() -> VoltEvent?)? = nil
    var menuRevealOverride: CGFloat? = nil
    var pageSlideOverride: CGFloat? = nil
    var bannerOverride: (milestone: LearningMilestone, progress: CGFloat)? = nil
    var reactionOverride: ReactionSnapshot? = nil
    var reduceMotionOverride: Bool? = nil
    var fixedWindTick: Int? = nil
    var windowVisibleOverride: Bool? = nil
    var bannerHoldMs: Int = Motion.bannerHoldMs
    var landingDelayMs: Int = VoltReaction.landingDelayMs
    var onReactionChange: ((VoltReaction?) -> Void)? = nil
    var onActiveReactionChange: ((ActiveReaction?) -> Void)? = nil
    var onBannerStart: ((LearningMilestone) -> Void)? = nil
    var onSceneFadeChange: ((Bool) -> Void)? = nil
    @State var menuOpen: Bool
    @State var nerdsOpen: Bool
    @StateObject private var wind: WindClock
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.panelSession) private var session
    @Environment(\.panelLanded) private var panelLanded
    @Environment(\.panelWindowVisible) private var windowVisible
    @Environment(\.meterPhase) private var meterPhase
    @State private var displayedGlow: Glow
    @State private var glowTarget: Pose
    @State private var glowTask: Task<Void, Never>?
    @State private var menuMounted: Bool
    @State private var menuProgress: CGFloat
    @State private var menuTrack: Motion.Track?
    @State private var pageProgress: CGFloat
    @State private var pageTrack: Motion.Track?
    @State private var nerdsEntryID = 0
    @State private var findingsProgressPlayed: Bool
    @State private var reactionQueue: ReactionQueue
    @State private var activeReaction: ActiveReaction?
    @State private var nextReactionID = 0
    @State private var openingGateReady = false
    @State private var openingGateTask: Task<Void, Never>?
    @State private var isDraining = false
    @State private var activeBanner: LearningMilestone?
    @State private var bannerProgress: CGFloat = 0
    @State private var bannerTask: Task<Void, Never>?
    @State private var bannersFinished = 0

    init(
        state: PanelState,
        actions: PanelActions = PanelActions(),
        events: EventQueue = EventQueue(),
        takeEvent: (() -> VoltEvent?)? = nil,
        menuOpen: Bool = false,
        nerdsOpen: Bool = false,
        menuRevealOverride: CGFloat? = nil,
        pageSlideOverride: CGFloat? = nil,
        bannerOverride: (milestone: LearningMilestone, progress: CGFloat)? = nil,
        reactionOverride: ReactionSnapshot? = nil,
        reduceMotionOverride: Bool? = nil,
        fixedWindTick: Int? = nil,
        windowVisibleOverride: Bool? = nil,
        windClock: WindClock? = nil,
        bannerHoldMs: Int = Motion.bannerHoldMs,
        landingDelayMs: Int = VoltReaction.landingDelayMs,
        onReactionChange: ((VoltReaction?) -> Void)? = nil,
        onActiveReactionChange: ((ActiveReaction?) -> Void)? = nil,
        onBannerStart: ((LearningMilestone) -> Void)? = nil,
        onSceneFadeChange: ((Bool) -> Void)? = nil
    ) {
        self.state = state
        self.actions = actions
        self.events = events
        self.takeEvent = takeEvent
        self.menuRevealOverride = menuRevealOverride
        self.pageSlideOverride = pageSlideOverride
        self.bannerOverride = bannerOverride
        self.reactionOverride = reactionOverride
        self.reduceMotionOverride = reduceMotionOverride
        self.fixedWindTick = fixedWindTick
        self.windowVisibleOverride = windowVisibleOverride
        self.bannerHoldMs = bannerHoldMs
        self.landingDelayMs = landingDelayMs
        self.onReactionChange = onReactionChange
        self.onActiveReactionChange = onActiveReactionChange
        self.onBannerStart = onBannerStart
        self.onSceneFadeChange = onSceneFadeChange
        _menuOpen = State(initialValue: menuOpen)
        _nerdsOpen = State(initialValue: nerdsOpen)
        _wind = StateObject(wrappedValue: windClock ?? WindClock())
        _displayedGlow = State(initialValue: Glow(state.pose))
        _glowTarget = State(initialValue: state.pose)
        _menuMounted = State(initialValue: menuOpen || menuRevealOverride != nil)
        _menuProgress = State(initialValue: menuRevealOverride ?? (menuOpen ? 1 : 0))
        _pageProgress = State(initialValue: pageSlideOverride ?? (nerdsOpen ? 1 : 0))
        _findingsProgressPlayed = State(initialValue: nerdsOpen)
        _reactionQueue = State(initialValue: ReactionQueue(pose: state.pose))
    }

    private var glow: Glow { displayedGlow }
    private var adjustable: Bool { state.mode == .manual && !state.toppingUp }
    private var effectiveReduceMotion: Bool { reduceMotionOverride ?? reduceMotion }
    private var motionSuppressed: Bool { effectiveReduceMotion || state.lowPowerMode }

    private func windCondition(windowVisible overrideVisible: Bool? = nil) -> SceneWind.Condition {
        let activePageProgress = pageSlideOverride ?? pageProgress
        let isSliding = pageTrack != nil || (activePageProgress > 0 && activePageProgress < 1)
        let open = session?.window?.isOpen ?? panelLanded
        let visible = overrideVisible ?? windowVisibleOverride ?? windowVisible
        let page = SceneWind.activePage(
            panelOpen: open,
            panelLanded: panelLanded,
            capturingOpen: meterPhase == .capturingOpen,
            windowVisible: visible,
            reduceMotion: effectiveReduceMotion,
            lowPowerMode: state.lowPowerMode,
            nerdsOpen: nerdsOpen,
            isPageSliding: isSliding,
            hasNerds: state.insight != nil
        )
        return SceneWind.Condition(activePage: page, suppressed: motionSuppressed)
    }

    private var displayedReaction: ActiveReaction? {
        guard reactionOverride == nil,
              panelLanded,
              meterPhase != .capturingOpen,
              state.problem == nil,
              !menuOpen,
              !nerdsOpen,
              !motionSuppressed else { return nil }
        return activeReaction
    }

    var body: some View {
        SceneWind.recordEval("panel")
        let currentWind = windCondition()
        return panelWithEventHandlers
            .onAppear {
                session?.windClock = wind
                handleLandingChange(panelLanded)
                wind.update(currentWind)
            }
            .onChange(of: currentWind) { _, updated in
                wind.update(updated)
            }
            .onChange(of: state.lowPowerMode) { _, lowPower in
                handleMotionSuppressionChange(lowPower || effectiveReduceMotion)
            }
            .onChange(of: effectiveReduceMotion) { _, reduced in
                handleMotionSuppressionChange(reduced || state.lowPowerMode)
                guard reduced else { return }
                cancelGlowTransition(resolveTo: state.pose)
                menuTrack = nil
                menuProgress = menuOpen ? 1 : 0
                menuMounted = menuOpen
                pageTrack = nil
                session?.pageSlide = nil
                pageProgress = nerdsOpen ? 1 : 0
            }
            .onDisappear {
                wind.stop()
                cancelOpeningGate()
                cancelGlowTransition(resolveTo: state.pose)
                interruptPlayback()
            }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didChangeOcclusionStateNotification)) { note in
                guard let window = session?.window, note.object as AnyObject? === window else { return }
                let visible = windowVisibleOverride ?? (window.isOpen && window.occlusionState.contains(.visible))
                wind.update(windCondition(windowVisible: visible))
            }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { note in
                guard session?.window == nil || note.object as AnyObject? === session?.window else { return }
                closeMenuImmediately()
            }
            .onReceive(NotificationCenter.default.publisher(for: PanelWindow.didHide)) { note in
                guard session?.window == nil || note.object as AnyObject? === session?.window else { return }
                wind.stop()
                cancelOpeningGate()
                closeMenuImmediately()
                interruptPlayback()
                findingsProgressPlayed = false
                nerdsOpen = false
                pageProgress = 0
                pageTrack = nil
                session?.pageSlide = nil
                cancelGlowTransition(resolveTo: state.pose)
            }
    }

    private var panelWithEventHandlers: some View {
        pageContent
            .frame(width: 320, height: 516)
            .background(Theme.bg)
            .onChange(of: state.pose) { _, newPose in
                transitionGlow(to: newPose)
                apply(reactionQueue.poseChanged(to: newPose))
            }
            .onChange(of: panelLanded) { _, landed in
                handleLandingChange(landed)
            }
            // Tasks see the panel as it was when they began, so what follows them runs from here.
            .onChange(of: openingGateReady) { _, ready in
                if ready { consumeEvents() }
            }
            .onChange(of: bannersFinished) { _, _ in
                apply(reactionQueue.bannerFinished(eligible: canConsumeEvents))
                consumeEvents()
            }
            .onChange(of: events) { _, newEvents in
                guard !newEvents.isEmpty else { return }
                consumeEvents()
            }
            .onChange(of: state.problem) { _, problem in
                if problem != nil {
                    interruptPlayback()
                } else {
                    consumeEvents()
                }
            }
            .onChange(of: menuOpen) { _, open in
                if open {
                    interruptPlayback()
                } else if !menuMounted {
                    consumeEvents()
                }
            }
            .onChange(of: menuMounted) { _, mounted in
                if !mounted { consumeEvents() }
            }
            .onChange(of: nerdsOpen) { _, open in
                if open {
                    interruptPlayback()
                } else if pageProgress == 0 && pageTrack == nil {
                    consumeEvents()
                }
            }
            .onChange(of: pageProgress) { _, progress in
                if progress == 0 && !nerdsOpen && pageTrack == nil { consumeEvents() }
            }
    }

    private var pageContent: some View {
        let activePageProgress = pageSlideOverride ?? pageProgress
        return PageSlide(progress: activePageProgress, nerdsActive: nerdsOpen, hasNerds: state.insight != nil) {
            main
        } nerds: {
            if let insight = state.insight {
                NerdsView(
                    insight: insight,
                    findings: state.findings,
                    learning: state.learning,
                    charts: state.charts,
                    now: state.findingsDate ?? .now,
                    calendar: state.findingsCalendar ?? .current,
                    lowPowerMode: state.lowPowerMode,
                    shouldAnimateProgress: !findingsProgressPlayed,
                    onProgressStarted: { findingsProgressPlayed = true },
                    windClock: wind.lab,
                    windSuppressed: motionSuppressed,
                    fixedWindTick: fixedWindTick
                ) { setNerdsOpen(false) }
                .id(nerdsEntryID)
            }
        }
    }

    private var canConsumeEvents: Bool {
        panelLanded
            && openingGateReady
            && meterPhase != .capturingOpen
            && bannerOverride == nil
            && reactionOverride == nil
            && !nerdsOpen
            && pageProgress == 0
            && pageTrack == nil
            && !menuOpen
            && !menuMounted
            && state.problem == nil
    }

    private func handleLandingChange(_ landed: Bool) {
        if !landed {
            cancelOpeningGate()
            interruptPlayback()
            return
        }
        if motionSuppressed {
            openingGateTask?.cancel()
            openingGateTask = nil
            openingGateReady = true
            consumeEvents()
            return
        }
        if case .openingFill = meterPhase {
            openingGateTask?.cancel()
            openingGateReady = false
            let delay = landingDelayMs
            openingGateTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(delay))
                guard !Task.isCancelled, panelLanded else { return }
                openingGateTask = nil
                openingGateReady = true
            }
        } else {
            openingGateTask?.cancel()
            openingGateTask = nil
            openingGateReady = true
            consumeEvents()
        }
    }

    private func cancelOpeningGate() {
        openingGateTask?.cancel()
        openingGateTask = nil
        openingGateReady = false
    }

    private func handleMotionSuppressionChange(_ suppressed: Bool) {
        apply(reactionQueue.motionSuppressionChanged(suppressed: suppressed))
        guard suppressed else { return }
        if activeBanner != nil {
            var snap = Transaction()
            snap.disablesAnimations = true
            withTransaction(snap) { bannerProgress = 1 }
        }
        if panelLanded && !openingGateReady {
            openingGateTask?.cancel()
            openingGateTask = nil
            openingGateReady = true
            consumeEvents()
        }
    }

    private func consumeEvents() {
        guard canConsumeEvents, !isDraining else { return }
        isDraining = true
        defer { isDraining = false }

        var drained: [VoltEvent] = []
        if let takeEvent {
            while let event = takeEvent() {
                drained.append(event)
            }
        }
        guard !drained.isEmpty || (reactionQueue.activeBanner == nil && !reactionQueue.pendingBanners.isEmpty) else {
            apply(reactionQueue.poseChanged(to: state.pose))
            return
        }
        let out = reactionQueue.processBatch(drained, pose: state.pose, motionSuppressed: motionSuppressed)
        apply(out)
    }

    private func apply(_ out: ReactionQueue.Output) {
        if out.cancelBanner {
            cancelBannerUI()
        }
        if out.cancelReaction && out.startReaction == nil {
            cancelReactionUI()
        }
        if let reaction = out.startReaction {
            nextReactionID += 1
            let active = ActiveReaction(id: nextReactionID, reaction: reaction)
            activeReaction = active
            onReactionChange?(reaction)
            onActiveReactionChange?(active)
        }
        if let milestone = out.startBanner {
            presentBanner(milestone)
        }
    }

    private func interruptPlayback() {
        apply(reactionQueue.interrupt())
        cancelBannerUI()
        cancelReactionUI()
    }

    private func finishReaction(id: Int) {
        guard activeReaction?.id == id else { return }
        activeReaction = nil
        reactionQueue.reactionFinished()
        onReactionChange?(nil)
        onActiveReactionChange?(nil)
    }

    private func cancelReactionUI() {
        guard activeReaction != nil else { return }
        var snap = Transaction()
        snap.disablesAnimations = true
        withTransaction(snap) { activeReaction = nil }
        onReactionChange?(nil)
        onActiveReactionChange?(nil)
    }

    private func presentBanner(_ milestone: LearningMilestone) {
        bannerTask?.cancel()
        activeBanner = milestone
        onBannerStart?(milestone)
        MilestoneBannerView.announce(FindingsCopy.milestoneText(milestone), window: session?.window)
        let instant = motionSuppressed
        let hold = bannerHoldMs
        if instant {
            var snap = Transaction()
            snap.disablesAnimations = true
            withTransaction(snap) { bannerProgress = 1 }
            bannerTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(hold))
                guard !Task.isCancelled, activeBanner == milestone else { return }
                finishBanner()
            }
        } else {
            var snap = Transaction()
            snap.disablesAnimations = true
            withTransaction(snap) { bannerProgress = 0 }
            bannerTask = Task { @MainActor in
                guard !Task.isCancelled, activeBanner == milestone else { return }
                if motionSuppressed {
                    var instantSnap = Transaction()
                    instantSnap.disablesAnimations = true
                    withTransaction(instantSnap) { bannerProgress = 1 }
                    try? await Task.sleep(for: .milliseconds(hold))
                    guard !Task.isCancelled, activeBanner == milestone else { return }
                    finishBanner()
                    return
                }
                withAnimation(Motion.curve(Motion.bannerEnterMs)) {
                    bannerProgress = 1
                }
                try? await Task.sleep(for: .milliseconds(Motion.bannerEnterMs + hold))
                guard !Task.isCancelled, activeBanner == milestone else { return }
                if motionSuppressed {
                    finishBanner()
                } else {
                    withAnimation(Motion.curve(Motion.bannerExitMs)) {
                        bannerProgress = 0
                    } completion: {
                        guard activeBanner == milestone, bannerProgress == 0 else { return }
                        finishBanner()
                    }
                }
            }
        }
    }

    private func finishBanner() {
        bannerTask?.cancel()
        bannerTask = nil
        var snap = Transaction()
        snap.disablesAnimations = true
        withTransaction(snap) {
            activeBanner = nil
            bannerProgress = 0
        }
        bannersFinished += 1
    }

    private func cancelBannerUI() {
        bannerTask?.cancel()
        bannerTask = nil
        guard activeBanner != nil || bannerProgress != 0 else { return }
        var snap = Transaction()
        snap.disablesAnimations = true
        withTransaction(snap) {
            activeBanner = nil
            bannerProgress = 0
        }
    }

    private func setNerdsOpen(_ open: Bool) {
        guard open != nerdsOpen else { return }
        if open && state.insight == nil { return }
        closeMenuImmediately()
        if open {
            interruptPlayback()
            nerdsEntryID += 1
        }
        if effectiveReduceMotion {
            pageTrack = nil
            session?.pageSlide = nil
            nerdsOpen = open
            pageProgress = open ? 1 : 0
            if !open { consumeEvents() }
            return
        }
        let current = pageTrack?.value() ?? Double(pageProgress)
        let target = open ? 1.0 : 0.0
        let remaining = abs(target - current)
        let duration = Motion.seconds(Motion.pageSlideMs) * remaining
        let track = Motion.Track(from: current, to: target, startedAt: .now, duration: duration, linear: true)
        wind.stop()
        pageTrack = track
        session?.pageSlide = (track, open)
        nerdsOpen = open
        withAnimation(Motion.linear(seconds: duration)) {
            pageProgress = CGFloat(target)
        } completion: {
            if (nerdsOpen && pageProgress == 1) || (!nerdsOpen && pageProgress == 0) {
                pageTrack = nil
                session?.pageSlide = nil
                if !nerdsOpen { consumeEvents() }
            }
        }
    }

    private func setMenuOpen(_ open: Bool) {
        guard open != menuOpen else { return }
        if effectiveReduceMotion {
            menuOpen = open
            menuMounted = open
            menuProgress = open ? 1 : 0
            menuTrack = nil
            return
        }
        let current = menuTrack?.value() ?? Double(menuProgress)
        let target = open ? 1.0 : 0.0
        let remaining = abs(target - current)
        let duration = Motion.seconds(open ? Motion.settingsOpenMs : Motion.settingsCloseMs) * remaining
        menuTrack = Motion.Track(from: current, to: target, startedAt: .now, duration: duration)
        if open { menuMounted = true }
        menuOpen = open
        withAnimation(Motion.curve(seconds: duration)) {
            menuProgress = CGFloat(target)
        } completion: {
            if !menuOpen && menuProgress == 0 {
                menuMounted = false
                menuTrack = nil
            } else if menuOpen && menuProgress == 1 {
                menuTrack = nil
            }
        }
    }

    private func closeMenuImmediately() {
        menuOpen = false
        menuMounted = false
        menuProgress = 0
        menuTrack = nil
    }

    private func transitionGlow(to newPose: Pose) {
        guard newPose != glowTarget else { return }
        glowTarget = newPose
        glowTask?.cancel()
        let destination = Glow(newPose)
        let hidden = session?.window?.isOpen == false || session?.meterPhase == .capturingOpen
        if effectiveReduceMotion || hidden || displayedGlow == destination {
            displayedGlow = destination
            glowTask = nil
            return
        }
        let source = displayedGlow
        glowTask = Task { @MainActor in
            for step in 1...Motion.glowSteps {
                try? await Task.sleep(for: .milliseconds(Motion.glowStepMs))
                guard !Task.isCancelled else { return }
                displayedGlow = Glow.stepped(source, to: destination, step: step)
            }
            glowTask = nil
        }
    }

    private func cancelGlowTransition(resolveTo pose: Pose) {
        glowTask?.cancel()
        glowTask = nil
        glowTarget = pose
        displayedGlow = Glow(pose)
    }

    private var main: some View {
        VStack(spacing: 0) {
            header
            SceneView(
                sceneTime: state.sceneTime,
                pose: state.pose,
                lowPowerMode: state.lowPowerMode,
                reduceMotionOverride: reduceMotionOverride,
                reaction: displayedReaction,
                reactionOverride: reactionOverride,
                windClock: wind.rooftop,
                windSuppressed: motionSuppressed,
                fixedWindTick: fixedWindTick,
                onReactionComplete: { finishReaction(id: $0) },
                onFadeChange: onSceneFadeChange
            )
                .overlay(alignment: .bottom) {
                    if state.problem != nil {
                        problemBanner
                    } else if let banner = bannerOverride?.milestone ?? (panelLanded && meterPhase != .capturingOpen && !menuOpen && !nerdsOpen ? activeBanner : nil) {
                        MilestoneBannerView(
                            text: FindingsCopy.milestoneText(banner),
                            progress: bannerOverride?.progress ?? bannerProgress
                        )
                    }
                }
            if state.explainingHelper { helperExplanation } else { VStack(spacing: 0) {
                readout.padding(.top, 5).frame(height: 77)
                BatteryMeter(percent: state.battery?.percent, limit: state.limit, glow: glow)
                note.frame(height: 36)
                stats.frame(height: 42)
                Spacer(minLength: 0)
                ModeTabs(mode: state.mode, glow: glow, select: actions.select)
                ActionButton(toppingUp: state.toppingUp, glow: glow, action: actions.topUp)
                    .disabled(state.mode == .off)
                    .padding(.top, 18)
                    .padding(.bottom, 27)
            }
            .padding(.horizontal, 20) }
        }
        .overlay(alignment: .topTrailing) {
            if menuMounted || menuRevealOverride != nil {
                MenuReveal(progress: menuRevealOverride ?? menuProgress, interactive: menuOpen, onDismiss: { setMenuOpen(false) }) {
                    menuBox
                }
            }
        }
    }

    private var helperExplanation: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("GOING BELOW 80%").font(Theme.font(14, bold: true)).foregroundStyle(glow.main)
            Text("MACOS NORMALLY STOPS AT 80%. TO GO LOWER, PIXELCAP ADDS A SMALL HELPER THAT CAN ONLY SET THE CHARGE LIMIT.")
            Text("MACOS WILL ASK FOR YOUR MAC PASSWORD TO ADD IT. PIXELCAP NEVER SEES THE PASSWORD.")
            Spacer(minLength: 0)
            ActionButton(title: "CONTINUE", toppingUp: false, glow: glow) { actions.answerHelper(true) }
            ActionButton(title: "CANCEL", toppingUp: true, glow: glow) { actions.answerHelper(false) }
        }
        .font(Theme.font(12))
        .foregroundStyle(Theme.text)
        .padding(EdgeInsets(top: 16, leading: 20, bottom: 27, trailing: 20))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Bolt().fill(glow.main).frame(width: 13, height: 18)
            Text("PIXELCAP").font(Theme.font(16, bold: true)).tracking(-1).foregroundStyle(Theme.text)
            Spacer()
            updateButton
            Button { setMenuOpen(!menuOpen) } label: {
                PixelArt(rows: ["##..##..##", "##..##..##"], cell: 3)
                    .foregroundStyle(menuOpen ? glow.main : Theme.textMuted)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(PressDown())
            .accessibilityLabel("More options")
        }
        .padding(.leading, 18)
        .padding(.trailing, 14)
        .frame(height: 44)
    }

    @ViewBuilder private var updateButton: some View {
        switch state.update {
        case let .available(version):
            Button(action: actions.update) { EmptyView() }
                .buttonStyle(FeedbackStyle { hover, press, reduceMotion in
                    let dy = reduceMotion ? 0 : Motion.snap(2 * press)
                    let bg = Motion.RGB.mix(glow.mainRGB, glow.shadeRGB, t: press)
                    Text("UPDATE").font(Theme.font(12, bold: true)).foregroundStyle(Theme.ink)
                        .padding(.horizontal, 8)
                        .frame(height: 28)
                        .background(bg)
                        .overlay {
                            if hover > 0 {
                                Rectangle().strokeBorder(Theme.text.opacity(Double(hover)), lineWidth: 1)
                            }
                        }
                        .offset(y: dy)
                })
                .accessibilityLabel("Update to version \(version)")
                .help("Update to \(version)")
        case .installing:
            Text("UPDATING").font(Theme.font(12)).foregroundStyle(glow.main)
        case nil:
            EmptyView()
        }
    }

    private var menuBox: some View {
        VStack(spacing: 0) {
            PixelToggle(title: "LAUNCH AT LOGIN", isOn: state.launchAtLogin, glow: glow, action: actions.login)
            PixelToggle(title: "REMINDERS", isOn: state.reminders, glow: glow, action: actions.reminders)
            menuItem("FOR THE NERDS") { setNerdsOpen(true) }
            Theme.line.frame(height: 2).padding(.vertical, 4)
            menuItem("QUIT PIXELCAP", action: actions.quit)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(width: 210)
        .background(Theme.bg)
        .padding(2)
        .background(Theme.textMuted)
        .padding(.trailing, 12)
    }

    private func menuItem(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { EmptyView() }
            .buttonStyle(FeedbackStyle { hover, press, reduceMotion in
                let dy = reduceMotion ? 0 : Motion.snap(2 * press)
                Text(title).font(Theme.font(12))
                    .foregroundStyle(MenuRowColors.text(hover: hover, press: press, glow: glow))
                    .offset(y: dy)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: 32)
                    .background(MenuRowColors.background(hover: hover, press: press))
            })
            .accessibilityLabel(title)
    }

    @ViewBuilder private var problemBanner: some View {
        if let problem = state.problem {
            HStack {
                Text(problem.rawValue)
                Spacer()
                if problem != .unsupported {
                    Button(action: actions.retry) {
                        Text("RETRY").underline().frame(height: 32)
                    }
                    .buttonStyle(PressDown())
                }
            }
            .font(Theme.font(12))
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 20)
            .frame(height: 32)
            .background(Theme.red)
        }
    }

    private var readout: some View {
        HStack(spacing: 0) {
            PixelNumber(text: state.battery.map { "\($0.percent)%" } ?? "--", cell: 5)
                .foregroundStyle(Theme.text)
            Spacer(minLength: 8)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 7) {
                    switch state.status {
                    case .holding: PixelArt(rows: ["#.#", "#.#", "#.#"], cell: 4)
                    case .charging: Bolt().frame(width: 9, height: 12)
                    default: EmptyView()
                    }
                    Text(state.status?.rawValue ?? "NO BATTERY").font(Theme.font(state.status == .onBattery || state.status == .pluggedIn ? 12 : 14, bold: true))
                }
                .foregroundStyle(glow.main)
                Text(state.limit.map { "LIMIT \($0)%" } ?? "NO LIMIT").font(Theme.font(12)).foregroundStyle(Theme.textMuted)
            }
            .fixedSize()
        }
    }

    /// Why the limit is what it is, or the controls for changing it.
    private var note: some View {
        HStack(spacing: 4) {
            Text(message).font(Theme.font(12)).foregroundStyle(Theme.textMuted).fixedSize()
            Spacer(minLength: 0)
            if adjustable {
                StepButton(rows: StepButton.minus, label: "Lower limit", glow: glow) { actions.step(-1) }
                    .disabled((state.limit ?? state.minimumManualLimit) <= state.minimumManualLimit)
                StepButton(rows: StepButton.plus, label: "Raise limit", glow: glow) { actions.step(1) }
                    .disabled(state.limit == Settings.validLimits.last)
            }
        }
    }

    private var message: String {
        if state.toppingUp { return "CHARGING TO 100% ONCE" }
        switch state.mode {
        case .auto: return state.reason
        case .manual: return "CHANGE LIMIT"
        case .off: return "MACOS IS IN CHARGE"
        }
    }

    private var stats: some View {
        HStack(alignment: .top) {
            Stat(title: "HEALTH", value: state.health.map { "\($0)%" } ?? "--")
            Spacer()
            Stat(title: "CYCLES", value: state.cycles.map(String.init) ?? "--")
            Spacer()
            Stat(title: "TEMP", value: state.temperature.map { String(format: "%.1f°C", $0) } ?? "--")
        }
    }
}

private struct PageSlide<Main: View, Nerds: View>: View, Animatable {
    var progress: CGFloat
    var nerdsActive: Bool
    var hasNerds: Bool
    @ViewBuilder var main: () -> Main
    @ViewBuilder var nerds: () -> Nerds

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let p = hasNerds ? min(max(Double(progress), 0), 1) : 0
        let slide = Motion.pageSlide(progress: p)
        ZStack {
            if p < 1 {
                main()
                    .frame(width: 320, height: 516)
                    .visualEffect { content, _ in content.offset(x: slide.mainX) }
                    .frame(width: 320, height: 516)
                    .background(Theme.bg)
                    .clipped()
                    .allowsHitTesting(!nerdsActive)
            }
            if hasNerds && (p > 0 || nerdsActive) {
                nerds()
                    .frame(width: 320, height: 516)
                    .visualEffect { content, _ in content.offset(x: slide.nerdsX) }
                    .frame(width: 320, height: 516)
                    .background(Theme.bg)
                    .clipped()
                    .compositingGroup()
                    .opacity(nerdsActive ? max(slide.nerdsOpacity, 0.002) : slide.nerdsOpacity)
                    .allowsHitTesting(nerdsActive)
            }
        }
        .frame(width: 320, height: 516)
        .clipped()
    }
}

private struct MenuReveal<Content: View>: View, Animatable {
    var progress: CGFloat
    var interactive: Bool
    var onDismiss: () -> Void
    @ViewBuilder var content: () -> Content

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let clamped = min(max(progress, 0), 1)
        let revealHeight = Motion.snap(Motion.menuHeight * clamped)
        ZStack(alignment: .topTrailing) {
            Color.black.opacity(Motion.menuDimmerOpacity * Double(clamped))
                .contentShape(Rectangle())
                .onTapGesture(perform: onDismiss)
                .accessibilityHidden(true)
            content()
                .mask(alignment: .top) {
                    Rectangle().frame(height: revealHeight)
                }
        }
        .padding(.top, 44)
        .allowsHitTesting(interactive)
    }
}
