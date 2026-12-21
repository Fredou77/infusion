//
//  ScheduleTracker.swift
//  Infusion
//

import Foundation

/// Remembers which occurrence of the schedule is in progress, so that a new one is
/// noticed even when the previous one was never seen ending (Mac asleep overnight,
/// back-to-back ranges, round-the-clock schedules…).
struct ScheduleTracker {
    enum Change: Equatable {
        case none
        /// A range that had not been seen yet is in progress.
        case started
        /// No range is in progress any more.
        case ended
    }

    private var currentStart: Date?

    /// - Parameters:
    ///   - start: start of the occurrence in progress, nil outside every range.
    ///   - rangesWereEdited: the user just changed the ranges. Moving the start of the
    ///     range in progress must not count as a new one.
    mutating func update(start: Date?, rangesWereEdited: Bool = false) -> Change {
        let previous = currentStart
        currentStart = start
        switch (previous, start) {
        case (nil, nil):
            return .none
        case (nil, _?):
            return .started
        case (_?, nil):
            return .ended
        case let (previous?, start?):
            // An earlier start means a shorter, overlapping range just ended.
            return start > previous && !rangesWereEdited ? .started : .none
        }
    }
}
