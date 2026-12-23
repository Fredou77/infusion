//
//  InfusionController.swift
//  Infusion
//
//  Central state: on/off, why it is on (click, timer, schedule), and the
//  engines that keep the Mac awake and move the mouse.
//

import AppKit
import Combine

enum ActivationSource {
    case manual
    case timer
    case schedule
}

@MainActor
final class InfusionController: NSObject, ObservableObject {
    static let shared = InfusionController()

    @Published private(set) var isActive = false
    @Published private(set) var source: ActivationSource = .manual
    @Published private(set) var expiryDate: Date?
    @Published private(set) var isSuspended = false

    let prefs = Preferences.shared
    private let sleepPreventer = SleepPreventer()
#if MOUSE
    let jiggler = MouseJiggler()
#endif

    private var heartbeatTimer: Timer?
    private var expiryTimer: Timer?
    private var scheduleTimer: Timer?
    private var scheduleTracker = ScheduleTracker()
    private var knownRanges: [ScheduleRange] = []
    private var cancellables = Set<AnyCancellable>()

    private var sessionIsActive = true
    private var screenIsLocked = false
    private var screensaverIsRunning = false
    private var displayIsAsleep = false

    // MARK: - Lifecycle

    func start() {
        observeSystem()
        knownRanges = prefs.scheduleRanges

        prefs.objectWillChange
            .receive(on: DispatchQueue.main) // values are set once the change has been delivered
            .sink { [weak self] _ in self?.preferencesDidChange() }
            .store(in: &cancellables)

        let timer = Timer(timeInterval: 15, target: self, selector: #selector(scheduleTick), userInfo: nil, repeats: true)
        timer.tolerance = 2
        RunLoop.main.add(timer, forMode: .common)
        scheduleTimer = timer

        evaluateSchedule()
        if prefs.activateOnLaunch && !isActive {
            activate(minutes: prefs.defaultDurationMinutes)
        }
    }

    // MARK: - Turning on and off

    func toggle() {
        if isActive {
            deactivate()
        } else {
            activate(minutes: prefs.defaultDurationMinutes)
        }
    }

    /// 0 minutes = until turned off.
    func activate(minutes: Int) {
        if minutes > 0 {
            activate(until: Date().addingTimeInterval(TimeInterval(minutes * 60)), source: .timer)
        } else {
            activate(until: nil, source: .manual)
        }
    }

    func activate(until date: Date?, source: ActivationSource) {
        expiryTimer?.invalidate()
        expiryTimer = nil
        expiryDate = date
        if let date {
            let timer = Timer(fireAt: date, interval: 0, target: self, selector: #selector(expiryReached), userInfo: nil, repeats: false)
            RunLoop.main.add(timer, forMode: .common)
            expiryTimer = timer
        }
        self.source = source

        if !isActive {
            isActive = true
            startEngines()
        }
        postDistributedState()
    }

    func deactivate() {
        expiryTimer?.invalidate()
        expiryTimer = nil
        expiryDate = nil
        guard isActive else { return }
        isActive = false
        stopEngines()
        postDistributedState()
    }

    @objc private func expiryReached() {
        deactivate()
    }

    // MARK: - Engines

    private func startEngines() {
        updateSleepPreventer()
        heartbeatTimer?.invalidate()
        let timer = Timer(timeInterval: 10, target: self, selector: #selector(heartbeat), userInfo: nil, repeats: true)
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        heartbeatTimer = timer
#if MOUSE
        updateJiggler()
#endif
    }

    private func stopEngines() {
        heartbeatTimer?.invalidate()
        heartbeatTimer = nil
        sleepPreventer.stop()
#if MOUSE
        jiggler.stop()
#endif
    }

    @objc private func heartbeat() {
        guard isActive else { return }
        updateSleepPreventer() // tries again if macOS refused the assertion earlier
        if !isSuspended {
            sleepPreventer.declareUserActivity()
        }
    }

    /// While suspended the Mac stays awake, but the display is free to turn off.
    private func updateSleepPreventer() {
        guard isActive else { return }
        sleepPreventer.start(allowDisplaySleep: prefs.allowDisplaySleep || isSuspended)
    }

#if MOUSE
    private func updateJiggler() {
        jiggler.interval = TimeInterval(prefs.jiggleIntervalSeconds)
        jiggler.distance = CGFloat(prefs.jiggleDistance)
        jiggler.onlyWhenIdle = prefs.jiggleOnlyWhenIdle
        jiggler.isPaused = isSuspended
        if isActive && prefs.jiggleEnabled {
            jiggler.start()
        } else {
            jiggler.stop()
        }
    }
#endif

    private func preferencesDidChange() {
        updateSleepPreventer()
#if MOUSE
        updateJiggler()
#endif
        evaluateSchedule()
    }

    // MARK: - Schedule

    @objc private func scheduleTick() {
        evaluateSchedule()
    }

    /// Acts only on transitions: a range that starts turns Infusion on, leaving it
    /// turns Infusion off if the schedule was what turned it on. Turning Infusion off
    /// by hand inside a range therefore sticks until the next range.
    @objc func evaluateSchedule() {
        let now = Date()
        let edited = prefs.scheduleRanges != knownRanges
        knownRanges = prefs.scheduleRanges
        let start = prefs.scheduleEnabled ? prefs.scheduleRanges.currentOccurrence(at: now)?.start : nil

        switch scheduleTracker.update(start: start, rangesWereEdited: edited) {
        case .started:
            scheduledRangeStarted(at: now)
        case .ended:
            if isActive && source == .schedule {
                deactivate()
            }
        case .none:
            break
        }
        if isActive || prefs.scheduleEnabled {
            objectWillChange.send() // refreshes remaining-time texts
        }
    }

    /// A running timer is only replaced when the range lasts longer than it does.
    private func scheduledRangeStarted(at now: Date) {
        if isActive {
            guard source == .timer, let expiryDate,
                  let end = prefs.scheduleRanges.activeInterval(at: now)?.end,
                  end > expiryDate
            else { return }
        }
        activate(until: nil, source: .schedule)
    }

    // MARK: - Descriptions for the menu and Settings

    var statusDescription: String {
        guard isActive else { return String(localized: "Infusion is off") }
        if isSuspended {
            return String(localized: "Infusion is on (display paused)")
        }
        switch source {
        case .timer:
            if let expiryDate {
                let left = DurationFormat.remaining(expiryDate.timeIntervalSinceNow)
                return String(localized: "Infusion is on — \(left) left")
            }
            return String(localized: "Infusion is on")
        case .schedule:
            let now = Date()
            if let interval = prefs.scheduleRanges.activeInterval(at: now),
               interval.end.timeIntervalSince(now) < 7 * 24 * 3600 {
                let until = ScheduleFormat.moment(interval.end, relativeTo: now)
                return String(localized: "Infusion is on until \(until) (schedule)")
            }
            return String(localized: "Infusion is on (schedule)")
        case .manual:
            return String(localized: "Infusion is on")
        }
    }

    /// Nil when the schedule is off or already explains the current state.
    var scheduleDescription: String? {
        guard prefs.scheduleEnabled else { return nil }
        let now = Date()
        if let interval = prefs.scheduleRanges.activeInterval(at: now) {
            if isActive && source == .schedule { return nil }
            let until = ScheduleFormat.moment(interval.end, relativeTo: now)
            return String(localized: "Scheduled range in progress until \(until)")
        }
        if let next = prefs.scheduleRanges.nextStart(after: now) {
            let when = ScheduleFormat.moment(next, relativeTo: now)
            return String(localized: "Next scheduled range: \(when)")
        }
        return String(localized: "No scheduled range this week")
    }

    // MARK: - System events

    private func observeSystem() {
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(sessionDidResignActive), name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        workspace.addObserver(self, selector: #selector(sessionDidBecomeActive), name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
        workspace.addObserver(self, selector: #selector(displayDidSleep), name: NSWorkspace.screensDidSleepNotification, object: nil)
        workspace.addObserver(self, selector: #selector(displayDidWake), name: NSWorkspace.screensDidWakeNotification, object: nil)
        workspace.addObserver(self, selector: #selector(evaluateSchedule), name: NSWorkspace.didWakeNotification, object: nil)

        // Delivered at once: by default macOS may hold these back for an app in the background.
        let distributed = DistributedNotificationCenter.default()
        distributed.addObserver(self, selector: #selector(screenLocked), name: Notification.Name("com.apple.screenIsLocked"), object: nil, suspensionBehavior: .deliverImmediately)
        distributed.addObserver(self, selector: #selector(screenUnlocked), name: Notification.Name("com.apple.screenIsUnlocked"), object: nil, suspensionBehavior: .deliverImmediately)
        distributed.addObserver(self, selector: #selector(screensaverStarted), name: Notification.Name("com.apple.screensaver.didstart"), object: nil, suspensionBehavior: .deliverImmediately)
        distributed.addObserver(self, selector: #selector(screensaverStopped), name: Notification.Name("com.apple.screensaver.didstop"), object: nil, suspensionBehavior: .deliverImmediately)

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(evaluateSchedule), name: .NSSystemClockDidChange, object: nil)
        center.addObserver(self, selector: #selector(evaluateSchedule), name: .NSCalendarDayChanged, object: nil)
        center.addObserver(self, selector: #selector(evaluateSchedule), name: .NSSystemTimeZoneDidChange, object: nil)
    }

    @objc private func sessionDidResignActive() { sessionIsActive = false; updateSuspension() }
    @objc private func sessionDidBecomeActive() { sessionIsActive = true; updateSuspension() }
    @objc private func screenLocked() { screenIsLocked = true; updateSuspension() }
    @objc private func screenUnlocked() { screenIsLocked = false; updateSuspension() }
    @objc private func screensaverStarted() { screensaverIsRunning = true; updateSuspension() }
    @objc private func screensaverStopped() { screensaverIsRunning = false; updateSuspension() }
    @objc private func displayDidSleep() { displayIsAsleep = true; updateSuspension() }
    @objc private func displayDidWake() { displayIsAsleep = false; updateSuspension() }

    /// Like Caffeine: don't fight the screen saver, the lock screen, another user's
    /// session or a display that was turned off by hand.
    private func updateSuspension() {
        isSuspended = !sessionIsActive || screenIsLocked || screensaverIsRunning || displayIsAsleep
#if MOUSE
        jiggler.isPaused = isSuspended
#endif
        updateSleepPreventer()
    }

    /// Lets scripts and other apps know (same idea as Caffeine's notifications).
    private func postDistributedState() {
        // No userInfo: sandboxed apps may not attach one to distributed notifications.
        let name = isActive ? "com.fredou77.infusion.activation" : "com.fredou77.infusion.deactivation"
        DistributedNotificationCenter.default().postNotificationName(Notification.Name(name), object: nil, userInfo: nil, deliverImmediately: true)
    }
}
