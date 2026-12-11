//
//  MouseJiggler.swift
//  Infusion
//
//  Posts a tiny synthetic mouse movement (out and straight back) so that apps
//  watching for user presence (Teams, Slack, remote desktops…) don't go "away".
//  Posting events requires the Accessibility permission.
//

import AppKit
import CoreGraphics
import IOKit

@MainActor
final class MouseJiggler: NSObject {
    /// Seconds without movement before Infusion nudges the pointer.
    var interval: TimeInterval = 60
    /// Pixels the pointer travels before coming back.
    var distance: CGFloat = 1
    /// Only move when the user hasn't touched the mouse or keyboard for `interval`.
    var onlyWhenIdle = true
    /// Set while the screen is locked or another user session is active.
    var isPaused = false

    private var timer: Timer?
    private var lastJiggle = Date.distantPast
    private var direction: CGFloat = 1

    var isRunning: Bool { timer != nil }

    func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 5, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    @objc private func tick() {
        guard !isPaused, PostEventPermission.isGranted else { return }
        if onlyWhenIdle {
            guard Self.systemIdleTime >= interval else { return }
        } else {
            guard Date().timeIntervalSince(lastJiggle) >= interval else { return }
        }
        jiggle()
    }

    /// Moves the pointer by `distance` (or the given amount) and puts it back.
    func jiggle(by amount: CGFloat? = nil) {
        guard let origin = CGEvent(source: nil)?.location else { return }
        let step = (amount ?? distance) * direction
        direction = -direction
        let source = CGEventSource(stateID: .hidSystemState)
        Self.postMove(to: CGPoint(x: origin.x + step, y: origin.y + (amount == nil ? 0 : step / 2)), source: source)
        usleep(amount == nil ? 30_000 : 150_000)
        Self.postMove(to: origin, source: source)
        lastJiggle = Date()
    }

    /// Seconds since the last keyboard or mouse event in this login session.
    static var systemIdleTime: TimeInterval {
        // kCGAnyInputEventType (~0) is not a named case but C-imported enums accept any raw value.
        if let anyInput = CGEventType(rawValue: ~0) {
            return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
        }
        return hidIdleTime
    }

    /// Same information read from IOHIDSystem (nanoseconds since the last input event).
    private static var hidIdleTime: TimeInterval {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOHIDSystem"), &iterator) == KERN_SUCCESS else { return 0 }
        defer { IOObjectRelease(iterator) }
        let entry = IOIteratorNext(iterator)
        guard entry != 0 else { return 0 }
        defer { IOObjectRelease(entry) }
        var properties: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(entry, &properties, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let dictionary = properties?.takeRetainedValue() as? [String: Any],
              let nanoseconds = dictionary["HIDIdleTime"] as? NSNumber
        else { return 0 }
        return TimeInterval(nanoseconds.uint64Value) / 1_000_000_000
    }

    private nonisolated static func postMove(to point: CGPoint, source: CGEventSource?) {
        CGEvent(mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left)?
            .post(tap: .cghidEventTap)
    }
}

enum PostEventPermission {
    private static let requestedKey = "HasRequestedPostEventAccess"

    static var isGranted: Bool { CGPreflightPostEventAccess() }

    /// First time: shows the system prompt. Afterwards: opens Privacy & Security › Accessibility.
    static func request() {
        guard !isGranted else { return }
        let defaults = UserDefaults.standard
        if !defaults.bool(forKey: requestedKey) {
            defaults.set(true, forKey: requestedKey)
            _ = CGRequestPostEventAccess()
        } else {
            openSystemSettings()
        }
    }

    static func openSystemSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}
