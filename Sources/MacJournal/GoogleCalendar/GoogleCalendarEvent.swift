import Foundation

struct GoogleCalendarEvent: Identifiable, Codable, Equatable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let isAllDay: Bool
    let location: String?
    let details: String?
    let htmlLink: URL?
    let calendarID: String
    let calendarName: String

    init(id: String, title: String, start: Date, end: Date, isAllDay: Bool, location: String? = nil, details: String? = nil, htmlLink: URL? = nil, calendarID: String = "primary", calendarName: String = "Primary calendar") {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.location = location
        self.details = details
        self.htmlLink = htmlLink
        self.calendarID = calendarID
        self.calendarName = calendarName
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, start, end, isAllDay, location, details, htmlLink, calendarID, calendarName
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        start = try container.decode(Date.self, forKey: .start)
        end = try container.decode(Date.self, forKey: .end)
        isAllDay = try container.decode(Bool.self, forKey: .isAllDay)
        location = try container.decodeIfPresent(String.self, forKey: .location)
        details = try container.decodeIfPresent(String.self, forKey: .details)
        htmlLink = try container.decodeIfPresent(URL.self, forKey: .htmlLink)
        calendarID = try container.decodeIfPresent(String.self, forKey: .calendarID) ?? "primary"
        calendarName = try container.decodeIfPresent(String.self, forKey: .calendarName) ?? "Primary calendar"
    }
}
