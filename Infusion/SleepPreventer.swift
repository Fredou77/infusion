//
//  SleepPreventer.swift
//  Infusion
//
//  Same approach as Caffeine: a power-management assertion that blocks idle
//  sleep, plus a "user is active" declaration refreshed every few seconds.
//

import Foundation
import IOKit.pwr_mgt

@MainActor
final class SleepPreventer {
    private var idleAssertionID: IOPMAssertionID = 0
    private var activityAssertionID: IOPMAssertionID = 0
    private(set) var allowsDisplaySleep = false
    private let reason = "Infusion is keeping this Mac awake" as CFString

    var isRunning: Bool { idleAssertionID != 0 }

    func start(allowDisplaySleep: Bool) {
        if isRunning && allowDisplaySleep == allowsDisplaySleep { return }
        let type = allowDisplaySleep
            ? kIOPMAssertionTypePreventUserIdleSystemSleep
            : kIOPMAssertionTypePreventUserIdleDisplaySleep
        var id: IOPMAssertionID = 0
        let result = IOPMAssertionCreateWithName(type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), reason, &id)
        guard result == kIOReturnSuccess else {
            NSLog("Infusion: could not create the idle-sleep assertion (\(result))")
            return
        }
        stop() // the new assertion already holds, so the Mac is never left without one
        idleAssertionID = id
        allowsDisplaySleep = allowDisplaySleep
        declareUserActivity()
    }

    /// Resets the display idle timer, like a key press would (skipped when the display may sleep).
    func declareUserActivity() {
        guard isRunning, !allowsDisplaySleep else { return }
        var id: IOPMAssertionID = 0
        let result = IOPMAssertionDeclareUserActivity(reason, kIOPMUserActiveLocal, &id)
        guard result == kIOReturnSuccess else { return }
        if activityAssertionID != 0 {
            IOPMAssertionRelease(activityAssertionID)
        }
        activityAssertionID = id
    }

    func stop() {
        if idleAssertionID != 0 {
            IOPMAssertionRelease(idleAssertionID)
            idleAssertionID = 0
        }
        if activityAssertionID != 0 {
            IOPMAssertionRelease(activityAssertionID)
            activityAssertionID = 0
        }
    }
}
