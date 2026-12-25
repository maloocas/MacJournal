import XCTest
@testable import MacJournal

final class PlannerEventTests: XCTestCase {
    func testSnapsStartDownAndClampsAtDayEnd() {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let event = PlannerEvent(date: date, title: "Task", startMinute: 1439, durationMinutes: 30)
        XCTAssertEqual(event.startMinute, 1410)
        XCTAssertEqual(event.durationMinutes, 30)
        XCTAssertEqual(event.endMinute, 1440)
        XCTAssertEqual(event.date, Calendar.current.startOfDay(for: date))
    }

    func testDurationRoundsUpToQuarterHoursAndBoundsFullDay() {
        let short = PlannerEvent(date: Date(), title: "Short", startMinute: 22, durationMinutes: 1)
        XCTAssertEqual(short.startMinute, 15)
        XCTAssertEqual(short.durationMinutes, 15)
        let long = PlannerEvent(date: Date(), title: "Long", startMinute: 735, durationMinutes: 1441)
        XCTAssertEqual(long.durationMinutes, 1440)
        XCTAssertEqual(long.startMinute, 0)
        XCTAssertEqual(long.endMinute, 1440)
        let extreme = PlannerEvent(date: Date(), title: "Extreme", startMinute: 1439, durationMinutes: Int.max)
        XCTAssertEqual(extreme.durationMinutes, 1440)
        XCTAssertEqual(extreme.startMinute, 0)
    }
    func testNonMultipleDurationRoundsUpAndCodableRoundTripsNormalizedEvent() throws {
        let event = PlannerEvent(date: Date(), title: "Plan", startMinute: 37, durationMinutes: 31)
        XCTAssertEqual(event.startMinute, 30)
        XCTAssertEqual(event.durationMinutes, 45)
        let restored = try JSONDecoder().decode(PlannerEvent.self, from: JSONEncoder().encode(event))
        XCTAssertEqual(restored, event)
    }

    func testPlannerEventsRoundTripInAppData() throws {
        let event = PlannerEvent(date: Date(), title: "Study", startMinute: 600, durationMinutes: 75)
        let appData = AppData(entries: [], config: AppConfig(), plannerEvents: [event])
        let restored = try JSONDecoder().decode(AppData.self, from: JSONEncoder().encode(appData))
        XCTAssertEqual(restored.plannerEvents, [event])

        let oldJSON = """
        {"entries":[],"config":{}}
        """
        let old = try JSONDecoder().decode(AppData.self, from: Data(oldJSON.utf8))
        XCTAssertNil(old.plannerEvents)
    }
    func testRemoteEventProjectionKeepsExactSourceAndRoundTrips() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let start = calendar.date(from: DateComponents(year: 2026, month: 11, day: 13, hour: 9, minute: 7, second: 30))!
        let remote = GoogleCalendarEvent(id: "remote", title: "Meeting", start: start, end: start.addingTimeInterval(31 * 60 + 15), isAllDay: false, calendarID: "managed", calendarName: "Managed")
        let id = UUID()
        let event = PlannerEvent.fromRemote(remote, id: id, calendar: calendar)
        XCTAssertEqual(event.id, id)
        XCTAssertEqual(event.date, calendar.startOfDay(for: start))
        XCTAssertEqual(event.startMinute, 547)
        XCTAssertEqual(event.durationMinutes, 32)
        XCTAssertEqual(event.remoteEvent, remote)

        let restored = try JSONDecoder().decode(PlannerEvent.self, from: JSONEncoder().encode(event))
        XCTAssertEqual(restored, event)

        let legacy = """
        {"id":"\(id.uuidString)","date":0,"title":"Old","startMinute":60,"durationMinutes":30}
        """
        let legacyEvent = try JSONDecoder().decode(PlannerEvent.self, from: Data(legacy.utf8))
        XCTAssertNil(legacyEvent.remoteEvent)
        XCTAssertNil(legacyEvent.checklistItemID)
    }
}
