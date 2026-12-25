import Foundation
import XCTest
@testable import MacJournal

@MainActor
final class GoogleCalendarPlannerMirrorTests: XCTestCase {
    func testOnlyLocalChangesAreWrittenAndCalendarIdentitySurvivesRestart() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let server = MirrorServer()
        MirrorURLProtocol.handler = { try server.respond($0) }
        let api = makeAPI()
        let first = PlannerEvent(date: Date(), title: "First", startMinute: 540)
        let second = PlannerEvent(date: first.date, title: "Second", startMinute: 600)
        let local = MirrorLocalPlanner(events: [first, second])
        let mirror = GoogleCalendarPlannerMirror(directory: directory)
        let calendarID = try await local.synchronize(mirror, accountID: "account-a", api: api)
        XCTAssertEqual(calendarID, "created-1")
        XCTAssertEqual(server.mutations.map(\.httpMethod), ["POST", "POST", "POST"])

        var edited = local.events.first(where: { $0.id == first.id })!
        edited.title = "Moved"
        edited.startMinute = 660
        edited.durationMinutes = 60
        edited.remoteEvent = nil
        local.events = [edited]
        server.mutations = []
        let restarted = GoogleCalendarPlannerMirror(directory: directory)
        _ = try await local.synchronize(restarted, accountID: "account-a", api: api)
        XCTAssertEqual(server.mutations.map(\.httpMethod), ["DELETE", "PATCH"])
        XCTAssertTrue(server.mutations.allSatisfy { $0.url!.path.contains("/calendars/created-1/events/") })
        XCTAssertFalse(server.events.keys.contains { $0.contains(GoogleCalendarAPI.plannerEventID(second.id)) })
        let payload = try XCTUnwrap(server.events["created-1/" + GoogleCalendarAPI.plannerEventID(first.id)])
        XCTAssertEqual(payload["summary"] as? String, "Moved")

        server.mutations = []
        _ = try await local.synchronize(restarted, accountID: "account-a", api: api)
        XCTAssertTrue(server.mutations.isEmpty, "Refresh must not overwrite unchanged local events")
        _ = try await local.synchronize(restarted, accountID: "account-b", api: api)
        XCTAssertEqual(server.createdCalendars, 2)
        XCTAssertTrue(server.events.keys.contains("created-2/" + GoogleCalendarAPI.plannerEventID(first.id)))
    }

    func testInterruptedUploadIsDeletedAfterLocalDeletionAndRestart() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let server = MirrorServer()
        server.failAfterInsert = true
        MirrorURLProtocol.handler = { try server.respond($0) }
        let api = makeAPI()
        let event = PlannerEvent(date: Date(), title: "Interrupted", startMinute: 540)
        let local = MirrorLocalPlanner(events: [event])
        do {
            _ = try await local.synchronize(GoogleCalendarPlannerMirror(directory: directory), accountID: "account", api: api)
            XCTFail("Expected interrupted upload")
        } catch {}
        XCTAssertEqual(server.events.count, 1, "The server accepted the upload before the response was lost")
        server.mutations = []
        local.events = []
        _ = try await local.synchronize(GoogleCalendarPlannerMirror(directory: directory), accountID: "account", api: api)
        XCTAssertTrue(server.events.isEmpty)
        XCTAssertEqual(server.createdCalendars, 1)
        XCTAssertEqual(server.mutations.map(\.httpMethod), ["DELETE"])
    }

    func testImportedEventsCannotBecomeWritableThroughMatchingNameOrEventID() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let server = MirrorServer()
        MirrorURLProtocol.handler = { try server.respond($0) }
        let local = PlannerEvent(date: Date(), title: "Local", startMinute: 540)
        let planner = MirrorLocalPlanner(events: [local])
        let mirror = GoogleCalendarPlannerMirror(directory: directory)
        let managedID = try await planner.synchronize(mirror, accountID: "account", api: makeAPI())
        func imported(_ calendarID: String, _ providerID: String) -> GoogleCalendarEvent {
            GoogleCalendarEvent(id: calendarID + "\u{0}" + providerID, title: "Imported", start: local.date, end: local.date.addingTimeInterval(3600), isAllDay: false, calendarID: calendarID, calendarName: "MacJournal")
        }
        let localProviderID = GoogleCalendarAPI.plannerEventID(local.id)
        XCTAssertTrue(mirror.hides(imported(managedID, localProviderID), accountID: "account", localEvents: [local]))
        XCTAssertFalse(mirror.hides(imported("other-calendar", localProviderID), accountID: "account", localEvents: [local]))
        XCTAssertFalse(mirror.hides(imported(managedID, "external-event"), accountID: "account", localEvents: [local]))
        XCTAssertFalse(mirror.hides(imported(managedID, localProviderID), accountID: "other-account", localEvents: [local]))
        server.mutations = []
        _ = try await planner.synchronize(mirror, accountID: "account", api: makeAPI())
        XCTAssertTrue(server.mutations.isEmpty)
    }

    func testRemoteTitleAndMoveAcrossDatesPullWithoutWritingBack() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let server = MirrorServer()
        MirrorURLProtocol.handler = { try server.respond($0) }
        let itemID = UUID()
        let event = PlannerEvent(date: Date(), title: "Original", startMinute: 540, durationMinutes: 37, checklistItemID: itemID)
        let local = MirrorLocalPlanner(events: [event])
        let api = makeAPI()
        let calendarID = try await local.synchronize(GoogleCalendarPlannerMirror(directory: directory), accountID: "account", api: api)
        XCTAssertEqual(local.events.first?.checklistItemID, itemID)
        XCTAssertEqual(local.events.first?.durationMinutes, 37)
        let key = calendarID + "/" + GoogleCalendarAPI.plannerEventID(event.id)
        server.events[key]?["summary"] = "Edited in Google"
        server.events[key]?["start"] = ["dateTime": "2026-12-19T23:07:30Z"]
        server.events[key]?["end"] = ["dateTime": "2026-12-20T01:11:45Z"]
        server.mutations = []

        let restarted = GoogleCalendarPlannerMirror(directory: directory)
        _ = try await local.synchronize(restarted, accountID: "account", api: api)
        let pulled = try XCTUnwrap(local.events.first)
        XCTAssertEqual(pulled.id, event.id)
        XCTAssertEqual(pulled.checklistItemID, itemID)
        XCTAssertEqual(pulled.title, "Edited in Google")
        XCTAssertEqual(pulled.remoteEvent?.start, ISO8601DateFormatter().date(from: "2026-12-19T23:07:30Z"))
        XCTAssertEqual(pulled.remoteEvent?.end, ISO8601DateFormatter().date(from: "2026-12-20T01:11:45Z"))
        XCTAssertEqual(pulled.date, Calendar.current.startOfDay(for: pulled.remoteEvent!.start))
        XCTAssertTrue(server.mutations.isEmpty)
        _ = try await local.synchronize(restarted, accountID: "account", api: api)
        XCTAssertTrue(server.mutations.isEmpty, "An acknowledged remote edit must not echo back")
    }

    func testRemoteDeletionAndCancellationRemoveLocalEntriesWithoutResurrection() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let server = MirrorServer()
        MirrorURLProtocol.handler = { try server.respond($0) }
        let first = PlannerEvent(date: Date(), title: "Deleted", startMinute: 540)
        let second = PlannerEvent(date: Date(), title: "Cancelled", startMinute: 600)
        let local = MirrorLocalPlanner(events: [first, second])
        let api = makeAPI()
        let mirror = GoogleCalendarPlannerMirror(directory: directory)
        let calendarID = try await local.synchronize(mirror, accountID: "account", api: api)
        server.events.removeValue(forKey: calendarID + "/" + GoogleCalendarAPI.plannerEventID(first.id))
        server.events[calendarID + "/" + GoogleCalendarAPI.plannerEventID(second.id)] = ["status": "cancelled"]
        local.events[0].title = "Pending local edit"
        server.mutations = []
        _ = try await local.synchronize(mirror, accountID: "account", api: api)
        XCTAssertTrue(local.events.isEmpty)
        XCTAssertTrue(server.mutations.isEmpty)
        _ = try await local.synchronize(GoogleCalendarPlannerMirror(directory: directory), accountID: "account", api: api)
        XCTAssertTrue(server.mutations.isEmpty)
        XCTAssertEqual(server.createdCalendars, 1)
    }

    func testRemoteReadFailureKeepsLocalRecordAndCanBeRefreshedLater() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let server = MirrorServer()
        MirrorURLProtocol.handler = { try server.respond($0) }
        let original = PlannerEvent(date: Date(), title: "Keep me", startMinute: 540)
        let local = MirrorLocalPlanner(events: [original])
        let api = makeAPI()
        let mirror = GoogleCalendarPlannerMirror(directory: directory)
        let calendarID = try await local.synchronize(mirror, accountID: "account", api: api)
        let before = local.events
        server.mutations = []
        MirrorURLProtocol.handler = { request in
            if request.httpMethod == "GET" { return (503, Data()) }
            return try server.respond(request)
        }
        do {
            _ = try await local.synchronize(mirror, accountID: "account", api: api)
            XCTFail("A server error must not be treated as a deletion")
        } catch {}
        XCTAssertEqual(local.events, before)
        XCTAssertTrue(server.mutations.isEmpty)
        MirrorURLProtocol.handler = { try server.respond($0) }
        server.events[calendarID + "/" + GoogleCalendarAPI.plannerEventID(original.id)]?["summary"] = "Available again"
        _ = try await local.synchronize(mirror, accountID: "account", api: api)
        XCTAssertEqual(local.events.first?.title, "Available again")
        XCTAssertTrue(server.mutations.isEmpty)
    }

    func testLocalEditDuringRemoteReadIsPreservedAndUploadedNextRefresh() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let server = MirrorServer()
        MirrorURLProtocol.handler = { try server.respond($0) }
        let event = PlannerEvent(date: Date(), title: "Original", startMinute: 540)
        let local = MirrorLocalPlanner(events: [event])
        let api = makeAPI()
        let mirror = GoogleCalendarPlannerMirror(directory: directory)
        let calendarID = try await local.synchronize(mirror, accountID: "account", api: api)
        let key = calendarID + "/" + GoogleCalendarAPI.plannerEventID(event.id)
        server.events[key]?["summary"] = "Remote edit"
        server.mutations = []
        _ = try await mirror.synchronize(events: local.events, accountID: "account", api: api, accessToken: "token", applyRemote: { expected, replacement in
            local.events[0].title = "Local edit during refresh"
            return local.apply(expected, replacement)
        }, checkValidity: {})
        XCTAssertEqual(local.events.first?.title, "Local edit during refresh")
        XCTAssertTrue(server.mutations.isEmpty)
        _ = try await local.synchronize(mirror, accountID: "account", api: api)
        XCTAssertEqual(server.events[key]?["summary"] as? String, "Local edit during refresh")
        XCTAssertEqual(server.mutations.map(\.httpMethod), ["PATCH"])
    }

    func testExistingOneWayBaselinePullsRemoteChangeWithoutOverwritingIt() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let original = PlannerEvent(date: Date(), title: "Old local title", startMinute: 540)
        let account = GoogleCalendarPlannerMirror.Account(calendarID: "created-existing", uploadedEvents: [original])
        try JSONEncoder().encode(["account": account]).write(to: directory.appendingPathComponent("planner-mirror.json"))
        let server = MirrorServer()
        server.events["created-existing/" + GoogleCalendarAPI.plannerEventID(original.id)] = [
            "summary": "Remote edit before upgrade",
            "start": ["dateTime": "2026-12-19T09:00:00Z"],
            "end": ["dateTime": "2026-12-19T10:00:00Z"]
        ]
        MirrorURLProtocol.handler = { try server.respond($0) }
        let local = MirrorLocalPlanner(events: [original])
        _ = try await local.synchronize(GoogleCalendarPlannerMirror(directory: directory), accountID: "account", api: makeAPI())
        XCTAssertEqual(local.events.first?.title, "Remote edit before upgrade")
        XCTAssertEqual(server.createdCalendars, 0)
        XCTAssertTrue(server.mutations.isEmpty)
    }

    func testWritesKeepWallClockTimesAcrossDaylightSavingTransitions() async throws {
        let server = MirrorServer()
        MirrorURLProtocol.handler = { try server.respond($0) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        for (month, day, offset) in [(3, 8, "-07:00"), (11, 1, "-08:00")] {
            var event = PlannerEvent(date: Date(), title: "Morning", startMinute: 540, durationMinutes: 30)
            event.date = calendar.date(from: DateComponents(year: 2026, month: month, day: day))!
            try await makeAPI().savePlannerEvent(event, calendarID: "created-1", accessToken: "token", calendar: calendar)
            let payload = try XCTUnwrap(server.events["created-1/" + GoogleCalendarAPI.plannerEventID(event.id)])
            let start = try XCTUnwrap(payload["start"] as? [String: String])
            let end = try XCTUnwrap(payload["end"] as? [String: String])
            XCTAssertTrue(start["dateTime"]!.hasSuffix("T09:00:00" + offset))
            XCTAssertTrue(end["dateTime"]!.hasSuffix("T09:30:00" + offset))
        }
    }

    private func makeAPI() -> GoogleCalendarAPI {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MirrorURLProtocol.self]
        return GoogleCalendarAPI(session: URLSession(configuration: configuration))
    }
}

@MainActor
private final class MirrorLocalPlanner {
    var events: [PlannerEvent]

    init(events: [PlannerEvent]) {
        self.events = events
    }

    func synchronize(_ mirror: GoogleCalendarPlannerMirror, accountID: String, api: GoogleCalendarAPI) async throws -> String {
        try await mirror.synchronize(events: events, accountID: accountID, api: api, accessToken: "token", applyRemote: apply, checkValidity: {})
    }

    func apply(_ expected: PlannerEvent, _ replacement: PlannerEvent?) -> Bool {
        guard let index = events.firstIndex(where: { $0.id == expected.id }), events[index] == expected else { return false }
        if let replacement { events[index] = replacement }
        else { events.remove(at: index) }
        return true
    }
}

private final class MirrorServer {
    var createdCalendars = 0
    var mutations: [URLRequest] = []
    var events: [String: [String: Any]] = [:]
    var failAfterInsert = false

    func respond(_ request: URLRequest) throws -> (Int, Data) {
        let parts = request.url!.pathComponents
        let method = request.httpMethod!
        if method != "GET" { mutations.append(request) }
        if request.url!.path == "/calendar/v3/calendars", method == "POST" {
            createdCalendars += 1
            let body = try body(request)
            XCTAssertEqual(body["summary"] as? String, "MacJournal")
            return (200, try JSONSerialization.data(withJSONObject: ["id": "created-\(createdCalendars)"]))
        }
        guard let index = parts.firstIndex(of: "calendars"), parts.count > index + 2 else {
            XCTFail("Unexpected endpoint \(request.url!)")
            return (500, Data())
        }
        let calendarID = parts[index + 1]
        XCTAssertTrue(calendarID.hasPrefix("created-"), "No write may target a discovered calendar")
        if method == "POST" {
            let payload = try body(request)
            let id = try XCTUnwrap(payload["id"] as? String)
            events[calendarID + "/" + id] = payload
            if failAfterInsert {
                failAfterInsert = false
                throw URLError(.networkConnectionLost)
            }
            return (200, try JSONSerialization.data(withJSONObject: payload))
        }
        let key = calendarID + "/" + parts.last!
        switch method {
        case "GET":
            guard let payload = events[key] else { return (404, Data()) }
            var result = payload
            result["id"] = parts.last!
            return (200, try JSONSerialization.data(withJSONObject: result))
        case "PATCH", "PUT":
            let payload = try body(request)
            events[key] = payload
            return (200, try JSONSerialization.data(withJSONObject: payload))
        case "DELETE":
            events.removeValue(forKey: key)
            return (204, Data())
        default:
            XCTFail("Unexpected method \(method)")
            return (500, Data())
        }
    }

    private func body(_ request: URLRequest) throws -> [String: Any] {
        var data = request.httpBody ?? Data()
        if data.isEmpty, let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let count = stream.read(&buffer, maxLength: buffer.count)
                guard count > 0 else { break }
                data.append(buffer, count: count)
            }
        }
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }
}

private final class MirrorURLProtocol: URLProtocol {
    static var handler: ((URLRequest) throws -> (Int, Data))?
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        do {
            let (status, data) = try Self.handler!(request)
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    override func stopLoading() {}
}
