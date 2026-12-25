import Foundation

struct GoogleCalendarAPI {
    private let session: URLSession
    private let baseEndpoint: URL
    private static let defaultEndpoint = URL(string: "https://www.googleapis.com/calendar/v3")!

    init(session: URLSession = .shared, baseEndpoint: URL = GoogleCalendarAPI.defaultEndpoint) {
        self.session = session
        self.baseEndpoint = baseEndpoint
    }

    func fetchDay(accessToken: String, day: Date, calendar: Calendar = .current) async throws -> GoogleCalendarDay {
        try await fetchDays(accessToken: accessToken, startingAt: day, count: 1, calendar: calendar)
    }

    func fetchDays(accessToken: String, startingAt day: Date, count: Int,
                   calendar: Calendar = .current) async throws -> GoogleCalendarDay {
        let startOfDay = calendar.startOfDay(for: day)
        guard count > 0,
              let nextDay = calendar.date(byAdding: .day, value: count, to: startOfDay) else {
            throw GoogleCalendarAPIError.invalidDay
        }
        let boundsFormatter = ISO8601DateFormatter()
        boundsFormatter.timeZone = calendar.timeZone
        boundsFormatter.formatOptions = [.withInternetDateTime]
        let sources = try await fetchCalendars(accessToken: accessToken)
        let parser = EventParser(calendar: calendar)
        var events: [GoogleCalendarEvent] = []
        for source in sources {
            events.append(contentsOf: try await fetchEvents(
                for: source, accessToken: accessToken, startOfDay: startOfDay,
                nextDay: nextDay, boundsFormatter: boundsFormatter,
                calendar: calendar, parser: parser
            ))
        }
        events.sort { lhs, rhs in
            if lhs.start != rhs.start { return lhs.start < rhs.start }
            if lhs.calendarID != rhs.calendarID { return lhs.calendarID < rhs.calendarID }
            return lhs.id < rhs.id
        }
        return GoogleCalendarDay(calendars: sources, events: events)
    }

    func accountID(accessToken: String) async throws -> String {
        var pageToken: String?
        var seenPageTokens = Set<String>()
        repeat {
            var components = URLComponents(url: calendarListURL(), resolvingAgainstBaseURL: false)!
            if let pageToken { components.queryItems = [URLQueryItem(name: "pageToken", value: pageToken)] }
            let data = try await requestData(url: components.url!, accessToken: accessToken)
            let page: CalendarListPage
            do { page = try JSONDecoder().decode(CalendarListPage.self, from: data) }
            catch { throw GoogleCalendarAPIError.invalidResponse }
            if let id = page.items.first(where: { $0.primary == true })?.id, !id.isEmpty {
                return id
            }
            pageToken = page.nextPageToken
            if let pageToken, !seenPageTokens.insert(pageToken).inserted {
                throw GoogleCalendarAPIError.paginationCycle
            }
        } while pageToken != nil
        throw GoogleCalendarAPIError.invalidResponse
    }

    func createMacJournalCalendar(accessToken: String) async throws -> String {
        let url = URL(string: "\(baseEndpoint.absoluteString)/calendars")!
        let data = try await requestData(url: url, method: "POST", body: ["summary": "MacJournal"], accessToken: accessToken)
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let id = object["id"] as? String, !id.isEmpty else {
            throw GoogleCalendarAPIError.invalidResponse
        }
        return id
    }

    func savePlannerEvent(_ event: PlannerEvent, calendarID: String, accessToken: String, calendar: Calendar = .current) async throws {
        let eventID = Self.plannerEventID(event.id)
        let url = eventURL(calendarID: calendarID, eventID: eventID)
        let payload = try plannerEventPayload(event, calendar: calendar)
        do {
            _ = try await requestData(url: url, accessToken: accessToken)
            _ = try await requestData(url: url, method: "PATCH", body: payload, accessToken: accessToken)
        } catch GoogleCalendarAPIError.http(404, _) {
            do {
                _ = try await requestData(url: urlForEvents(calendarID: calendarID), method: "POST",
                                          body: payload.merging(["id": eventID]) { _, new in new }, accessToken: accessToken)
            } catch GoogleCalendarAPIError.http(409, _) {
                _ = try await requestData(url: url, method: "PATCH", body: payload, accessToken: accessToken)
            }
        }
    }

    func deletePlannerEvent(id: UUID, calendarID: String, accessToken: String) async throws {
        _ = try await requestData(url: eventURL(calendarID: calendarID, eventID: Self.plannerEventID(id)),
                                  method: "DELETE", accessToken: accessToken, acceptedStatuses: [404, 410])
    }

    func fetchPlannerEvent(id: UUID, calendarID: String, accessToken: String, calendar: Calendar = .current) async throws -> GoogleCalendarEvent? {
        let (data, status) = try await request(
            url: eventURL(calendarID: calendarID, eventID: Self.plannerEventID(id)),
            accessToken: accessToken, acceptedStatuses: [404, 410]
        )
        guard status != 404 && status != 410 else { return nil }
        let item: APIEvent
        do { item = try JSONDecoder().decode(APIEvent.self, from: data) }
        catch { throw GoogleCalendarAPIError.invalidResponse }
        guard item.status != "cancelled" else { return nil }
        let source = GoogleCalendarSource(id: calendarID, name: "MacJournal")
        return try EventParser(calendar: calendar).event(
            from: item, source: source,
            namespacedID: calendarID + "\u{0}" + Self.plannerEventID(id)
        )
    }

    static func plannerEventID(_ id: UUID) -> String {
        "macjournal" + id.uuidString.lowercased().replacingOccurrences(of: "-", with: "")
    }

    private func plannerEventPayload(_ event: PlannerEvent, calendar: Calendar) throws -> [String: Any] {
        if let remoteEvent = event.remoteEvent {
            let formatter = ISO8601DateFormatter()
            formatter.timeZone = calendar.timeZone
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let start: [String: String]
            let end: [String: String]
            if remoteEvent.isAllDay {
                let allDayFormatter = DateFormatter()
                allDayFormatter.calendar = calendar
                allDayFormatter.timeZone = calendar.timeZone
                allDayFormatter.locale = Locale(identifier: "en_US_POSIX")
                allDayFormatter.dateFormat = "yyyy-MM-dd"
                start = ["date": allDayFormatter.string(from: remoteEvent.start)]
                end = ["date": allDayFormatter.string(from: remoteEvent.end)]
            } else {
                start = ["dateTime": formatter.string(from: remoteEvent.start), "timeZone": calendar.timeZone.identifier]
                end = ["dateTime": formatter.string(from: remoteEvent.end), "timeZone": calendar.timeZone.identifier]
            }
            return ["summary": event.title, "start": start, "end": end]
        }
        let day = calendar.startOfDay(for: event.date)
        func time(at minute: Int) -> Date? {
            if minute == 1440 { return calendar.date(byAdding: .day, value: 1, to: day) }
            return calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: day)
        }
        guard let start = time(at: event.startMinute),
              let end = time(at: event.endMinute), end > start else {
            throw GoogleCalendarAPIError.invalidDay
        }
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = calendar.timeZone
        formatter.formatOptions = [.withInternetDateTime]
        return ["summary": event.title,
                "start": ["dateTime": formatter.string(from: start), "timeZone": calendar.timeZone.identifier],
                "end": ["dateTime": formatter.string(from: end), "timeZone": calendar.timeZone.identifier]]
    }

    private func calendarListURL() -> URL {
        URL(string: "\(baseEndpoint.absoluteString)/users/me/calendarList")!
    }

    private func urlForEvents(calendarID: String) -> URL {
        URL(string: "\(baseEndpoint.absoluteString)/calendars/\(Self.pathSegment(calendarID))/events")!
    }

    private func eventURL(calendarID: String, eventID: String) -> URL {
        URL(string: "\(urlForEvents(calendarID: calendarID).absoluteString)/\(Self.pathSegment(eventID))")!
    }

    private static func pathSegment(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"))!
    }

    private func fetchCalendars(accessToken: String) async throws -> [GoogleCalendarSource] {
        var pageToken: String?
        var seenPageTokens = Set<String>()
        var sourcesByID: [String: GoogleCalendarSource] = [:]
        repeat {
            var components = URLComponents(url: baseEndpoint, resolvingAgainstBaseURL: false)!
            components.percentEncodedPath += "/users/me/calendarList"
            components.queryItems = [
                URLQueryItem(name: "showHidden", value: "true"),
                URLQueryItem(name: "minAccessRole", value: "reader"),
                URLQueryItem(name: "showDeleted", value: "false"),
                URLQueryItem(name: "maxResults", value: "250")
            ]
            if let pageToken { components.queryItems?.append(URLQueryItem(name: "pageToken", value: pageToken)) }
            let data = try await requestData(url: components.url!, accessToken: accessToken)
            let page: CalendarListPage
            do { page = try JSONDecoder().decode(CalendarListPage.self, from: data) }
            catch { throw GoogleCalendarAPIError.invalidResponse }
            for item in page.items where item.deleted != true && ["reader", "writer", "owner"].contains(item.accessRole ?? "") {
                guard let id = item.id, !id.isEmpty else { throw GoogleCalendarAPIError.invalidResponse }
                let override = item.summaryOverride?.isEmpty == false ? item.summaryOverride : nil
                let name = override ?? (item.summary?.isEmpty == false ? item.summary! : id)
                let source = GoogleCalendarSource(id: id, name: name)
                if override != nil {
                    sourcesByID[id] = source
                } else if sourcesByID[id] == nil {
                    sourcesByID[id] = source
                }
            }
            pageToken = page.nextPageToken
            if let pageToken, !seenPageTokens.insert(pageToken).inserted { throw GoogleCalendarAPIError.paginationCycle }
        } while pageToken != nil
        return sourcesByID.values.sorted { $0.id < $1.id }
    }

    private func fetchEvents(for source: GoogleCalendarSource, accessToken: String, startOfDay: Date, nextDay: Date, boundsFormatter: ISO8601DateFormatter, calendar: Calendar, parser: EventParser) async throws -> [GoogleCalendarEvent] {
        var pageToken: String?
        var seenPageTokens = Set<String>()
        var eventsByID: [String: GoogleCalendarEvent] = [:]
        repeat {
            let encodedID = source.id.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"))!
            var components = URLComponents(url: baseEndpoint, resolvingAgainstBaseURL: false)!
            components.percentEncodedPath += "/calendars/\(encodedID)/events"
            components.queryItems = [
                URLQueryItem(name: "timeMin", value: boundsFormatter.string(from: startOfDay)),
                URLQueryItem(name: "timeMax", value: boundsFormatter.string(from: nextDay)),
                URLQueryItem(name: "timeZone", value: calendar.timeZone.identifier),
                URLQueryItem(name: "singleEvents", value: "true"),
                URLQueryItem(name: "orderBy", value: "startTime"),
                URLQueryItem(name: "showDeleted", value: "false"),
                URLQueryItem(name: "maxResults", value: "2500")
            ]
            if let pageToken { components.queryItems?.append(URLQueryItem(name: "pageToken", value: pageToken)) }
            let data = try await requestData(url: components.url!, accessToken: accessToken)
            let page: EventPage
            do { page = try JSONDecoder().decode(EventPage.self, from: data) }
            catch { throw GoogleCalendarAPIError.invalidResponse }
            for item in page.items {
                guard let providerID = item.id, !providerID.isEmpty else {
                    if item.status != "cancelled" { throw GoogleCalendarAPIError.malformedEvent(item.id) }
                    continue
                }
                let key = source.id + "\u{0}" + providerID
                if item.status == "cancelled" {
                    eventsByID.removeValue(forKey: key)
                    continue
                }
                let event = try parser.event(from: item, source: source, namespacedID: key)
                eventsByID[key] = event
            }
            pageToken = page.nextPageToken
            if let pageToken, !seenPageTokens.insert(pageToken).inserted { throw GoogleCalendarAPIError.paginationCycle }
        } while pageToken != nil
        return eventsByID.values.filter { $0.start < nextDay && $0.end > startOfDay }
    }

    private func requestData(url: URL, method: String = "GET", body: [String: Any]? = nil,
                             accessToken: String, acceptedStatuses: Set<Int> = []) async throws -> Data {
        try await request(url: url, method: method, body: body, accessToken: accessToken,
                          acceptedStatuses: acceptedStatuses).data
    }

    private func request(url: URL, method: String = "GET", body: [String: Any]? = nil,
                         accessToken: String, acceptedStatuses: Set<Int> = []) async throws -> (data: Data, status: Int) {
        // The planner owns its offline snapshot. HTTP cache validators can otherwise
        // leak onto DELETE requests and cause Google to reject them with HTTP 412.
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpMethod = method
        if let body {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw GoogleCalendarAPIError.network
        }
        guard let httpResponse = response as? HTTPURLResponse else { throw GoogleCalendarAPIError.invalidResponse }
        guard (200..<300).contains(httpResponse.statusCode) || acceptedStatuses.contains(httpResponse.statusCode) else {
            throw GoogleCalendarAPIError.http(httpResponse.statusCode, insufficientScopes: httpResponse.statusCode == 403 && Self.isInsufficientScopeError(data))
        }
        return (data, httpResponse.statusCode)
    }

    private static func isInsufficientScopeError(_ data: Data) -> Bool {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let error = object["error"] as? [String: Any] else { return false }
        let errors = error["errors"] as? [[String: Any]] ?? []
        let details = error["details"] as? [[String: Any]] ?? []
        return errors.contains { ["insufficientPermissions", "insufficientScope"].contains($0["reason"] as? String ?? "") }
            || details.contains { ($0["reason"] as? String) == "ACCESS_TOKEN_SCOPE_INSUFFICIENT" }
    }

    private struct CalendarListPage: Decodable {
        let items: [CalendarListItem]
        let nextPageToken: String?
        private enum CodingKeys: String, CodingKey { case items, nextPageToken }
        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            items = try container.decodeIfPresent([CalendarListItem].self, forKey: .items) ?? []
            nextPageToken = try container.decodeIfPresent(String.self, forKey: .nextPageToken)
        }
    }

    private struct CalendarListItem: Decodable {
        let id: String?
        let summary: String?
        let summaryOverride: String?
        let accessRole: String?
        let deleted: Bool?
        let primary: Bool?
    }

    private struct EventPage: Decodable {
        let items: [APIEvent]
        let nextPageToken: String?
        private enum CodingKeys: String, CodingKey { case items, nextPageToken }
        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            items = try container.decodeIfPresent([APIEvent].self, forKey: .items) ?? []
            nextPageToken = try container.decodeIfPresent(String.self, forKey: .nextPageToken)
        }
    }

    private struct APIEvent: Decodable {
        let id: String?
        let status: String?
        let summary: String?
        let location: String?
        let description: String?
        let htmlLink: String?
        let start: APITime?
        let end: APITime?
    }

    private struct APITime: Decodable {
        let dateTime: String?
        let date: String?
    }

    private struct EventParser {
        let calendar: Calendar
        let timestampFormatter: ISO8601DateFormatter
        let standardTimestampFormatter: ISO8601DateFormatter
        let allDayFormatter: DateFormatter

        init(calendar: Calendar) {
            self.calendar = calendar
            let timestampFormatter = ISO8601DateFormatter()
            timestampFormatter.timeZone = calendar.timeZone
            timestampFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            self.timestampFormatter = timestampFormatter
            let standardTimestampFormatter = ISO8601DateFormatter()
            standardTimestampFormatter.timeZone = calendar.timeZone
            standardTimestampFormatter.formatOptions = [.withInternetDateTime]
            self.standardTimestampFormatter = standardTimestampFormatter
            let allDayFormatter = DateFormatter()
            allDayFormatter.calendar = calendar
            allDayFormatter.timeZone = calendar.timeZone
            allDayFormatter.locale = Locale(identifier: "en_US_POSIX")
            allDayFormatter.dateFormat = "yyyy-MM-dd"
            self.allDayFormatter = allDayFormatter
        }

        func event(from item: APIEvent, source: GoogleCalendarSource, namespacedID: String) throws -> GoogleCalendarEvent {
            guard let id = item.id, !id.isEmpty, let startSpec = item.start, let endSpec = item.end else {
                throw GoogleCalendarAPIError.malformedEvent(item.id)
            }
            let start: Date
            let end: Date
            let allDay: Bool
            if let startText = startSpec.date, let endText = endSpec.date,
               let parsedStart = allDayFormatter.date(from: startText), let parsedEnd = allDayFormatter.date(from: endText),
               allDayFormatter.string(from: parsedStart) == startText, allDayFormatter.string(from: parsedEnd) == endText {
                start = parsedStart
                end = parsedEnd
                allDay = true
            } else if startSpec.date == nil, endSpec.date == nil,
                      let startText = startSpec.dateTime, let endText = endSpec.dateTime,
                      let parsedStart = parseTimestamp(startText), let parsedEnd = parseTimestamp(endText) {
                start = parsedStart
                end = parsedEnd
                allDay = false
            } else {
                throw GoogleCalendarAPIError.malformedEvent(id)
            }
            guard end > start else { throw GoogleCalendarAPIError.malformedEvent(id) }
            return GoogleCalendarEvent(
                id: namespacedID, title: item.summary?.isEmpty == false ? item.summary! : "Untitled event",
                start: start, end: end, isAllDay: allDay, location: item.location,
                details: item.description, htmlLink: item.htmlLink.flatMap(URL.init(string:)),
                calendarID: source.id, calendarName: source.name
            )
        }

        private func parseTimestamp(_ value: String) -> Date? {
            timestampFormatter.date(from: value) ?? standardTimestampFormatter.date(from: value)
        }
    }
}

enum GoogleCalendarAPIError: Error, LocalizedError {
    case invalidDay
    case network
    case invalidResponse
    case http(Int, insufficientScopes: Bool = false)
    case paginationCycle
    case malformedEvent(String?)

    var isUnauthorized: Bool {
        if case .http(401, _) = self { return true }
        return false
    }

    var requiresReconnect: Bool {
        if case .http(_, insufficientScopes: true) = self { return true }
        return false
    }

    var errorDescription: String? {
        switch self {
        case .invalidDay: return "Could not determine the next calendar day."
        case .network: return "Could not connect to Google Calendar. Check your connection and try again."
        case .invalidResponse: return "Google Calendar returned an unreadable response."
        case .http(let status, let insufficientScopes):
            if insufficientScopes { return "Google Calendar permission is insufficient. Reconnect your Google account and approve calendar reading plus restricted MacJournal event syncing." }
            switch status {
            case 401: return "Google Calendar authorization expired. Reconnect your Google account."
            case 403: return "Google Calendar access was denied. Enable the Calendar API in the OAuth client’s Google Cloud project and approve the requested restricted calendar access."
            case 429: return "Google Calendar rate limit reached. Wait before refreshing again; cached events are kept."
            default: return "Google Calendar request failed (HTTP \(status))."
            }
        case .paginationCycle: return "Google Calendar returned a repeated page token; the calendar could not be fully loaded."
        case .malformedEvent(let id): return "Google Calendar returned an event with invalid start or end times\(id.map { " (\($0))" } ?? ""). Refresh the calendar after correcting the event."
        }
    }
}
