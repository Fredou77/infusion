//
//  MouseJiggler.swift
//  Infusion
//
//  Posts a tiny synthetic mouse movement (out and straight back) so that apps
//  watching for user presence (Teams, Slack, remote desktops…) don't go "away".
//  Posting events requires a permission: System & App Protection Override on
//  macOS 27.3 or later, Accessibility before.
//
//  Only in Infusion Plus: the Mac App Store does not allow this use of the permission.
//

#if MOUSE
import AppKit
import CoreGraphics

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
        // Never in the middle of a drag.
        let buttons: [CGMouseButton] = [.left, .right, .center]
        guard !buttons.contains(where: { CGEventSource.buttonState(.combinedSessionState, button: $0) }) else { return }
        if onlyWhenIdle {
            guard Self.systemIdleTime >= interval else { return }
        } else {
            // Someone using the Mac right now doesn't need it: wait for a short rest.
            guard Date().timeIntervalSince(lastJiggle) >= interval, Self.systemIdleTime >= 1 else { return }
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
        lastJiggle = Date()
        DispatchQueue.main.asyncAfter(deadline: .now() + (amount == nil ? 0.03 : 0.15)) {
            // If the pointer is further than we sent it, the user moved it: leave it there.
            guard let current = CGEvent(source: nil)?.location,
                  hypot(current.x - origin.x, current.y - origin.y) <= abs(step) * 1.2 + 1
            else { return }
            Self.postMove(to: origin, source: source)
        }
    }

    /// Seconds since the last keyboard or mouse event in this login session.
    static var systemIdleTime: TimeInterval {
        // kCGAnyInputEventType (~0) is not a named case but C-imported enums accept any raw value.
        guard let anyInput = CGEventType(rawValue: ~0) else { return 0 }
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
    }

    private nonisolated static func postMove(to point: CGPoint, source: CGEventSource?) {
        CGEvent(mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left)?
            .post(tap: .cghidEventTap)
    }
}

enum PostEventPermission {
    private static let requestedKey = "HasRequestedPostEventAccess"

    static var isGranted: Bool { CGPreflightPostEventAccess() }

    /// First time: shows the system prompt. Afterwards: opens the matching Privacy & Security pane
    /// (macOS 27.3 redirects the Accessibility link to System & App Protection Override).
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
#endif
