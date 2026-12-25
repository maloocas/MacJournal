import Foundation
import XCTest
@testable import MacJournal

final class GoogleCalendarAPITests: XCTestCase {
    override func setUp() {
        super.setUp()
        CalendarURLProtocol.calendarListBody = #"{"items":[{"id":"primary","summary":"Primary calendar","accessRole":"owner","selected":true}]}"#
    }

    func testPagesRecurringInstancesSkipsCancelledDuplicatesAndPreservesExactTimes() async throws {
        let protocolStub = CalendarURLProtocol.self
        protocolStub.handler = { request in
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-token")
            let pageToken = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "pageToken" })?.value
            if pageToken == nil {
                return Self.response(request, status: 200, body: #"{"items":[{"id":"recurring_1","summary":"First","start":{"dateTime":"2026-05-12T09:15:30.125-07:00"},"end":{"dateTime":"2026-05-12T10:00:00-07:00"}},{"id":"cancelled","summary":"Should be removed","start":{"dateTime":"2026-05-12T10:00:00Z"},"end":{"dateTime":"2026-05-12T11:00:00Z"}},{"id":"overlap","start":{"dateTime":"2026-05-12T10:00:00Z"},"end":{"dateTime":"2026-05-12T11:00:00Z"}}],"nextPageToken":"next"}"#)
            }
            return Self.response(request, status: 200, body: #"{"items":[{"id":"recurring_1","summary":"Updated title","start":{"dateTime":"2026-05-12T09:15:30.125-07:00"},"end":{"dateTime":"2026-05-12T10:00:00-07:00"}},{"id":"cancelled","status":"cancelled"},{"id":"recurring_2","start":{"dateTime":"2026-05-12T12:00:00+02:00"},"end":{"dateTime":"2026-05-12T12:30:00+02:00"},"location":"Office","description":"Details","htmlLink":"https://calendar.google.com/event"}]}"#)
        }
        let calendar = Self.calendar("America/Los_Angeles")
        let events = try await Self.api(protocolStub).fetchDay(accessToken: "test-token", day: Self.date(calendar, 2026, 5, 12), calendar: calendar).events
        XCTAssertEqual(events.map(\.id), [Self.eventID("overlap"), Self.eventID("recurring_2"), Self.eventID("recurring_1")])
        let recurring = events.first(where: { $0.id == Self.eventID("recurring_1") })!
        let secondInstance = events.first(where: { $0.id == Self.eventID("recurring_2") })!
        XCTAssertEqual(recurring.title, "Updated title")
        let utcDay = Self.date(Self.calendar("UTC"), 2026, 5, 12).timeIntervalSince1970
        XCTAssertEqual(recurring.start.timeIntervalSince1970, utcDay + 16 * 3600 + 15 * 60 + 30.125, accuracy: 0.001)
        XCTAssertEqual(secondInstance.start.timeIntervalSince1970, utcDay + 10 * 3600, accuracy: 0.001)
        XCTAssertEqual(secondInstance.title, "Untitled event")
        XCTAssertEqual(secondInstance.location, "Office")
        XCTAssertEqual(secondInstance.details, "Details")
        XCTAssertEqual(secondInstance.htmlLink?.absoluteString, "https://calendar.google.com/event")
    }

    func testPageFailureRejectsPartialResults() async {
        CalendarURLProtocol.handler = { request in
            let token = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "pageToken" })?.value
            if token == nil { return Self.response(request, status: 200, body: #"{"items":[{"id":"one","start":{"dateTime":"2026-05-12T09:00:00Z"},"end":{"dateTime":"2026-05-12T10:00:00Z"}}],"nextPageToken":"broken"}"#) }
            return Self.response(request, status: 503, body: "secret server text")
        }
        do {
            _ = try await Self.api(CalendarURLProtocol.self).fetchDay(accessToken: "secret-token", day: Date(), calendar: Self.calendar("UTC"))
            XCTFail("Expected later-page failure")
        } catch let error as GoogleCalendarAPIError {
            XCTAssertEqual(error.localizedDescription, "Google Calendar request failed (HTTP 503).")
            XCTAssertFalse(error.localizedDescription.contains("secret"))
        } catch { XCTFail("Unexpected error: \(error)") }
    }

    func testRepeatedPageTokenFailsInsteadOfReturningPartialResults() async {
        CalendarURLProtocol.handler = { request in
            let token = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "pageToken" })?.value
            return Self.response(request, status: 200, body: token == nil
                ? #"{"items":[],"nextPageToken":"repeat"}"#
                : #"{"items":[],"nextPageToken":"repeat"}"#)
        }
        do {
            _ = try await Self.api(CalendarURLProtocol.self).fetchDay(accessToken: "token", day: Date(), calendar: Self.calendar("UTC"))
            XCTFail("Expected pagination cycle")
        } catch let error as GoogleCalendarAPIError {
            guard case .paginationCycle = error else { return XCTFail("Unexpected error: \(error)") }
        } catch { XCTFail("Unexpected error: \(error)") }
    }

    func testAllDayExclusiveEndAndOvernightIntersection() async throws {
        CalendarURLProtocol.handler = { request in
            Self.response(request, status: 200, body: #"{"items":[{"id":"two-day","start":{"date":"2026-05-11"},"end":{"date":"2026-05-13"}},{"id":"ended-today","start":{"date":"2026-05-11"},"end":{"date":"2026-05-12"}},{"id":"overnight","start":{"dateTime":"2026-05-11T23:30:00-07:00"},"end":{"dateTime":"2026-05-12T00:30:00-07:00"}},{"id":"ends-midnight","start":{"dateTime":"2026-05-11T22:00:00-07:00"},"end":{"dateTime":"2026-05-12T00:00:00-07:00"}}]}"#)
        }
        let calendar = Self.calendar("America/Los_Angeles")
        let events = try await Self.api(CalendarURLProtocol.self).fetchDay(accessToken: "token", day: Self.date(calendar, 2026, 5, 12), calendar: calendar).events
        XCTAssertEqual(Set(events.map(\.id)), [Self.eventID("two-day"), Self.eventID("overnight")])
        XCTAssertTrue(events.first(where: { $0.id == Self.eventID("two-day") })?.isAllDay == true)
        XCTAssertFalse(events.contains(where: { $0.id == Self.eventID("ends-midnight") }))
    }

    func testQueryUsesCalendarDayBoundsAcrossDST() async throws {
        for (month, day, hours) in [(3, 8, 23), (11, 1, 25)] {
            var capturedURL: URL?
            CalendarURLProtocol.handler = { request in
                capturedURL = request.url
                return Self.response(request, status: 200, body: #"{"items":[]}"#)
            }
            let calendar = Self.calendar("America/Los_Angeles")
            let date = Self.date(calendar, 2026, month, day)
            _ = try await Self.api(CalendarURLProtocol.self).fetchDay(accessToken: "token", day: date, calendar: calendar)
            let query = URLComponents(url: capturedURL!, resolvingAgainstBaseURL: false)!.queryItems!
            let values = Dictionary(uniqueKeysWithValues: query.map { ($0.name, $0.value!) })
            XCTAssertEqual(values["timeMin"], hours == 23 ? "2026-03-08T00:00:00-08:00" : "2026-11-01T00:00:00-07:00")
            XCTAssertEqual(values["timeMax"], hours == 23 ? "2026-03-09T00:00:00-07:00" : "2026-11-02T00:00:00-08:00")
            XCTAssertEqual(Self.timestamp(values["timeMax"]!) - Self.timestamp(values["timeMin"]!), Double(hours * 3600), accuracy: 1)
            XCTAssertEqual(values["timeZone"], "America/Los_Angeles")
        }
    }

    func testFetchDaysIncludesEndDateAndExcludesFollowingBoundary() async throws {
        var capturedURL: URL?
        CalendarURLProtocol.handler = { request in
            capturedURL = request.url
            return Self.response(request, status: 200, body: #"{"items":[{"id":"last-day","start":{"dateTime":"2026-05-19T09:00:00Z"},"end":{"dateTime":"2026-05-19T10:00:00Z"}},{"id":"outside","start":{"dateTime":"2026-05-20T09:00:00Z"},"end":{"dateTime":"2026-05-20T10:00:00Z"}}]}"#)
        }
        let calendar = Self.calendar("UTC")
        let start = Self.date(calendar, 2026, 5, 12)
        let result = try await Self.api(CalendarURLProtocol.self).fetchDays(accessToken: "token", startingAt: start, count: 8, calendar: calendar)
        let query = URLComponents(url: capturedURL!, resolvingAgainstBaseURL: false)!.queryItems!
        let values = Dictionary(uniqueKeysWithValues: query.map { ($0.name, $0.value!) })
        XCTAssertEqual(values["timeMin"], "2026-05-12T00:00:00Z")
        XCTAssertEqual(values["timeMax"], "2026-05-20T00:00:00Z")
        XCTAssertEqual(result.events.map(\.id), [Self.eventID("last-day")])
        do {
            _ = try await Self.api(CalendarURLProtocol.self).fetchDays(accessToken: "token", startingAt: start, count: 0, calendar: calendar)
            XCTFail("A range without calendar days is invalid")
        } catch let error as GoogleCalendarAPIError {
            guard case .invalidDay = error else { return XCTFail("Unexpected error: \(error)") }
        }
    }

    func testMalformedActiveEventFailsInsteadOfReturningEmptyDay() async {
        CalendarURLProtocol.handler = { request in
            Self.response(request, status: 200, body: #"{"items":[{"id":"broken","start":{"dateTime":"not-a-time"},"end":{"dateTime":"2026-05-12T10:00:00Z"}}]}"#)
        }
        do {
            _ = try await Self.api(CalendarURLProtocol.self).fetchDay(accessToken: "token", day: Date(), calendar: Self.calendar("UTC"))
            XCTFail("Expected malformed event error")
        } catch let error as GoogleCalendarAPIError {
            guard case .malformedEvent("broken") = error else { return XCTFail("Unexpected error: \(error)") }
        } catch { XCTFail("Unexpected error: \(error)") }
    }

    func testImportsReadableCalendarsAndKeepsSameIDEventsIndependent() async throws {
        CalendarURLProtocol.calendarListBody = #"{"items":[{"id":"primary","summary":"Home","accessRole":"owner","selected":true},{"id":"shared@example.com","summary":"Shared","summaryOverride":"Team","accessRole":"writer","selected":false},{"id":"hidden","summary":"Hidden","accessRole":"reader","selected":false},{"id":"shared@example.com","summary":"Duplicate","accessRole":"reader"}]}"#
        CalendarURLProtocol.handler = { request in
            let path = request.url!.path
            XCTAssertTrue(path.hasSuffix("/events"))
            if request.url?.absoluteString.contains("pageToken=remove") == true {
                return Self.response(request, status: 200, body: #"{"items":[{"id":"same","status":"cancelled"}]}"#)
            }
            if path.contains("/primary/") {
                return Self.response(request, status: 200, body: #"{"items":[{"id":"same","start":{"dateTime":"2026-05-12T09:00:00Z"},"end":{"dateTime":"2026-05-12T10:00:00Z"}}],"nextPageToken":"remove"}"#)
            }
            return Self.response(request, status: 200, body: #"{"items":[{"id":"same","start":{"dateTime":"2026-05-12T11:00:00Z"},"end":{"dateTime":"2026-05-12T12:00:00Z"}}]}"#)
        }
        let day = try await Self.api(CalendarURLProtocol.self).fetchDay(accessToken: "token", day: Self.date(Self.calendar("UTC"), 2026, 5, 12), calendar: Self.calendar("UTC"))
        XCTAssertEqual(day.calendars, [
            GoogleCalendarSource(id: "hidden", name: "Hidden"),
            GoogleCalendarSource(id: "primary", name: "Home"),
            GoogleCalendarSource(id: "shared@example.com", name: "Team")
        ])
        XCTAssertEqual(day.events.count, 2)
        XCTAssertEqual(Set(day.events.map(\.calendarID)), ["hidden", "shared@example.com"])
        XCTAssertEqual(day.events.first(where: { $0.calendarID == "shared@example.com" })?.calendarName, "Team")
        XCTAssertEqual(Set(day.events.map(\.id)).count, 2)
    }

    func testEmptyCalendarListIsAnEmptySnapshot() async throws {
        CalendarURLProtocol.calendarListBody = #"{"items":[]}"#
        CalendarURLProtocol.handler = { request in XCTFail("No event requests expected"); return Self.response(request, status: 500, body: "") }
        let day = try await Self.api(CalendarURLProtocol.self).fetchDay(accessToken: "token", day: Date(), calendar: Self.calendar("UTC"))
        XCTAssertTrue(day.calendars.isEmpty)
        XCTAssertTrue(day.events.isEmpty)
    }

    func testCalendarListPaginationCycleFails() async {
        CalendarURLProtocol.handler = { request in
            Self.response(request, status: 200, body: #"{"items":[],"nextPageToken":"repeat"}"#)
        }
        CalendarURLProtocol.calendarListBody = #"{"items":[],"nextPageToken":"repeat"}"#
        do {
            _ = try await Self.api(CalendarURLProtocol.self).fetchDay(accessToken: "token", day: Date(), calendar: Self.calendar("UTC"))
            XCTFail("Expected pagination cycle")
        } catch let error as GoogleCalendarAPIError {
            guard case .paginationCycle = error else { return XCTFail("Unexpected error: \(error)") }
        } catch { XCTFail("Unexpected error: \(error)") }
    }
    func testCalendarListPaginationIncludesEverySource() async throws {
        CalendarURLProtocol.calendarListBody = #"{"items":[{"id":"first","summary":"First","accessRole":"reader"}],"nextPageToken":"next-list"}"#
        CalendarURLProtocol.handler = { request in
            if request.url?.absoluteString.contains("pageToken=next-list") == true {
                return Self.response(request, status: 200, body: #"{"items":[{"id":"second","summary":"Second","accessRole":"reader"}]}"#)
            }
            return Self.response(request, status: 200, body: #"{"items":[]}"#)
        }
        let day = try await Self.api(CalendarURLProtocol.self).fetchDay(accessToken: "token", day: Date(), calendar: Self.calendar("UTC"))
        XCTAssertEqual(day.calendars.map(\.id), ["first", "second"])
        XCTAssertTrue(day.events.isEmpty)
    }


    func testLaterCalendarFailureRejectsPartialSnapshot() async {
        CalendarURLProtocol.calendarListBody = #"{"items":[{"id":"a","summary":"A","accessRole":"reader"},{"id":"b","summary":"B","accessRole":"reader"}]}"#
        CalendarURLProtocol.handler = { request in
            if request.url!.path.contains("/a/events") {
                return Self.response(request, status: 200, body: #"{"items":[{"id":"event","start":{"dateTime":"2026-05-12T09:00:00Z"},"end":{"dateTime":"2026-05-12T10:00:00Z"}}]}"#)
            }
            return Self.response(request, status: 503, body: "secret token")
        }
        do {
            _ = try await Self.api(CalendarURLProtocol.self).fetchDay(accessToken: "sensitive", day: Date(), calendar: Self.calendar("UTC"))
            XCTFail("Expected later-calendar failure")
        } catch let error as GoogleCalendarAPIError {
            XCTAssertEqual(error.localizedDescription, "Google Calendar request failed (HTTP 503).")
            XCTAssertFalse(error.localizedDescription.contains("sensitive"))
        } catch { XCTFail("Unexpected error: \(error)") }
    }

    func testCalendarIDIsEncodedAsOnePathSegment() async throws {
        CalendarURLProtocol.calendarListBody = #"{"items":[{"id":"unsafe/@# id","summary":"Unsafe","accessRole":"reader"}]}"#
        var capturedPath: String?
        CalendarURLProtocol.handler = { request in
            capturedPath = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.percentEncodedPath
            return Self.response(request, status: 200, body: #"{"items":[]}"#)
        }
        _ = try await Self.api(CalendarURLProtocol.self).fetchDay(accessToken: "token", day: Date(), calendar: Self.calendar("UTC"))
        XCTAssertEqual(capturedPath, "/calendar/v3/calendars/unsafe%2F%40%23%20id/events")
    }

    func testFetchPlannerEventUsesStableIDAndParsesTimedAndAllDayEvents() async throws {
        let id = UUID(uuidString: "12345678-90ab-cdef-1234-567890abcdef")!
        var capturedPath: String?
        var requestCount = 0
        CalendarURLProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "GET")
            capturedPath = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.percentEncodedPath
            requestCount += 1
            if requestCount == 1 {
                return Self.response(request, status: 200, body: #"{"id":"macjournal1234567890abcdef1234567890abcdef","summary":"Changed remotely","start":{"dateTime":"2026-05-12T09:15:30.125-07:00"},"end":{"dateTime":"2026-05-13T01:00:00-07:00"}}"#)
            }
            return Self.response(request, status: 200, body: #"{"id":"macjournal1234567890abcdef1234567890abcdef","summary":"Holiday","start":{"date":"2026-05-12"},"end":{"date":"2026-05-14"}}"#)
        }
        let calendar = Self.calendar("America/Los_Angeles")
        let api = Self.api(CalendarURLProtocol.self)
        let timedResult = try await api.fetchPlannerEvent(id: id, calendarID: "unsafe/@# id", accessToken: "token", calendar: calendar)
        let timed = try XCTUnwrap(timedResult)
        XCTAssertEqual(capturedPath, "/calendar/v3/calendars/unsafe%2F%40%23%20id/events/macjournal1234567890abcdef1234567890abcdef")
        XCTAssertEqual(timed.id, "unsafe/@# id\u{0}macjournal1234567890abcdef1234567890abcdef")
        XCTAssertEqual(timed.calendarID, "unsafe/@# id")
        XCTAssertEqual(timed.calendarName, "MacJournal")
        XCTAssertEqual(timed.title, "Changed remotely")
        XCTAssertFalse(timed.isAllDay)
        XCTAssertEqual(timed.start.timeIntervalSince1970, Self.timestamp("2026-05-12T16:15:30.125Z"), accuracy: 0.001)
        XCTAssertEqual(timed.end.timeIntervalSince1970, Self.timestamp("2026-05-13T08:00:00Z"), accuracy: 0.001)

        let allDayResult = try await api.fetchPlannerEvent(id: id, calendarID: "unsafe/@# id", accessToken: "token", calendar: calendar)
        let allDay = try XCTUnwrap(allDayResult)
        XCTAssertTrue(allDay.isAllDay)
        XCTAssertEqual(calendar.component(.day, from: allDay.start), 12)
        XCTAssertEqual(calendar.component(.day, from: allDay.end), 14)
    }

    func testFetchPlannerEventReturnsNilOnlyForDeletedOrCancelledEvents() async {
        let id = UUID(uuidString: "12345678-90ab-cdef-1234-567890abcdef")!
        for status in [404, 410] {
            CalendarURLProtocol.handler = { request in Self.response(request, status: status, body: #"{}"#) }
            do {
                let result = try await Self.api(CalendarURLProtocol.self).fetchPlannerEvent(
                    id: id, calendarID: "calendar", accessToken: "token", calendar: Self.calendar("UTC")
                )
                XCTAssertNil(result)
            } catch { XCTFail("HTTP \(status) should mean deleted: \(error)") }
        }
        CalendarURLProtocol.handler = { request in
            Self.response(request, status: 200, body: #"{"id":"event","status":"cancelled"}"#)
        }
        do {
            let result = try await Self.api(CalendarURLProtocol.self).fetchPlannerEvent(
                id: id, calendarID: "calendar", accessToken: "token", calendar: Self.calendar("UTC")
            )
            XCTAssertNil(result)
        } catch { XCTFail("Cancelled event should mean deleted: \(error)") }

        CalendarURLProtocol.handler = { request in Self.response(request, status: 403, body: #"{}"#) }
        do {
            _ = try await Self.api(CalendarURLProtocol.self).fetchPlannerEvent(
                id: id, calendarID: "calendar", accessToken: "token", calendar: Self.calendar("UTC")
            )
            XCTFail("403 must not be interpreted as deletion")
        } catch let error as GoogleCalendarAPIError {
            guard case .http(403, _) = error else { return XCTFail("Unexpected error: \(error)") }
        } catch { XCTFail("Unexpected error: \(error)") }

        CalendarURLProtocol.handler = { _ in throw URLError(.notConnectedToInternet) }
        do {
            _ = try await Self.api(CalendarURLProtocol.self).fetchPlannerEvent(
                id: id, calendarID: "calendar", accessToken: "token", calendar: Self.calendar("UTC")
            )
            XCTFail("Network errors must not be interpreted as deletion")
        } catch let error as GoogleCalendarAPIError {
            guard case .network = error else { return XCTFail("Unexpected error: \(error)") }
        } catch { XCTFail("Unexpected error: \(error)") }

        CalendarURLProtocol.handler = { request in Self.response(request, status: 200, body: #"{"id":"wrong","start":{"date":"broken"},"end":{"date":"broken"}}"#) }
        do {
            _ = try await Self.api(CalendarURLProtocol.self).fetchPlannerEvent(
                id: id, calendarID: "calendar", accessToken: "token", calendar: Self.calendar("UTC")
            )
            XCTFail("Malformed events must not be interpreted as deletion")
        } catch let error as GoogleCalendarAPIError {
            guard case .malformedEvent = error else { return XCTFail("Unexpected error: \(error)") }
        } catch { XCTFail("Unexpected error: \(error)") }
    }

    func testTitleOnlyPlannerSavePreservesRemoteAllDayAndOvernightTiming() async throws {
        let calendar = Self.calendar("America/Los_Angeles")
        let id = UUID(uuidString: "12345678-90ab-cdef-1234-567890abcdef")!
        let timedEvent = GoogleCalendarEvent(
            id: "calendar\u{0}\(GoogleCalendarAPI.plannerEventID(id))", title: "Old title",
            start: Date(timeIntervalSince1970: Self.timestamp("2026-05-12T23:45:30.125-07:00")),
            end: Date(timeIntervalSince1970: Self.timestamp("2026-05-13T01:15:45.5-07:00")),
            isAllDay: false, calendarID: "calendar", calendarName: "MacJournal"
        )
        let allDayEvent = GoogleCalendarEvent(
            id: "calendar\u{0}\(GoogleCalendarAPI.plannerEventID(id))", title: "Old holiday",
            start: Self.date(calendar, 2026, 5, 12), end: Self.date(calendar, 2026, 5, 14),
            isAllDay: true, calendarID: "calendar", calendarName: "MacJournal"
        )
        var requests: [URLRequest] = []
        CalendarURLProtocol.handler = { request in
            requests.append(request)
            if request.httpMethod == "GET" { return Self.response(request, status: 200, body: #"{}"#) }
            let payload = try XCTUnwrap(try JSONSerialization.jsonObject(with: CalendarURLProtocol.body(request)) as? [String: Any])
            XCTAssertEqual(payload["summary"] as? String, "Edited title")
            let start = try XCTUnwrap(payload["start"] as? [String: String])
            let end = try XCTUnwrap(payload["end"] as? [String: String])
            if start["date"] != nil {
                XCTAssertEqual(start["date"], "2026-05-12")
                XCTAssertEqual(end["date"], "2026-05-14")
            } else {
                XCTAssertEqual(start["dateTime"], "2026-05-12T23:45:30.125-07:00")
                XCTAssertEqual(end["dateTime"], "2026-05-13T01:15:45.500-07:00")
            }
            return Self.response(request, status: 200, body: #"{}"#)
        }
        let api = Self.api(CalendarURLProtocol.self)
        var timedPlannerEvent = PlannerEvent(id: id, date: timedEvent.start, title: "Edited title", startMinute: 0)
        timedPlannerEvent.remoteEvent = timedEvent
        var allDayPlannerEvent = PlannerEvent(id: id, date: allDayEvent.start, title: "Edited title", startMinute: 0)
        allDayPlannerEvent.remoteEvent = allDayEvent
        try await api.savePlannerEvent(timedPlannerEvent, calendarID: "calendar", accessToken: "token", calendar: calendar)
        try await api.savePlannerEvent(allDayPlannerEvent, calendarID: "calendar", accessToken: "token", calendar: calendar)
        XCTAssertEqual(requests.filter { $0.httpMethod == "PATCH" }.count, 2)
    }

    func testPlannerWritesUseStableIDsAndRestrictedCalendarEndpoints() async throws {
        let id = UUID(uuidString: "12345678-90ab-cdef-1234-567890abcdef")!
        let event = PlannerEvent(id: id, date: Date(timeIntervalSince1970: 1_700_000_000),
                                 title: "Review", startMinute: 600, durationMinutes: 45)
        let expectedID = GoogleCalendarAPI.plannerEventID(id)
        XCTAssertEqual(expectedID, "macjournal1234567890abcdef1234567890abcdef")

        let savedCalendarBody = CalendarURLProtocol.calendarListBody
        CalendarURLProtocol.calendarListBody = #"{"items":[{"id":"primary-id","primary":true,"summary":"Primary","accessRole":"owner"}]}"#
        var requests: [URLRequest] = []
        CalendarURLProtocol.handler = { request in
            requests.append(request)
            switch (request.httpMethod, request.url!.path) {
            case ("POST", "/calendar/v3/calendars"):
                return Self.response(request, status: 200, body: #"{"id":"macjournal-calendar"}"#)
            case ("GET", "/calendar/v3/calendars/macjournal-calendar/events/\(expectedID)"):
                return Self.response(request, status: requests.filter { $0.httpMethod == "GET" && $0.url!.path.contains("/events/") }.count == 1 ? 404 : 200, body: #"{}"#)
            case ("POST", "/calendar/v3/calendars/macjournal-calendar/events"):
                let payload = try XCTUnwrap(try JSONSerialization.jsonObject(with: CalendarURLProtocol.body(request)) as? [String: Any])
                XCTAssertEqual(payload["id"] as? String, expectedID)
                XCTAssertEqual(payload["summary"] as? String, "Review")
                let start = try XCTUnwrap(payload["start"] as? [String: String])
                let end = try XCTUnwrap(payload["end"] as? [String: String])
                XCTAssertEqual(start["timeZone"], TimeZone.current.identifier)
                XCTAssertEqual(end["timeZone"], TimeZone.current.identifier)
                return Self.response(request, status: 200, body: #"{}"#)
            case ("PATCH", "/calendar/v3/calendars/macjournal-calendar/events/\(expectedID)"):
                let payload = try XCTUnwrap(try JSONSerialization.jsonObject(with: CalendarURLProtocol.body(request)) as? [String: Any])
                XCTAssertEqual(payload["summary"] as? String, "Review")
                return Self.response(request, status: 200, body: #"{}"#)
            case ("DELETE", "/calendar/v3/calendars/macjournal-calendar/events/\(expectedID)"):
                return Self.response(request, status: 410, body: #"{}"#)
            default:
                XCTFail("Unexpected request: \(request.httpMethod ?? "") \(request.url!.path)")
                return Self.response(request, status: 500, body: #"{}"#)
            }
        }
        defer {
            CalendarURLProtocol.handler = nil
            CalendarURLProtocol.calendarListBody = savedCalendarBody
        }

        let api = Self.api(CalendarURLProtocol.self)
        let primaryID = try await api.accountID(accessToken: "token")
        let createdCalendarID = try await api.createMacJournalCalendar(accessToken: "token")
        XCTAssertEqual(primaryID, "primary-id")
        XCTAssertEqual(createdCalendarID, "macjournal-calendar")
        try await api.savePlannerEvent(event, calendarID: "macjournal-calendar", accessToken: "token")
        try await api.savePlannerEvent(event, calendarID: "macjournal-calendar", accessToken: "token")
        try await api.deletePlannerEvent(id: id, calendarID: "macjournal-calendar", accessToken: "token")
        XCTAssertEqual(requests.filter { $0.httpMethod == "POST" && $0.url!.path.hasSuffix("/events") }.count, 1)
        XCTAssertEqual(requests.filter { $0.httpMethod == "PATCH" }.count, 1)
    }

    private static func api(_ protocolType: CalendarURLProtocol.Type) -> GoogleCalendarAPI {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [protocolType]
        return GoogleCalendarAPI(session: URLSession(configuration: configuration))
    }

    private static func response(_ request: URLRequest, status: Int, body: String) -> (HTTPURLResponse, Data) {
        (HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!, Data(body.utf8))
    }

    private static func calendar(_ zone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }
    private static func eventID(_ id: String) -> String { "primary\u{0}\(id)" }

    private static func date(_ calendar: Calendar, _ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    private static func timestamp(_ text: String) -> TimeInterval {
        let formatter = ISO8601DateFormatter()
        if text.contains(".") { formatter.formatOptions.insert(.withFractionalSeconds) }
        return formatter.date(from: text)!.timeIntervalSince1970
    }
}

private final class CalendarURLProtocol: URLProtocol {
    static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?
    static var calendarListBody = #"{"items":[{"id":"primary","summary":"Primary calendar","accessRole":"owner","selected":true}]}"#

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        do {
            let (response, data): (HTTPURLResponse, Data)
            let isFirstCalendarPage = request.url?.path.hasSuffix("/users/me/calendarList") == true
                && !(URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems?.contains(where: { $0.name == "pageToken" }) ?? false)
            if isFirstCalendarPage {
                response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
                data = Data(Self.calendarListBody.utf8)
            } else {
                (response, data) = try Self.handler!(request)
            }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }
    override func stopLoading() {}

    static func body(_ request: URLRequest) -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { break }
            data.append(buffer, count: count)
        }
        return data
    }
}
