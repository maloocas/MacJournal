import XCTest
@testable import MacJournal

final class PlannerEventMouseEditTests: XCTestCase {
    func testMovementSnapsToNearestQuarterHourInEitherDirection() {
        XCTAssertEqual(PlannerEventMouseEdit.quarterHours(forTranslation: 9, pointsPerQuarterHour: 20), 0)
        XCTAssertEqual(PlannerEventMouseEdit.quarterHours(forTranslation: 11, pointsPerQuarterHour: 20), 1)
        XCTAssertEqual(PlannerEventMouseEdit.quarterHours(forTranslation: -11, pointsPerQuarterHour: 20), -1)
        let event = PlannerEvent(date: Date(), title: "Study", startMinute: 540, durationMinutes: 60)
        let moved = PlannerEventMouseEdit.move.applying(to: event, quarterHours: -6)
        XCTAssertEqual(moved.startMinute, 450)
        XCTAssertEqual(moved.durationMinutes, 60)
        XCTAssertEqual(moved.id, event.id)
        XCTAssertEqual(moved.date, event.date)
        XCTAssertEqual(moved.title, event.title)
    }

    func testMovingBeyondDayBoundsKeepsDuration() {
        let event = PlannerEvent(date: Date(), title: "Study", startMinute: 540, durationMinutes: 60)
        let early = PlannerEventMouseEdit.move.applying(to: event, quarterHours: Int.min)
        let late = PlannerEventMouseEdit.move.applying(to: event, quarterHours: Int.max)
        XCTAssertEqual(early.startMinute, 0)
        XCTAssertEqual(early.durationMinutes, 60)
        XCTAssertEqual(late.startMinute, 1380)
        XCTAssertEqual(late.endMinute, 1440)
    }

    func testTopResizePreservesEndAndMinimumDuration() {
        let event = PlannerEvent(date: Date(), title: "Study", startMinute: 540, durationMinutes: 60)
        let longer = PlannerEventMouseEdit.resizeStart.applying(to: event, quarterHours: -2)
        XCTAssertEqual(longer.startMinute, 510)
        XCTAssertEqual(longer.durationMinutes, 90)
        XCTAssertEqual(longer.endMinute, event.endMinute)
        let shortest = PlannerEventMouseEdit.resizeStart.applying(to: event, quarterHours: 96)
        XCTAssertEqual(shortest.startMinute, 585)
        XCTAssertEqual(shortest.durationMinutes, 15)
        XCTAssertEqual(shortest.endMinute, event.endMinute)
    }

    func testBottomResizePreservesStartAndMinimumDuration() {
        let event = PlannerEvent(date: Date(), title: "Study", startMinute: 540, durationMinutes: 30)
        let longer = PlannerEventMouseEdit.resizeEnd.applying(to: event, quarterHours: 2)
        XCTAssertEqual(longer.startMinute, event.startMinute)
        XCTAssertEqual(longer.durationMinutes, 60)
        let shortest = PlannerEventMouseEdit.resizeEnd.applying(to: event, quarterHours: -96)
        XCTAssertEqual(shortest.startMinute, event.startMinute)
        XCTAssertEqual(shortest.durationMinutes, 15)
    }

    func testResizingAtMidnightDoesNotShiftTheAnchoredEdge() {
        let late = PlannerEvent(date: Date(), title: "Late task", startMinute: 1380, durationMinutes: 30)
        let extended = PlannerEventMouseEdit.resizeEnd.applying(to: late, quarterHours: 96)
        XCTAssertEqual(extended.startMinute, 1380)
        XCTAssertEqual(extended.endMinute, 1440)
        let early = PlannerEvent(date: Date(), title: "Early task", startMinute: 15, durationMinutes: 30)
        let expanded = PlannerEventMouseEdit.resizeStart.applying(to: early, quarterHours: -96)
        XCTAssertEqual(expanded.startMinute, 0)
        XCTAssertEqual(expanded.endMinute, 45)
    }

    func testMouseEditedTimingSurvivesSaving() throws {
        let original = PlannerEvent(date: Date(), title: "Study", startMinute: 540, durationMinutes: 30)
        let edited = PlannerEventMouseEdit.resizeEnd.applying(to: original, quarterHours: 3)
        let restored = try JSONDecoder().decode(PlannerEvent.self, from: JSONEncoder().encode(edited))
        XCTAssertEqual(restored.startMinute, 540)
        XCTAssertEqual(restored.durationMinutes, 75)
        XCTAssertEqual(restored.id, original.id)
    }

    func testSyncedTimedEventRemainsMovableAndKeepsExactRemoteSeconds() throws {
        let start = Calendar.current.date(bySettingHour: 9, minute: 7, second: 30, of: Date())!
        let remote = GoogleCalendarEvent(id: "managed-event", title: "Synced", start: start,
                                         end: start.addingTimeInterval(31 * 60 + 15), isAllDay: false,
                                         calendarID: "managed", calendarName: "MacJournal")
        let event = PlannerEvent.fromRemote(remote, id: UUID())
        XCTAssertTrue(event.allowsMouseTimeEditing)
        let moved = PlannerEventMouseEdit.move.applying(to: event, quarterHours: 1)
        XCTAssertEqual(moved.remoteEvent?.start, start.addingTimeInterval(900))
        XCTAssertEqual(moved.remoteEvent?.end, remote.end.addingTimeInterval(900))
        let resized = PlannerEventMouseEdit.resizeEnd.applying(to: moved, quarterHours: 2)
        XCTAssertEqual(resized.remoteEvent?.start, moved.remoteEvent?.start)
        XCTAssertEqual(resized.remoteEvent?.end, remote.end.addingTimeInterval(2700))
        let restored = try JSONDecoder().decode(PlannerEvent.self, from: JSONEncoder().encode(resized))
        XCTAssertEqual(restored, resized)
    }
}
