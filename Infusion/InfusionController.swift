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
    let jiggler = MouseJiggler()

    private var heartbeatTimer: Timer?
    private var expiryTimer: Timer?
    private var scheduleTimer: Timer?
    private var wasInsideSchedule = false
    private var cancellables = Set<AnyCancellable>()

    private var sessionIsActive = true
    private var screenIsLocked = false
    private var screensaverIsRunning = false

    // MARK: - Lifecycle

    func start() {
        observeSystem()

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
        sleepPreventer.start(allowDisplaySleep: prefs.allowDisplaySleep)
        heartbeatTimer?.invalidate()
        let timer = Timer(timeInterval: 10, target: self, selector: #selector(heartbeat), userInfo: nil, repeats: true)
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        heartbeatTimer = timer
        updateJiggler()
    }

    private func stopEngines() {
        heartbeatTimer?.invalidate()
        heartbeatTimer = nil
        sleepPreventer.stop()
        jiggler.stop()
    }

    @objc private func heartbeat() {
        guard isActive, !isSuspended else { return }
        sleepPreventer.declareUserActivity()
    }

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

    private func preferencesDidChange() {
        if isActive {
            sleepPreventer.start(allowDisplaySleep: prefs.allowDisplaySleep)
        }
        updateJiggler()
        evaluateSchedule()
    }

    // MARK: - Schedule

    @objc private func scheduleTick() {
        evaluateSchedule()
    }

    /// Acts only on transitions: entering a range turns Infusion on, leaving it
    /// turns Infusion off if the schedule was what turned it on. Turning Infusion off
    /// by hand inside a range therefore sticks until the next range.
    @objc func evaluateSchedule() {
        let inside = prefs.scheduleEnabled && prefs.scheduleRanges.activeInterval(at: Date()) != nil
        if inside && !wasInsideSchedule {
            if !isActive || source == .timer {
                activate(until: nil, source: .schedule)
            }
        } else if !inside && wasInsideSchedule {
            if isActive && source == .schedule {
                deactivate()
            }
        }
        wasInsideSchedule = inside
        objectWillChange.send() // refreshes remaining-time texts
    }

    // MARK: - Descriptions for the menu and Settings

    var statusDescription: String {
        guard isActive else { return String(localized: "Infusion is off") }
        if isSuspended {
            return String(localized: "Infusion is on (paused while the screen is locked)")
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
        workspace.addObserver(self, selector: #selector(evaluateSchedule), name: NSWorkspace.didWakeNotification, object: nil)

        let distributed = DistributedNotificationCenter.default()
        distributed.addObserver(self, selector: #selector(screenLocked), name: Notification.Name("com.apple.screenIsLocked"), object: nil)
        distributed.addObserver(self, selector: #selector(screenUnlocked), name: Notification.Name("com.apple.screenIsUnlocked"), object: nil)
        distributed.addObserver(self, selector: #selector(screensaverStarted), name: Notification.Name("com.apple.screensaver.didstart"), object: nil)
        distributed.addObserver(self, selector: #selector(screensaverStopped), name: Notification.Name("com.apple.screensaver.didstop"), object: nil)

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

    /// Like Caffeine: don't fight the screen saver, the lock screen or another user's session.
    private func updateSuspension() {
        isSuspended = !sessionIsActive || screenIsLocked || screensaverIsRunning
        jiggler.isPaused = isSuspended
    }

    /// Lets scripts and other apps know (same idea as Caffeine's notifications).
    private func postDistributedState() {
        // No userInfo: sandboxed apps may not attach one to distributed notifications.
        let name = isActive ? "com.fredou77.infusion.activation" : "com.fredou77.infusion.deactivation"
        DistributedNotificationCenter.default().postNotificationName(Notification.Name(name), object: nil, userInfo: nil, deliverImmediately: true)
    }
}
