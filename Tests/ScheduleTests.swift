import XCTest
@testable import InfusionSchedule

final class ScheduleTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
        return calendar
    }()

    /// December 2026: the 21st is a Monday.
    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0, month: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    private func range(_ start: Int, _ end: Int, days: Set<Int> = Set(1...7)) -> ScheduleRange {
        ScheduleRange(startMinutes: start * 60, endMinutes: end * 60, weekdays: days)
    }

    private func start(_ ranges: [ScheduleRange], _ date: Date) -> Date? {
        ranges.currentOccurrence(at: date, calendar: calendar)?.start
    }

    // MARK: Ranges

    func testWeekdayRange() {
        let ranges = [ScheduleRange()] // 9:00 → 18:00, Monday to Friday
        XCTAssertNil(ranges.activeInterval(at: date(21, 8, 59), calendar: calendar))
        XCTAssertEqual(ranges.activeInterval(at: date(21, 9), calendar: calendar)?.end, date(21, 18))
        XCTAssertNil(ranges.activeInterval(at: date(21, 18), calendar: calendar))
        XCTAssertNil(ranges.activeInterval(at: date(26, 12), calendar: calendar)) // Saturday
        XCTAssertEqual(ranges.nextStart(after: date(25, 19), calendar: calendar), date(28, 9))
    }

    func testOvernightRangeBelongsToTheDayItStarts() {
        let ranges = [range(22, 6, days: [2])] // Monday night
        XCTAssertNotNil(ranges.activeInterval(at: date(21, 23), calendar: calendar))
        XCTAssertNotNil(ranges.activeInterval(at: date(22, 5), calendar: calendar))
        XCTAssertNil(ranges.activeInterval(at: date(21, 5), calendar: calendar))
        XCTAssertNil(ranges.activeInterval(at: date(22, 23), calendar: calendar))
    }

    func testOverlappingRangesAreMerged() {
        let ranges = [range(9, 13), range(12, 18)]
        XCTAssertEqual(ranges.activeInterval(at: date(21, 10), calendar: calendar)?.end, date(21, 18))
    }

    func testDisabledRangeIsIgnored() {
        var disabled = range(9, 18)
        disabled.isEnabled = false
        XCTAssertNil([disabled].activeInterval(at: date(21, 10), calendar: calendar))
    }

    func testDaylightSavingChange() {
        let ranges = [range(22, 6)]
        // Clocks go back on October 25: the night lasts 9 hours.
        XCTAssertEqual(ranges.activeInterval(at: date(24, 23, month: 10), calendar: calendar)?.duration, 9 * 3600)
        // Clocks go forward on March 29: the night lasts 7 hours.
        XCTAssertEqual(ranges.activeInterval(at: date(28, 23, month: 3), calendar: calendar)?.duration, 7 * 3600)
    }

    // MARK: Tracker

    func testStartAndEnd() {
        let ranges = [range(9, 18)]
        var tracker = ScheduleTracker()
        XCTAssertEqual(tracker.update(start: start(ranges, date(21, 8))), .none)
        XCTAssertEqual(tracker.update(start: start(ranges, date(21, 9))), .started)
        XCTAssertEqual(tracker.update(start: start(ranges, date(21, 15))), .none)
        XCTAssertEqual(tracker.update(start: start(ranges, date(21, 18))), .ended)
    }

    func testMacAsleepFromOneRangeToTheNext() {
        let ranges = [range(9, 18)]
        var tracker = ScheduleTracker()
        XCTAssertEqual(tracker.update(start: start(ranges, date(21, 16))), .started)
        XCTAssertEqual(tracker.update(start: start(ranges, date(22, 9, 30))), .started)
    }

    func testRoundTheClockScheduleStartsAgainEveryDay() {
        let ranges = [range(0, 0)]
        var tracker = ScheduleTracker()
        XCTAssertEqual(tracker.update(start: start(ranges, date(21, 10))), .started)
        XCTAssertEqual(tracker.update(start: start(ranges, date(21, 23, 59))), .none)
        XCTAssertEqual(tracker.update(start: start(ranges, date(22, 0))), .started)
    }

    func testShortRangeInsideALongOne() {
        let ranges = [range(9, 18), range(14, 16)]
        var tracker = ScheduleTracker()
        XCTAssertEqual(tracker.update(start: start(ranges, date(21, 10))), .started)
        XCTAssertEqual(tracker.update(start: start(ranges, date(21, 14))), .started)
        XCTAssertEqual(tracker.update(start: start(ranges, date(21, 16))), .none)
        XCTAssertEqual(tracker.update(start: start(ranges, date(21, 18))), .ended)
    }

    func testEditingTheRangeInProgressIsNotANewOne() {
        var tracker = ScheduleTracker()
        XCTAssertEqual(tracker.update(start: start([range(9, 18)], date(21, 12))), .started)
        XCTAssertEqual(tracker.update(start: start([range(10, 18)], date(21, 12)), rangesWereEdited: true), .none)
        XCTAssertEqual(tracker.update(start: start([range(10, 18)], date(21, 13))), .none)
    }
}
