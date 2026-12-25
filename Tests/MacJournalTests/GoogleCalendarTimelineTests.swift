import XCTest
@testable import MacJournal

final class GoogleCalendarTimelineTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }

    func testGoogleTimesKeepSecondsInsteadOfSnappingToQuarterHours() throws {
        let start = calendar.date(from: DateComponents(year: 2026, month: 11, day: 13, hour: 9, minute: 7, second: 30))!
        let event = GoogleCalendarEvent(id: "remote", title: "Meeting", start: start, end: start.addingTimeInterval(31 * 60), isAllDay: false)
        let entry = try XCTUnwrap(PlannerTimelineEntry.googleEntry(event, on: start, calendar: calendar))
        XCTAssertEqual(entry.startMinute, 547.5, accuracy: 0.001)
        XCTAssertEqual(entry.endMinute, 578.5, accuracy: 0.001)
        if case .google(let original, _, _) = entry { XCTAssertEqual(original, event) }
        else { XCTFail("Google events must not become editable local planner events") }
    }

    func testOvernightEventClipsToVisibleDayWithoutChangingSource() throws {
        let day = calendar.date(from: DateComponents(year: 2026, month: 11, day: 13))!
        let event = GoogleCalendarEvent(id: "night", title: "Overnight", start: day.addingTimeInterval(-3600), end: day.addingTimeInterval(1800), isAllDay: false)
        let entry = try XCTUnwrap(PlannerTimelineEntry.googleEntry(event, on: day, calendar: calendar))
        XCTAssertEqual(entry.startMinute, 0)
        XCTAssertEqual(entry.endMinute, 30)
        XCTAssertNil(PlannerTimelineEntry.googleEntry(event, on: calendar.date(byAdding: .day, value: 1, to: day)!, calendar: calendar))
        if case .google(let original, _, _) = entry { XCTAssertEqual(original.start, event.start) }
    }

    func testAllDayEventDoesNotEnterTimedGrid() {
        let day = calendar.date(from: DateComponents(year: 2026, month: 11, day: 13))!
        let event = GoogleCalendarEvent(id: "all-day", title: "Holiday", start: day, end: calendar.date(byAdding: .day, value: 1, to: day)!, isAllDay: true)
        XCTAssertNil(PlannerTimelineEntry.googleEntry(event, on: day, calendar: calendar))
    }

    func testFallBackRepeatedHourEventRemainsVisibleWithExactSourceInstants() throws {
        let start = ISO8601DateFormatter().date(from: "2026-11-01T01:45:00-07:00")!
        let end = ISO8601DateFormatter().date(from: "2026-11-01T01:15:00-08:00")!
        let event = GoogleCalendarEvent(id: "fallback", title: "Meeting", start: start, end: end, isAllDay: false)
        let entry = try XCTUnwrap(PlannerTimelineEntry.googleEntry(event, on: start, calendar: calendar))
        XCTAssertGreaterThan(entry.endMinute, entry.startMinute)
        if case .google(let original, _, _) = entry {
            XCTAssertEqual(original.start, start)
            XCTAssertEqual(original.end, end)
        }
    }
    func testMirroredLocalEventProjectsExactTimesAndClipsAcrossDays() throws {
        let day = calendar.date(from: DateComponents(year: 2026, month: 11, day: 13))!
        let start = day.addingTimeInterval(23 * 3600 + 59 * 60 + 30)
        let remote = GoogleCalendarEvent(id: "overnight", title: "Overnight", start: start, end: start.addingTimeInterval(2 * 3600 + 15), isAllDay: false)
        let event = PlannerEvent.fromRemote(remote, id: UUID(), calendar: calendar)
        let firstDay = try XCTUnwrap(PlannerTimelineEntry.localEntry(event, on: day, calendar: calendar))
        XCTAssertEqual(firstDay.startMinute, 1439.5, accuracy: 0.001)
        XCTAssertEqual(firstDay.endMinute, 1440, accuracy: 0.001)
        let nextDay = try XCTUnwrap(PlannerTimelineEntry.localEntry(event, on: calendar.date(byAdding: .day, value: 1, to: day)!, calendar: calendar))
        XCTAssertEqual(nextDay.startMinute, 0, accuracy: 0.001)
        XCTAssertEqual(nextDay.endMinute, 119.75, accuracy: 0.001)
        if case .local(let projected, _, _) = firstDay {
            XCTAssertEqual(projected.remoteEvent, remote)
            XCTAssertEqual(projected.id, event.id)
        } else {
            XCTFail("Mirrored events should remain local planner entries")
        }
    }

    func testMirroredAllDayEventIsNotPlacedInTimedGrid() throws {
        let day = calendar.date(from: DateComponents(year: 2026, month: 11, day: 13))!
        let end = calendar.date(byAdding: .day, value: 3, to: day)!
        let remote = GoogleCalendarEvent(id: "all-day", title: "Trip", start: day, end: end, isAllDay: true)
        let event = PlannerEvent.fromRemote(remote, id: UUID(), calendar: calendar)
        XCTAssertNil(PlannerTimelineEntry.localEntry(event, on: day, calendar: calendar))
        XCTAssertNil(PlannerTimelineEntry.localEntry(event, on: calendar.date(byAdding: .day, value: 2, to: day)!, calendar: calendar))
        XCTAssertEqual(event.remoteEvent, remote)
    }
}
