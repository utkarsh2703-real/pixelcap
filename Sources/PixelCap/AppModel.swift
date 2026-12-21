import AppKit
import PixelCapCore
import ServiceManagement

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var settings: Settings
    @Published private(set) var battery: BatteryInfo?
    @Published private(set) var insight: Insight
    @Published private(set) var charts: UsageCharts
    @Published private(set) var cycles: Int?
    @Published private(set) var health: Int?
    @Published private(set) var temperature: Double?
    @Published private(set) var problem: PanelState.Problem?
    @Published private(set) var launchAtLogin = false

    // For the frontend.
    @Published private(set) var findings: UsageFindings
    @Published private(set) var learning: LearningProgress
    @Published private(set) var sceneTime = SceneTime(at: .now, calendar: .autoupdatingCurrent)
    @Published private(set) var lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
    @Published private(set) var events = EventQueue()

    private var plan: Plan { insight.plan }
    /// A newer version, ready to install.
    @Published private(set) var update: Release?
    @Published private(set) var updating = false

    private let updater = Updater.standard()
    private var nextUpdateCheck = Date.distantPast
    private let stores: Stores
    private let limiter: ChargeLimiting
    private let helper: HelperClient?
    private let readBattery: () -> BatteryInfo?
    private let version: AppVersion?
    private let notify: (Reminder) -> Void
    /// Not private, so tests can wait for it.
    let queue = DispatchQueue(label: "com.pixelcap.limiter")
    private var history: UsageHistory
    private var watcher: PowerSourceWatcher?
    private var lastPlanned = Date.distantPast
    private var lastHealth = Date.distantPast
    private var quitting = false
    private var installingHelper = false
    /// Until the first apply, `minimumManualLimit` is only a guess.
    private var knowsMinimum = false
    /// Goes up when the owner changes mode or tops up, so an older request below 80% is dropped.
    private var lowLimitRequest = 0
    /// The limit waiting for the owner's OK, while the panel explains the password.
    @Published private(set) var limitAwaitingHelper: Int?
    /// 80 until macOS is known to allow less. Asked off the main thread, as it can block.
    @Published private(set) var minimumManualLimit = LimitPlanner.baseLimit
    private var pendingHelperLimit: Int?
    private var sceneTimer: Timer?
    private var nextScene: Date?
    private var watch = BatteryWatch()
    /// What macOS last confirmed; the outer nil means nothing yet.
    private var confirmed: Int??
    private var limitFailed = false

    init(stores: Stores = .standard, limiter: ChargeLimiting = PowerUILimiter(), helper: HelperClient? = nil,
         readBattery: @escaping () -> BatteryInfo? = BatteryReader.battery, version: AppVersion? = Updater.standard()?.current,
         notify: @escaping (Reminder) -> Void = Notifier.send) {
        self.stores = stores
        self.limiter = limiter
        self.helper = helper ?? (limiter is PowerUILimiter ? .live : nil)
        self.readBattery = readBattery
        self.version = version
        self.notify = notify
        settings = stores.loadSettings()
        history = stores.loadHistory()
        let insight = LimitPlanner.explain(history: history, now: .now, calendar: .current)
        let findings = UsageFindings(history: history, now: .now, calendar: .current)
        self.insight = insight
        self.findings = findings
        learning = LearningProgress(insight, heavyPeriods: findings.heavyPeriods)
        charts = UsageCharts(history: history, now: .now, calendar: .current)
    }

    func start() {
        if stores.isFirstRun, Bundle.main.bundlePath.hasPrefix("/Applications/") {
            try? SMAppService.mainApp.register()
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
        noteVersion()

        watcher = PowerSourceWatcher { [weak self] in
            MainActor.assumeIsolated { self?.sample() }
        }
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sample() }
        }
        RunLoop.main.add(timer, forMode: .common)
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.sample(recheck: true) }
        }
        for name in [Notification.Name.NSSystemClockDidChange, .NSSystemTimeZoneDidChange] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.sample(recheck: true) }
            }
        }
        NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled }
        }
        sample(recheck: true)
    }

    // MARK: Events

    /// The most important thing that has happened since the last call, for VOLT
    /// to react to. Call it only while the panel is open.
    func takeEvent() -> VoltEvent? {
        guard !events.isEmpty else { return nil }
        return events.take(at: .now)
    }

    private func emit(_ event: VoltEvent) {
        if !quitting { events.add(event, at: .now) }
    }

    private func noteVersion() {
        guard let version, settings.lastVersion != version.description else { return }
        // Settings without a version were saved before PixelCap kept one.
        let updated = settings.lastVersion.flatMap(AppVersion.init).map { $0 < version } ?? !stores.isFirstRun
        settings.lastVersion = version.description
        save()
        if updated { emit(.updated(to: version.description)) }
    }

    /// Each milestone counts once, even if the days behind it later expire.
    private func noteMilestones() {
        let reached = learning.milestones
        let seen = settings.milestones
        let new = reached.filter { seen?.contains($0.rawValue) != true }
        guard seen == nil || !new.isEmpty else { return }
        settings.milestones = (seen ?? []) + new.map(\.rawValue)
        save()
        // The first check only notes what an existing owner had already reached.
        if seen != nil { new.forEach { emit(.learned($0)) } }
    }

    /// Picks the backdrop for the current time and wakes up for the next change.
    private func updateScene(now: Date = .now, catchingUp: Bool = false) {
        let calendar = Calendar.autoupdatingCurrent
        var scene = sceneTime
        scene.update(at: now, calendar: calendar, due: nextScene, catchingUp: catchingUp)
        if scene != sceneTime { sceneTime = scene }
        sceneTimer?.invalidate()
        nextScene = TimeOfDay.nextChange(after: now, calendar: calendar)
        guard let next = nextScene else { return }
        let timer = Timer(fire: next, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateScene() }
        }
        RunLoop.main.add(timer, forMode: .common)
        sceneTimer = timer
    }

    // MARK: Owner's choices

    func select(_ mode: Mode) {
        lowLimitRequest += 1
        pendingHelperLimit = nil
        limitAwaitingHelper = nil
        if problem == .helperNotInstalled { problem = nil }
        settings.mode = mode
        if mode == .off, settings.topUp != nil {
            settings.topUp = nil
            emit(.topUpCancelled)
        }
        commit()
    }

    func stepManualLimit(_ direction: Int) {
        guard !installingHelper,
              let index = Settings.validLimits.firstIndex(of: settings.manualLimit),
              Settings.validLimits.indices.contains(index + direction)
        else { return }
        var next = Settings.validLimits[index + direction]
        if next < minimumManualLimit {
            guard direction > 0, knowsMinimum else { return }
            next = minimumManualLimit // a saved limit this Mac can't set
        }
        if next < LimitPlanner.baseLimit {
            guard let helper else { return }
            applyLowManualLimit(next, helper: helper)
            return
        }
        pendingHelperLimit = nil
        if problem == .helperNotInstalled { problem = nil }
        try? settings.setManualLimit(next)
        commit()
    }

    /// The owner's answer to the explanation. Only a yes brings up macOS's password window.
    func answerHelper(_ agreed: Bool) {
        guard let next = limitAwaitingHelper else { return }
        limitAwaitingHelper = nil
        if agreed, let helper { applyLowManualLimit(next, helper: helper, mayInstall: true) }
    }

    private func applyLowManualLimit(_ next: Int, helper: HelperClient, mayInstall: Bool = false) {
        guard !installingHelper else { return }
        installingHelper = true
        let request = lowLimitRequest
        DispatchQueue.global(qos: .userInitiated).async {
            let ready = helper.status() == .ready
            // The owner may have changed mode since: then don't ask for a password.
            guard DispatchQueue.main.sync(execute: { request == self.lowLimitRequest && !self.quitting }) else {
                return DispatchQueue.main.async { self.installingHelper = false }
            }
            guard ready || mayInstall else {
                return DispatchQueue.main.async {
                    self.installingHelper = false
                    if request == self.lowLimitRequest, self.settings.topUp == nil { self.limitAwaitingHelper = next }
                }
            }
            let result = ready ? .installed : helper.install { request == self.lowLimitRequest && !self.quitting }
            DispatchQueue.main.async {
                self.installingHelper = false
                guard !self.quitting, request == self.lowLimitRequest else { return }
                switch result {
                case .installed:
                    self.pendingHelperLimit = nil
                    guard self.settings.mode == .manual, self.settings.topUp == nil else { return }
                    self.problem = nil
                    try? self.settings.setManualLimit(next)
                    self.commit()
                case .cancelled:
                    self.pendingHelperLimit = nil
                    if self.problem == .helperNotInstalled { self.problem = nil }
                case .failed:
                    self.pendingHelperLimit = next
                    self.problem = .helperNotInstalled
                }
            }
        }
    }

    func toggleTopUp() {
        lowLimitRequest += 1
        limitAwaitingHelper = nil
        settings.topUp = settings.topUp == nil ? TopUp() : nil
        emit(settings.topUp == nil ? .topUpCancelled : .topUpStarted)
        commit()
    }

    func toggleLaunchAtLogin() {
        do {
            if launchAtLogin { try SMAppService.mainApp.unregister() } else { try SMAppService.mainApp.register() }
            problem = nil
        } catch {
            problem = .loginItem
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func toggleReminders() {
        if settings.reminders == true {
            settings.reminders = false
            return save()
        }
        Task {
            if await Notifier.allow() {
                settings.reminders = true
                problem = nil
                save()
            } else {
                problem = .reminders
            }
        }
    }

    func retry() {
        if problem == .update { return installUpdate() }
        if problem == .reminders { return toggleReminders() }
        if problem == .helperNotInstalled {
            guard let helper, minimumManualLimit < LimitPlanner.baseLimit, settings.mode == .manual, settings.topUp == nil else {
                problem = nil
                return
            }
            let target = pendingHelperLimit ?? 75
            problem = nil
            applyLowManualLimit(target, helper: helper, mayInstall: true)
            return
        }
        problem = nil
        commit()
    }

    // MARK: Updates

    /// Once a day, or hourly after a failure such as being offline.
    private func checkForUpdate() {
        guard let updater, update == nil, Date.now >= nextUpdateCheck else { return }
        nextUpdateCheck = .now.addingTimeInterval(86400)
        Task {
            do {
                update = try await updater.check()
            } catch {
                NSLog("PixelCap: update check failed: %@", String(describing: error))
                nextUpdateCheck = .now.addingTimeInterval(3600)
            }
        }
    }

    /// Swaps in the new version and reopens as it.
    func installUpdate() {
        guard let updater, let update, !updating else { return }
        updating = true
        problem = nil
        Task {
            do {
                try await updater.install(update, over: Bundle.main.bundleURL)
                try Updater.reopenAfterQuit(Bundle.main.bundleURL)
                // Not straight from this task: quitting waits for work on the main
                // queue, which can't run until the task has finished.
                RunLoop.main.perform { NSApp.terminate(nil) }
            } catch {
                NSLog("PixelCap: update failed: %@", String(describing: error))
                updating = false
                problem = .update
                // The release may have been replaced; look again next time.
                nextUpdateCheck = .now
            }
        }
    }

    // MARK: Sampling

    /// Records the battery's state and re-checks the limit when something that
    /// matters has changed.
    func sample(recheck: Bool = false) {
        updateScene(catchingUp: recheck)
        checkForUpdate()
        temperature = BatteryReader.temperature()
        cycles = BatteryReader.cycles()
        refreshHealth()
        guard let now = readBattery() else { return }
        let plugChanged = battery?.onAC != now.onAC
        battery = now
        remember(now)

        let topUp = LimitPolicy.advance(settings.topUp, battery: now)
        let topUpEnded = settings.topUp != nil && topUp == nil
        if topUp != settings.topUp {
            settings.topUp = topUp
            save()
        }
        if topUpEnded { emit(now.onAC ? .topUpCompleted : .topUpCancelled) }
        if recheck || plugChanged || topUpEnded || abs(Date.now.timeIntervalSince(lastPlanned)) >= 3600 {
            lastPlanned = .now
            insight = LimitPlanner.explain(history: history, now: .now, calendar: .current, pluggedIn: now.onAC)
            findings = UsageFindings(history: history, now: .now, calendar: .current)
            learning = LearningProgress(insight, heavyPeriods: findings.heavyPeriods)
            noteMilestones()
            charts = UsageCharts(history: history, now: .now, calendar: .current)
            apply(LimitPolicy.target(settings, planned: plan.limit))
            remindToPlugIn(now)
        }
        for event in watch.read(now, limit: LimitPolicy.target(settings, planned: plan.limit)) {
            emit(event)
            if case let .batteryLow(percent) = event, settings.reminders == true { notify(.low(percent)) }
        }
        if topUpEnded, now.onAC, now.percent >= 100, settings.reminders == true { notify(.toppedUp) }
    }

    /// Only called with a fresh plan, so the time it mentions is still ahead.
    private func remindToPlugIn(_ battery: BatteryInfo) {
        guard settings.reminders == true, Notifier.ownerCanSee,
              let reminder = Reminder.plugIn(insight, battery: battery, target: LimitPolicy.target(settings, planned: plan.limit),
                                             lastSent: settings.lastPlugInReminder, now: .now, calendar: .current)
        else { return }
        notify(reminder)
        settings.lastPlugInReminder = .now
        save()
    }

    private func remember(_ battery: BatteryInfo) {
        let before = history
        history.record(percent: battery.percent, onAC: battery.onAC, at: .now, calendar: .current)
        // Skip the writes that would only move the open session's end time.
        if before.sessions != history.sessions || before.days != history.days
            || before.open?.start != history.open?.start || before.open?.endPercent != history.open?.endPercent {
            try? stores.save(history)
        }
    }

    private func refreshHealth() {
        guard Date.now.timeIntervalSince(lastHealth) > 86400 else { return }
        lastHealth = .now
        DispatchQueue.global(qos: .utility).async {
            let value = BatteryReader.health()
            DispatchQueue.main.async { self.health = value }
        }
    }

    // MARK: Applying

    private func commit() {
        save()
        apply(LimitPolicy.target(settings, planned: plan.limit))
    }

    private func save() {
        do { try stores.save(settings) } catch { problem = .storage }
    }

    private func apply(_ target: Int?, then done: (@MainActor () -> Void)? = nil) {
        if quitting && done == nil { return }
        let limiter = limiter, helper = helper
        queue.async {
            let lowest = helper?.isSupported() == true ? Settings.validLimits[0] : LimitPlanner.baseLimit
            var failure: PanelState.Problem?
            if let power = limiter as? PowerUILimiter, PowerUILimiter.unsupportedReason(power.backend) != nil {
                failure = .unsupported
            } else {
                let saved = DispatchQueue.main.sync { self.settings.savedOptimizedCharging }
                do {
                    try LimitApplier.apply(target: target, saved: saved, to: limiter, save: { value in
                        try DispatchQueue.main.sync {
                            var copy = self.settings
                            copy.savedOptimizedCharging = value
                            try self.stores.save(copy)
                            self.settings.savedOptimizedCharging = value
                        }
                    })
                } catch {
                    NSLog("PixelCap: %@", String(describing: error))
                    failure = .limitNotSet
                }
            }
            DispatchQueue.main.async {
                if self.minimumManualLimit != lowest { self.minimumManualLimit = lowest }
                self.knowsMinimum = true
                if failure != nil || self.problem != .helperNotInstalled {
                    self.problem = failure
                }
                self.noteApplied(target, failed: failure != nil)
                done?()
            }
        }
    }

    /// Routine re-checks confirm the same limit again, so only a change counts.
    private func noteApplied(_ target: Int?, failed: Bool) {
        if failed { return limitFailed = true }
        let changed = limitFailed || confirmed.map { $0 != target } ?? false
        (confirmed, limitFailed) = (.some(target), false)
        // Skip limits the owner has already moved on from.
        if changed, target == LimitPolicy.target(settings, planned: plan.limit) { emit(.limitApplied(target)) }
    }

    /// Leaves a safe limit behind, then calls `done`.
    func prepareToQuit(_ done: @escaping @MainActor () -> Void) {
        quitting = true
        try? stores.save(history)
        // An update reopens straight away, so a top up can carry on.
        if !updating { settings.topUp = nil }
        save()
        apply(LimitPolicy.quitTarget(settings), then: done)
    }

    // MARK: Display

    var panel: PanelState {
        let limit = LimitPolicy.target(settings, planned: plan.limit)
        return PanelState(
            battery: battery,
            status: battery.map { StatusLabel(battery: $0, limit: limit) },
            health: health,
            cycles: cycles,
            temperature: temperature,
            mode: settings.mode,
            limit: limit,
            reason: plan.text,
            toppingUp: settings.topUp != nil,
            launchAtLogin: launchAtLogin,
            reminders: settings.reminders == true,
            problem: problem,
            sceneTime: sceneTime,
            insight: insight,
            charts: charts,
            update: updating ? .installing : update.map { .available("\($0.version)") },
            minimumManualLimit: minimumManualLimit,
            explainingHelper: limitAwaitingHelper != nil
        )
    }
}
