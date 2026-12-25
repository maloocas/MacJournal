import Foundation

struct GoogleCalendarSource: Identifiable, Codable, Equatable {
    let id: String
    let name: String

    init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

struct GoogleCalendarDay: Equatable {
    let calendars: [GoogleCalendarSource]
    let events: [GoogleCalendarEvent]

    init(calendars: [GoogleCalendarSource], events: [GoogleCalendarEvent]) {
        self.calendars = calendars
        self.events = events
    }
}
