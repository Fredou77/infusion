//
//  Preferences.swift
//  Infusion
//

import Foundation

@MainActor
final class Preferences: ObservableObject {
    static let shared = Preferences()

    /// Durations offered in the menu and in Settings, in minutes. 0 means "indefinitely".
    static let durationChoices = [0, 5, 10, 15, 30, 60, 120, 300, 480]
    /// Mouse-move intervals offered in Settings, in seconds.
    static let jiggleIntervalChoices = [15, 30, 60, 120, 240]

    private enum Key {
        static let hasLaunchedBefore = "HasLaunchedBefore"
        static let activateOnLaunch = "ActivateOnLaunch"
        static let defaultDuration = "DefaultDuration"
        static let allowDisplaySleep = "AllowDisplaySleep"
        static let jiggleEnabled = "JiggleEnabled"
        static let jiggleInterval = "JiggleInterval"
        static let jiggleDistance = "JiggleDistance"
        static let jiggleOnlyWhenIdle = "JiggleOnlyWhenIdle"
        static let scheduleEnabled = "ScheduleEnabled"
        static let scheduleRanges = "ScheduleRanges"
    }

    private let defaults: UserDefaults

    @Published var hasLaunchedBefore: Bool { didSet { defaults.set(hasLaunchedBefore, forKey: Key.hasLaunchedBefore) } }
    @Published var activateOnLaunch: Bool { didSet { defaults.set(activateOnLaunch, forKey: Key.activateOnLaunch) } }
    /// Minutes Infusion stays on after a click on the icon. 0 = until turned off.
    @Published var defaultDurationMinutes: Int { didSet { defaults.set(defaultDurationMinutes, forKey: Key.defaultDuration) } }
    /// Keep the Mac awake but let the display turn off.
    @Published var allowDisplaySleep: Bool { didSet { defaults.set(allowDisplaySleep, forKey: Key.allowDisplaySleep) } }

    @Published var jiggleEnabled: Bool { didSet { defaults.set(jiggleEnabled, forKey: Key.jiggleEnabled) } }
    @Published var jiggleIntervalSeconds: Int { didSet { defaults.set(jiggleIntervalSeconds, forKey: Key.jiggleInterval) } }
    @Published var jiggleDistance: Int { didSet { defaults.set(jiggleDistance, forKey: Key.jiggleDistance) } }
    @Published var jiggleOnlyWhenIdle: Bool { didSet { defaults.set(jiggleOnlyWhenIdle, forKey: Key.jiggleOnlyWhenIdle) } }

    @Published var scheduleEnabled: Bool { didSet { defaults.set(scheduleEnabled, forKey: Key.scheduleEnabled) } }
    @Published var scheduleRanges: [ScheduleRange] {
        didSet {
            if let data = try? JSONEncoder().encode(scheduleRanges) {
                defaults.set(data, forKey: Key.scheduleRanges)
            }
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            Key.hasLaunchedBefore: false,
            Key.activateOnLaunch: false,
            Key.defaultDuration: 0,
            Key.allowDisplaySleep: false,
            Key.jiggleEnabled: false,
            Key.jiggleInterval: 60,
            Key.jiggleDistance: 1,
            Key.jiggleOnlyWhenIdle: true,
            Key.scheduleEnabled: false,
        ])

        hasLaunchedBefore = defaults.bool(forKey: Key.hasLaunchedBefore)
        activateOnLaunch = defaults.bool(forKey: Key.activateOnLaunch)
        defaultDurationMinutes = defaults.integer(forKey: Key.defaultDuration)
        allowDisplaySleep = defaults.bool(forKey: Key.allowDisplaySleep)
        jiggleEnabled = defaults.bool(forKey: Key.jiggleEnabled)
        jiggleIntervalSeconds = max(5, defaults.integer(forKey: Key.jiggleInterval))
        jiggleDistance = min(20, max(1, defaults.integer(forKey: Key.jiggleDistance)))
        jiggleOnlyWhenIdle = defaults.bool(forKey: Key.jiggleOnlyWhenIdle)
        scheduleEnabled = defaults.bool(forKey: Key.scheduleEnabled)

        if let data = defaults.data(forKey: Key.scheduleRanges),
           let ranges = try? JSONDecoder().decode([ScheduleRange].self, from: data) {
            scheduleRanges = ranges
        } else {
            // A sensible first range: weekdays, 9:00 → 18:00.
            scheduleRanges = [ScheduleRange()]
        }
    }
}

enum DurationFormat {
    /// "Indefinitely", "5 minutes", "1 hour"… localized by the system.
    static func title(minutes: Int) -> String {
        guard minutes > 0 else { return String(localized: "Indefinitely") }
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .full
        formatter.allowedUnits = minutes % 60 == 0 ? [.hour] : [.hour, .minute]
        return formatter.string(from: TimeInterval(minutes * 60)) ?? "\(minutes) min"
    }

    static func shortTitle(seconds: Int) -> String {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .short
        formatter.allowedUnits = seconds % 60 == 0 ? [.minute] : [.minute, .second]
        return formatter.string(from: TimeInterval(seconds)) ?? "\(seconds) s"
    }

    /// Remaining time such as "42 min" or "1 h 05 min".
    static func remaining(_ interval: TimeInterval) -> String {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .abbreviated
        formatter.allowedUnits = interval >= 3600 ? [.hour, .minute] : (interval >= 60 ? [.minute] : [.second])
        return formatter.string(from: max(0, interval.rounded(.up))) ?? ""
    }
}
