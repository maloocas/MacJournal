import XCTest
@testable import MacJournal

final class GoalCountdownTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }

    private func date(_ month: Int, _ day: Int, hour: Int = 0, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    func testNextDeadlineIncludesAllGoalsDueTodayRegardlessOfTime() throws {
        let morning = Goal(text: "Read", dueDate: date(12, 24, hour: 8))
        let evening = Goal(text: "Write", dueDate: date(12, 24, hour: 22))
        let tomorrow = Goal(text: "Submit", dueDate: date(12, 25))
        let goals = [tomorrow, evening, Goal(text: "Undated"), Goal(text: "Past", dueDate: date(12, 23)), morning]

        let next = try XCTUnwrap(NextGoalDeadline(goals: goals, now: date(12, 24, hour: 17), calendar: calendar))
        XCTAssertEqual(next.dueDate, date(12, 24))
        XCTAssertEqual(next.goals, [evening, morning])

        let following = try XCTUnwrap(NextGoalDeadline(goals: goals, now: date(12, 25), calendar: calendar))
        XCTAssertEqual(following.goals, [tomorrow])
        XCTAssertNil(NextGoalDeadline(goals: goals, now: date(12, 26), calendar: calendar))
    }

    func testNextDeadlineGroupsTheNearestFutureDayAcrossDaylightSaving() throws {
        let first = Goal(text: "Plan", dueDate: date(3, 8))
        let last = Goal(text: "Review", dueDate: date(3, 8, hour: 23, minute: 59))
        let later = Goal(text: "Present", dueDate: date(3, 9))
        let next = try XCTUnwrap(NextGoalDeadline(goals: [later, first, last], now: date(3, 6), calendar: calendar))
        XCTAssertEqual(next.goals, [first, last])
        let remaining = try XCTUnwrap(GoalCountdown(dueDate: next.dueDate, now: date(3, 6), calendar: calendar))
        XCTAssertEqual(remaining.days, 2)
        XCTAssertEqual(remaining.hours, 23)
        XCTAssertEqual(remaining.minutes, 0)
    }

    func testCountsDownToEndOfSelectedDayIgnoringPickerTime() throws {
        let due = date(12, 26, hour: 9, minute: 15)
        let now = date(12, 24, hour: 16, minute: 42).addingTimeInterval(30)
        let remaining = try XCTUnwrap(GoalCountdown(dueDate: due, now: now, calendar: calendar))
        XCTAssertEqual(remaining.days, 2)
        XCTAssertEqual(remaining.hours, 7)
        XCTAssertEqual(remaining.minutes, 18)
    }

    func testOverdueOnlyAtFollowingMidnight() throws {
        let due = date(12, 24)
        let midnight = date(12, 25)
        let remaining = try XCTUnwrap(GoalCountdown(dueDate: due, now: midnight.addingTimeInterval(-1), calendar: calendar))
        XCTAssertEqual(remaining.days, 0)
        XCTAssertEqual(remaining.hours, 0)
        XCTAssertEqual(remaining.minutes, 1)
        XCTAssertNil(GoalCountdown(dueDate: due, now: midnight, calendar: calendar))
        XCTAssertNil(GoalCountdown(dueDate: due, now: date(12, 26), calendar: calendar))
    }

    func testRemainingTimeOnShortAndLongLocalDays() throws {
        for (day, hours) in [(date(3, 8), 23), (date(11, 1), 25)] {
            let remaining = try XCTUnwrap(GoalCountdown(dueDate: day, now: day, calendar: calendar))
            XCTAssertEqual(remaining.days, hours / 24)
            XCTAssertEqual(remaining.hours, hours % 24)
            XCTAssertEqual(remaining.minutes, 0)
        }
    }
}
