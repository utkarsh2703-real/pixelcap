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
    @Published private(set) var daypart = Daypart(at: .now, calendar: .autoupdatingCurrent)

    private var plan: Plan { insight.plan }
    /// A newer version, ready to install.
    @Published private(set) var update: Release?
    @Published private(set) var updating = false

    private let updater = Updater.standard()
    private var nextUpdateCheck = Date.distantPast
    private let stores: Stores
    private let limiter: ChargeLimiting
    private let queue = DispatchQueue(label: "com.pixelcap.limiter")
    private var history: UsageHistory
    private var watcher: PowerSourceWatcher?
    private var lastPlanned = Date.distantPast
    private var lastHealth = Date.distantPast
    private var quitting = false
    private var sceneTimer: Timer?

    init(stores: Stores = .standard, limiter: ChargeLimiting = PowerUILimiter()) {
        self.stores = stores
        self.limiter = limiter
        settings = stores.loadSettings()
        history = stores.loadHistory()
        insight = LimitPlanner.explain(history: history, now: .now, calendar: .current)
        charts = UsageCharts(history: history, now: .now, calendar: .current)
    }

    func start() {
        if stores.isFirstRun, Bundle.main.bundlePath.hasPrefix("/Applications/") {
            try? SMAppService.mainApp.register()
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled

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
        sample(recheck: true)
    }

    /// Picks the backdrop for the current time and wakes up for the next change.
    private func updateScene(now: Date = .now) {
        let calendar = Calendar.autoupdatingCurrent
        let current = Daypart(at: now, calendar: calendar)
        if current != daypart { daypart = current }
        sceneTimer?.invalidate()
        guard let next = Daypart.nextChange(after: now, calendar: calendar) else { return }
        let timer = Timer(fire: next, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateScene() }
        }
        RunLoop.main.add(timer, forMode: .common)
        sceneTimer = timer
    }

    // MARK: Owner's choices

    func select(_ mode: Mode) {
        settings.mode = mode
        if mode == .off { settings.topUp = nil }
        commit()
    }

    func stepManualLimit(_ direction: Int) {
        guard let index = Settings.validLimits.firstIndex(of: settings.manualLimit),
              Settings.validLimits.indices.contains(index + direction)
        else { return }
        try? settings.setManualLimit(Settings.validLimits[index + direction])
        commit()
    }

    func toggleTopUp() {
        settings.topUp = settings.topUp == nil ? TopUp() : nil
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
        updateScene()
        checkForUpdate()
        temperature = BatteryReader.temperature()
        cycles = BatteryReader.cycles()
        refreshHealth()
        guard let now = BatteryReader.battery() else { return }
        let plugChanged = battery?.onAC != now.onAC
        battery = now
        remember(now)

        let topUp = LimitPolicy.advance(settings.topUp, battery: now)
        let topUpEnded = settings.topUp != nil && topUp == nil
        if topUp != settings.topUp {
            settings.topUp = topUp
            save()
        }
        if recheck || plugChanged || topUpEnded || abs(Date.now.timeIntervalSince(lastPlanned)) >= 3600 {
            lastPlanned = .now
            insight = LimitPlanner.explain(history: history, now: .now, calendar: .current, pluggedIn: now.onAC)
            charts = UsageCharts(history: history, now: .now, calendar: .current)
            apply(LimitPolicy.target(settings, planned: plan.limit))
            remindToPlugIn(now)
        }
        if topUpEnded, now.onAC, now.percent >= 100, settings.reminders == true { Notifier.send(.toppedUp) }
    }

    /// Only called with a fresh plan, so the time it mentions is still ahead.
    private func remindToPlugIn(_ battery: BatteryInfo) {
        guard settings.reminders == true, Notifier.ownerCanSee,
              let reminder = Reminder.plugIn(insight, battery: battery, target: LimitPolicy.target(settings, planned: plan.limit),
                                             lastSent: settings.lastPlugInReminder, now: .now, calendar: .current)
        else { return }
        Notifier.send(reminder)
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
        let limiter = limiter
        queue.async {
            var failure: PanelState.Problem?
            if limiter is PowerUILimiter, PowerUILimiter.unsupportedReason() != nil {
                failure = .unsupported
            } else {
                let saved = DispatchQueue.main.sync { self.settings.savedOptimizedCharging }
                do {
                    try LimitApplier.apply(target: target, saved: saved, to: limiter, save: { value in
                        try DispatchQueue.main.sync {
                            self.settings.savedOptimizedCharging = value
                            try self.stores.save(self.settings)
                        }
                    })
                } catch {
                    NSLog("PixelCap: %@", String(describing: error))
                    failure = .limitNotSet
                }
            }
            DispatchQueue.main.async {
                self.problem = failure
                done?()
            }
        }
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
            daypart: daypart,
            insight: insight,
            charts: charts,
            update: updating ? .installing : update.map { .available("\($0.version)") }
        )
    }
}
