import Foundation
import XCTest
@testable import MacJournal

@MainActor
final class GoogleCalendarControllerTests: XCTestCase {
    func testWeekNavigationUsesCachedRangeAndOutsideSelectionKeepsWeek() async throws {
        let fixture = try makeFixture()
        defer { fixture.cleanup() }
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: fixture.now())
        let store = DataStore(directory: fixture.directory.appendingPathComponent("store", isDirectory: true))
        fixture.controller.start(store: store)
        await Task.yield()
        await fixture.controller.synchronize()

        let lastIncludedDay = try XCTUnwrap(calendar.date(byAdding: .day, value: 7, to: today))
        XCTAssertFalse(fixture.controller.events(on: lastIncludedDay).isEmpty)
        XCTAssertEqual(ControllerCalendarProtocol.eventRequests.count, 1)

        await fixture.controller.synchronize(on: lastIncludedDay)
        XCTAssertEqual(ControllerCalendarProtocol.eventRequests.count, 1,
                       "Navigating inside the rolling window should use its cache")

        let outsideDay = try XCTUnwrap(calendar.date(byAdding: .day, value: 14, to: today))
        await fixture.controller.synchronize(on: outsideDay)
        XCTAssertEqual(ControllerCalendarProtocol.eventRequests.count, 2,
                       "An out-of-window selection should fetch that day without refetching the week")
        XCTAssertFalse(fixture.controller.events(on: outsideDay).isEmpty)
        XCTAssertFalse(fixture.controller.events(on: lastIncludedDay).isEmpty,
                       "The separate selected-day cache must not evict the weekly cache")

        await fixture.controller.synchronize(force: true, on: outsideDay)
        XCTAssertEqual(ControllerCalendarProtocol.eventRequests.count, 4,
                       "Manual refresh should refresh both the week and an out-of-window selection")
    }

    func testRolloverRefreshFailureKeepsLastGoodOfflineWeek() async throws {
        let fixture = try makeFixture()
        defer { fixture.cleanup() }
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: fixture.now())
        let store = DataStore(directory: fixture.directory.appendingPathComponent("store", isDirectory: true))
        fixture.controller.start(store: store)
        await Task.yield()
        await fixture.controller.synchronize()
        let tomorrow = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: today))
        XCTAssertFalse(fixture.controller.events(on: tomorrow).isEmpty)

        fixture.advanceClock(tomorrow)
        ControllerCalendarProtocol.failEventRequests = true
        await fixture.controller.synchronize(on: tomorrow)

        XCTAssertEqual(ControllerCalendarProtocol.eventRequests.count, 2,
                       "A date rollover should refresh the rolling range")
        XCTAssertFalse(fixture.controller.events(on: tomorrow).isEmpty,
                       "A failed refresh must leave the last good overlapping day available")

        let reopened = GoogleCalendarController(credentialStore: fixture.credentialStore,
                                               api: fixture.api, directory: fixture.directory,
                                               now: fixture.clock)
        XCTAssertFalse(reopened.events(on: tomorrow).isEmpty,
                       "The last good offline range should remain persisted")

        let newLastDay = try XCTUnwrap(calendar.date(byAdding: .day, value: 7, to: tomorrow))
        XCTAssertTrue(reopened.events(on: newLastDay).isEmpty)
        ControllerCalendarProtocol.failEventRequests = false
        await fixture.controller.synchronize()
        XCTAssertFalse(fixture.controller.events(on: newLastDay).isEmpty,
                       "After recovery the new seventh day should be available without selecting it")
    }

    private func makeFixture() throws -> Fixture {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("GoogleCalendarControllerTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var clockDate = Calendar.current.date(from: DateComponents(year: 2026, month: 5, day: 12, hour: 12))!
        let clock: () -> Date = { clockDate }
        let credentialStore = GoogleCalendarCredentialStore(service: "MacJournal.GoogleCalendarTests.\(UUID().uuidString)")
        let credentials = GoogleCalendarCredentials(
            client: GoogleOAuthClient(clientID: "test-client"),
            tokens: GoogleOAuthTokens(accessToken: "test-access", refreshToken: "test-refresh",
                                      expiresAt: clockDate.addingTimeInterval(86_400),
                                      grantedScopes: googleCalendarRequiredScopes))
        try credentialStore.save(credentials)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ControllerCalendarProtocol.self]
        let session = URLSession(configuration: configuration)
        let api = GoogleCalendarAPI(session: session,
                                    baseEndpoint: URL(string: "https://calendar.test/calendar/v3")!)
        let controller = GoogleCalendarController(credentialStore: credentialStore, api: api,
                                                 directory: directory, now: clock)
        ControllerCalendarProtocol.reset()
        return Fixture(directory: directory, credentialStore: credentialStore, api: api,
                       controller: controller, clock: clock,
                       advanceClock: { clockDate = $0 }, cleanup: {
                           ControllerCalendarProtocol.reset()
                           try? credentialStore.delete()
                           session.invalidateAndCancel()
                           try? FileManager.default.removeItem(at: directory)
                       })
    }

    private struct Fixture {
        let directory: URL
        let credentialStore: GoogleCalendarCredentialStore
        let api: GoogleCalendarAPI
        let controller: GoogleCalendarController
        let clock: () -> Date
        let advanceClock: (Date) -> Void
        let cleanup: () -> Void
        func now() -> Date { clock() }
    }
}

private final class ControllerCalendarProtocol: URLProtocol {
    static var eventRequests: [URLRequest] = []
    static var failEventRequests = false

    static func reset() {
        eventRequests = []
        failEventRequests = false
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let request = self.request
        let path = request.url!.path
        let status: Int
        let body: Data
        if path.hasSuffix("/users/me/calendarList") {
            status = 200
            body = Data(#"{"items":[{"id":"primary","summary":"Primary","accessRole":"owner","primary":true}]}"#.utf8)
        } else if path.hasSuffix("/calendars") && request.httpMethod == "POST" {
            status = 200
            body = Data(#"{"id":"macjournal"}"#.utf8)
        } else if path.contains("/calendars/primary/events") {
            Self.eventRequests.append(request)
            if Self.failEventRequests {
                status = 503
                body = Data("offline".utf8)
            } else {
                status = 200
                body = Self.eventsResponse(request)
            }
        } else {
            status = 200
            body = Data(#"{"items":[]}"#.utf8)
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    private static func eventsResponse(_ request: URLRequest) -> Data {
        let items = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let timeMin = items.first(where: { $0.name == "timeMin" })?.value ?? ""
        let formatter = ISO8601DateFormatter()
        guard let start = formatter.date(from: timeMin) else { return Data(#"{"items":[]}"#.utf8) }
        let calendar = Calendar.current
        let output = ISO8601DateFormatter()
        output.timeZone = calendar.timeZone
        output.formatOptions = [.withInternetDateTime]
        let events = (0...8).compactMap { offset -> [String: Any]? in
            guard let eventStart = calendar.date(byAdding: .day, value: offset, to: start),
                  let eventEnd = calendar.date(byAdding: .minute, value: 30, to: eventStart) else { return nil }
            return ["id": "event-\(Int(eventStart.timeIntervalSince1970))", "summary": "Event \(offset)",
                    "start": ["dateTime": output.string(from: eventStart)],
                    "end": ["dateTime": output.string(from: eventEnd)]]
        }
        return try! JSONSerialization.data(withJSONObject: ["items": events])
    }
}
