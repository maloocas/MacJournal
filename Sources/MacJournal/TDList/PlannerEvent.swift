import Foundation

struct PlannerEvent: Identifiable, Equatable, Codable {
    let id: UUID
    var checklistItemID: UUID?
    var date: Date
    var title: String
    var startMinute: Int
    var durationMinutes: Int
    var remoteEvent: GoogleCalendarEvent?

    var endMinute: Int { startMinute + durationMinutes }

    func isLinked(to taskID: UUID, on date: Date?) -> Bool {
        checklistItemID == taskID && (date.map { Calendar.current.isDate(self.date, inSameDayAs: $0) } ?? true)
    }

    var allowsMouseTimeEditing: Bool {
        guard let remoteEvent else { return true }
        let day = Calendar.current.startOfDay(for: remoteEvent.start)
        guard let nextDay = Calendar.current.date(byAdding: .day, value: 1, to: day) else { return false }
        return !remoteEvent.isAllDay && remoteEvent.end <= nextDay
            && remoteEvent.end.timeIntervalSince(remoteEvent.start) >= Double(minimumDurationMinutes * 60)
    }

    var minimumDurationMinutes: Int { checklistItemID == nil ? 15 : 1 }

    init(id: UUID = UUID(), date: Date, title: String, startMinute: Int, durationMinutes: Int = 30,
         remoteEvent: GoogleCalendarEvent? = nil, checklistItemID: UUID? = nil) {
        self.id = id
        self.checklistItemID = checklistItemID
        self.date = Calendar.current.startOfDay(for: date)
        self.title = title
        self.remoteEvent = remoteEvent
        self.durationMinutes = durationMinutes
        self.startMinute = startMinute
        if remoteEvent == nil {
            setLocalTiming(startMinute: startMinute, durationMinutes: durationMinutes)
        }
    }

    mutating func setLocalTiming(startMinute: Int, durationMinutes: Int) {
        remoteEvent = nil
        let duration = checklistItemID == nil ? Self.normalizedDuration(durationMinutes) : Self.checklistDuration(durationMinutes)
        let start = checklistItemID == nil ? startMinute / 15 * 15 : startMinute
        self.durationMinutes = duration
        self.startMinute = min(1440 - duration, max(0, start))
    }

    static func checklistDuration(_ minutes: Int) -> Int { min(1440, max(1, minutes)) }

    static func fromRemote(_ remote: GoogleCalendarEvent, id: UUID, checklistItemID: UUID? = nil,
                           calendar: Calendar = .current) -> PlannerEvent {
        let date = calendar.startOfDay(for: remote.start)
        let components = calendar.dateComponents([.hour, .minute], from: remote.start)
        let startMinute = (components.hour ?? 0) * 60 + (components.minute ?? 0)
        let durationMinutes = max(1, Int(ceil(remote.end.timeIntervalSince(remote.start) / 60)))
        var event = PlannerEvent(id: id, date: date, title: remote.title, startMinute: startMinute,
                                 durationMinutes: durationMinutes, remoteEvent: remote, checklistItemID: checklistItemID)
        event.date = date
        return event
    }

    private static func normalizedDuration(_ minutes: Int) -> Int {
        guard minutes < 1440 else { return 1440 }
        guard minutes > 0 else { return 15 }
        return ((minutes + 14) / 15) * 15
    }

    private enum CodingKeys: String, CodingKey { case id, date, title, startMinute, durationMinutes, remoteEvent, checklistItemID }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let id = try container.decode(UUID.self, forKey: .id)
        let date = try container.decode(Date.self, forKey: .date)
        let title = try container.decode(String.self, forKey: .title)
        let start = try container.decode(Int.self, forKey: .startMinute)
        let duration = try container.decode(Int.self, forKey: .durationMinutes)
        let remote = try container.decodeIfPresent(GoogleCalendarEvent.self, forKey: .remoteEvent)
        let checklistItemID = try container.decodeIfPresent(UUID.self, forKey: .checklistItemID)
        self.init(id: id, date: date, title: title, startMinute: start, durationMinutes: duration,
                  remoteEvent: remote, checklistItemID: checklistItemID)
        if remote != nil {
            self.date = date
        } else if (1...1440).contains(duration), (0...(1440 - duration)).contains(start) {
            // A detached Daily block can still have a valid, non-quarter-hour time.
            startMinute = start
            durationMinutes = duration
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(date, forKey: .date)
        try container.encode(title, forKey: .title)
        try container.encode(startMinute, forKey: .startMinute)
        try container.encode(durationMinutes, forKey: .durationMinutes)
        try container.encodeIfPresent(remoteEvent, forKey: .remoteEvent)
        try container.encodeIfPresent(checklistItemID, forKey: .checklistItemID)
    }
}

