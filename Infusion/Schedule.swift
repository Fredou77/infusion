//
//  Schedule.swift
//  Infusion
//

import Foundation

/// A daily time range on selected weekdays. If `endMinutes` is earlier than
/// `startMinutes` the range runs overnight; if both are equal it lasts 24 hours.
struct ScheduleRange: Codable, Identifiable, Equatable {
    var id = UUID()
    var isEnabled = true
    /// Minutes since midnight.
    var startMinutes = 9 * 60
    /// Minutes since midnight.
    var endMinutes = 18 * 60
    /// `Calendar` weekdays: 1 = Sunday … 7 = Saturday. Applies to the day the range starts.
    var weekdays: Set<Int> = [2, 3, 4, 5, 6]

    var isOvernight: Bool { endMinutes <= startMinutes }

    /// Concrete occurrences from yesterday to a week ahead of `date`.
    func occurrences(around date: Date, calendar: Calendar = .current) -> [DateInterval] {
        guard isEnabled, !weekdays.isEmpty else { return [] }
        let today = calendar.startOfDay(for: date)
        var result: [DateInterval] = []
        for offset in -1...7 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  weekdays.contains(calendar.component(.weekday, from: day)),
                  let start = calendar.date(bySettingHour: startMinutes / 60, minute: startMinutes % 60, second: 0, of: day)
            else { continue }
            let endDay: Date? = isOvernight ? calendar.date(byAdding: .day, value: 1, to: day) : day
            guard let endDay,
                  let end = calendar.date(bySettingHour: endMinutes / 60, minute: endMinutes % 60, second: 0, of: endDay),
                  end > start
            else { continue }
            result.append(DateInterval(start: start, end: end))
        }
        return result
    }
}

extension Array where Element == ScheduleRange {
    /// All occurrences of all ranges, with overlapping or touching ones merged.
    func mergedIntervals(around date: Date, calendar: Calendar = .current) -> [DateInterval] {
        let all = flatMap { $0.occurrences(around: date, calendar: calendar) }
            .sorted { $0.start < $1.start }
        var merged: [DateInterval] = []
        for interval in all {
            if let last = merged.last, interval.start <= last.end {
                merged[merged.count - 1] = DateInterval(start: last.start, end: Swift.max(last.end, interval.end))
            } else {
                merged.append(interval)
            }
        }
        return merged
    }

    /// The (merged) range containing `date`, if any.
    func activeInterval(at date: Date, calendar: Calendar = .current) -> DateInterval? {
        mergedIntervals(around: date, calendar: calendar).first { $0.start <= date && date < $0.end }
    }

    /// The occurrence containing `date` that started last, without merging.
    func currentOccurrence(at date: Date, calendar: Calendar = .current) -> DateInterval? {
        flatMap { $0.occurrences(around: date, calendar: calendar) }
            .filter { $0.start <= date && date < $0.end }
            .max { $0.start < $1.start }
    }

    /// The start of the next range after `date`, within a week.
    func nextStart(after date: Date, calendar: Calendar = .current) -> Date? {
        mergedIntervals(around: date, calendar: calendar).first { $0.start > date }?.start
    }
}

enum ScheduleFormat {
    /// "18:00" today, "Mon 09:00" on another day.
    static func moment(_ date: Date, relativeTo now: Date = Date(), calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) {
            return date.formatted(date: .omitted, time: .shortened)
        }
        return date.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }

    static func time(minutes: Int) -> String {
        let date = Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
        return date.formatted(date: .omitted, time: .shortened)
    }
}
