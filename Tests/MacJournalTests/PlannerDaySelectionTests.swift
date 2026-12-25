import XCTest
@testable import MacJournal

final class PlannerDaySelectionTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }

    private func date(_ month: Int, _ day: Int, hour: Int = 0, minute: Int = 0, second: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute, second: second))!
    }

    func testMidnightSwitchesToNewDayAndDoesNotRepeat() {
        var selection = PlannerDaySelection(now: date(11, 12, hour: 23, minute: 59, second: 59), calendar: calendar)
        XCTAssertTrue(selection.refresh(now: date(11, 13), calendar: calendar))
        XCTAssertEqual(selection.selectedDate, date(11, 13))
        selection.selectedDate = date(11, 10)
        XCTAssertFalse(selection.refresh(now: date(11, 13, hour: 1), calendar: calendar))
        XCTAssertEqual(selection.selectedDate, date(11, 10))
    }

    func testSameDayActivationPreservesManualDateNavigation() {
        var selection = PlannerDaySelection(now: date(11, 12), calendar: calendar)
        selection.selectedDate = date(11, 15)
        XCTAssertFalse(selection.refresh(now: date(11, 12, hour: 19), calendar: calendar))
        XCTAssertEqual(selection.selectedDate, date(11, 15))
    }

    func testResumingAfterSeveralDaysSwitchesToCurrentDay() {
        var selection = PlannerDaySelection(now: date(11, 12), calendar: calendar)
        selection.selectedDate = date(11, 11)
        XCTAssertTrue(selection.refresh(now: date(11, 16, hour: 9), calendar: calendar))
        XCTAssertEqual(selection.selectedDate, date(11, 16))
    }

    func testRolloverUsesLocalMidnightOnShortAndLongDSTDays() {
        for (month, day, hours) in [(3, 8, 23), (11, 1, 25)] {
            let start = date(month, day)
            let next = calendar.date(byAdding: .day, value: 1, to: start)!
            XCTAssertEqual(next.timeIntervalSince(start), Double(hours * 3600))
            var selection = PlannerDaySelection(now: start, calendar: calendar)
            XCTAssertFalse(selection.refresh(now: next.addingTimeInterval(-1), calendar: calendar))
            XCTAssertEqual(selection.selectedDate, start)
            XCTAssertTrue(selection.refresh(now: next, calendar: calendar))
            XCTAssertEqual(selection.selectedDate, next)
        }
    }
}
