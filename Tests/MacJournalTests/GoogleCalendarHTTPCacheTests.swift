import Foundation
import Network
import XCTest
@testable import MacJournal

final class GoogleCalendarHTTPCacheTests: XCTestCase {
    func testCachedEventDoesNotPreventDeletion() async throws {
        let server = try CalendarCacheServer()
        let endpoint = try await server.start()
        defer { server.stop() }

        let cache = URLCache(memoryCapacity: 1_048_576, diskCapacity: 0)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = cache
        configuration.timeoutIntervalForRequest = 5
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let id = UUID()
        let eventURL = endpoint.appendingPathComponent("calendars/calendar/events/" + GoogleCalendarAPI.plannerEventID(id))
        var read = URLRequest(url: eventURL)
        read.setValue("Bearer token", forHTTPHeaderField: "Authorization")
        read.setValue("application/json", forHTTPHeaderField: "Accept")

        // Seed the real HTTP cache, not a URLProtocol stub: CFNetwork adds the
        // conditional DELETE header after the request object leaves the API.
        let (_, response) = try await session.data(for: read)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
        let cached = try XCTUnwrap(cache.cachedResponse(for: read))
        XCTAssertEqual((cached.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "ETag"), "\"v1\"")

        let api = GoogleCalendarAPI(session: session, baseEndpoint: endpoint)
        try await api.deletePlannerEvent(id: id, calendarID: "calendar", accessToken: "token")
        let deleted = try await api.fetchPlannerEvent(id: id, calendarID: "calendar", accessToken: "token")
        XCTAssertNil(deleted, "Deletion must reach the server even when an event read is cached")
    }
}

private final class CalendarCacheServer {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "CalendarCacheServer")
    private var deleted = false

    init() throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else { connection.cancel(); return }
            connection.start(queue: self.queue)
            self.receive(connection, buffer: Data())
        }
    }

    func start() async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            listener.stateUpdateHandler = { [weak self] state in
                guard let self else { return }
                switch state {
                case .ready:
                    self.listener.stateUpdateHandler = nil
                    continuation.resume(returning: URL(string: "http://127.0.0.1:\(self.listener.port!.rawValue)/calendar/v3")!)
                case .failed(let error):
                    self.listener.stateUpdateHandler = nil
                    continuation.resume(throwing: error)
                default: break
                }
            }
            listener.start(queue: queue)
        }
    }

    func stop() {
        listener.cancel()
    }

    private func receive(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [self] data, _, complete, error in
            var buffer = buffer
            if let data { buffer.append(data) }
            guard let headers = String(data: buffer, encoding: .utf8), headers.contains("\r\n\r\n") else {
                if complete || error != nil { connection.cancel() }
                else { receive(connection, buffer: buffer) }
                return
            }
            let conditional = headers.lowercased().contains("\r\nif-none-match:")
                || headers.lowercased().contains("\r\nif-match:")
            let status: String
            let body: String
            if headers.hasPrefix("DELETE ") {
                status = conditional ? "412 Precondition Failed" : "204 No Content"
                body = ""
                if !conditional { deleted = true }
            } else if deleted {
                status = "404 Not Found"
                body = ""
            } else if conditional {
                status = "304 Not Modified"
                body = ""
            } else {
                status = "200 OK"
                body = #"{"id":"event","summary":"Cached event","start":{"dateTime":"2026-05-12T09:00:00Z"},"end":{"dateTime":"2026-05-12T10:00:00Z"}}"#
            }
            let response = "HTTP/1.1 \(status)\r\nContent-Type: application/json\r\nCache-Control: private, max-age=0, must-revalidate, no-transform\r\nETag: \"v1\"\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
            connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in connection.cancel() })
        }
    }
}
