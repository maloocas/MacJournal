import Foundation

enum PlannerTimelineEntry: Identifiable {
    case local(PlannerEvent, startMinute: Double, endMinute: Double)
    case google(GoogleCalendarEvent, startMinute: Double, endMinute: Double)

    var id: String {
        switch self {
        case .local(let event, _, _): return "local:\(event.id)"
        case .google(let event, _, _): return "google:\(event.id)"
        }
    }

    var title: String {
        switch self {
        case .local(let event, _, _): return event.title
        case .google(let event, _, _): return event.title
        }
    }

    var startMinute: Double {
        switch self {
        case .local(_, let start, _): return start
        case .google(_, let start, _): return start
        }
    }


    var endMinute: Double {
        switch self {
        case .local(_, _, let end): return end
        case .google(_, _, let end): return end
        }
    }

    var isGoogle: Bool {
        if case .google = self { return true }
        return false
    }

    static func localEntry(_ event: PlannerEvent, on day: Date, calendar: Calendar = .current) -> Self? {
        if let remote = event.remoteEvent {
            guard !remote.isAllDay else { return nil }
            guard let entry = googleEntry(remote, on: day, calendar: calendar) else { return nil }
            return .local(event, startMinute: entry.startMinute, endMinute: entry.endMinute)
        }
        guard calendar.isDate(event.date, inSameDayAs: day) else { return nil }
        return .local(event, startMinute: Double(event.startMinute), endMinute: Double(event.endMinute))
    }

    static func googleEntry(_ event: GoogleCalendarEvent, on day: Date, calendar: Calendar = .current) -> Self? {
        guard !event.isAllDay else { return nil }
        let startOfDay = calendar.startOfDay(for: day)
        guard let endOfDay = calendar.date(byAdding: .day, value: 1, to: startOfDay),
              event.end > startOfDay, event.start < endOfDay else { return nil }
        func wallMinute(_ date: Date) -> Double {
            let parts = calendar.dateComponents([.hour, .minute, .second, .nanosecond], from: date)
            return Double((parts.hour ?? 0) * 60 + (parts.minute ?? 0))
                + Double(parts.second ?? 0) / 60 + Double(parts.nanosecond ?? 0) / 60_000_000_000
        }
        let clippedStart = max(event.start, startOfDay)
        let clippedEnd = min(event.end, endOfDay)
        let start = clippedStart == startOfDay ? 0 : wallMinute(clippedStart)
        var end = clippedEnd == endOfDay ? 1440 : wallMinute(clippedEnd)
        if end <= start {
            end = min(1440, start + clippedEnd.timeIntervalSince(clippedStart) / 60)
        }
        guard end > start else { return nil }
        return .google(event, startMinute: start, endMinute: end)
    }

}
