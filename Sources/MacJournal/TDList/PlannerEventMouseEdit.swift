import Foundation

enum PlannerEventMouseEdit: Equatable {
    case move
    case resizeStart
    case resizeEnd

    static func quarterHours(forTranslation translation: Double, pointsPerQuarterHour: Double) -> Int {
        let steps = (translation / pointsPerQuarterHour).rounded()
        return Int(min(96, max(-96, steps)))
    }

    func applying(to event: PlannerEvent, quarterHours: Int) -> PlannerEvent {
        let delta = min(96, max(-96, quarterHours)) * 15
        if let remote = event.remoteEvent {
            guard event.allowsMouseTimeEditing else { return event }
            let day = Calendar.current.startOfDay(for: remote.start)
            guard let nextDay = Calendar.current.date(byAdding: .day, value: 1, to: day) else { return event }
            let seconds = Double(delta * 60)
            let minimumSeconds = Double(event.minimumDurationMinutes * 60)
            var start = remote.start
            var end = remote.end
            switch self {
            case .move:
                let duration = end.timeIntervalSince(start)
                start = min(nextDay.addingTimeInterval(-duration), max(day, start.addingTimeInterval(seconds)))
                end = start.addingTimeInterval(duration)
            case .resizeStart:
                start = min(end.addingTimeInterval(-minimumSeconds), max(day, start.addingTimeInterval(seconds)))
            case .resizeEnd:
                end = min(nextDay, max(start.addingTimeInterval(minimumSeconds), end.addingTimeInterval(seconds)))
            }
            let updated = GoogleCalendarEvent(id: remote.id, title: event.title, start: start, end: end,
                                             isAllDay: false, location: remote.location, details: remote.details,
                                             htmlLink: remote.htmlLink, calendarID: remote.calendarID, calendarName: remote.calendarName)
            return PlannerEvent.fromRemote(updated, id: event.id, checklistItemID: event.checklistItemID)
        }
        var adjusted = event
        switch self {
        case .move:
            adjusted.startMinute = min(1440 - event.durationMinutes, max(0, event.startMinute + delta))
        case .resizeStart:
            adjusted.startMinute = min(event.endMinute - event.minimumDurationMinutes, max(0, event.startMinute + delta))
            adjusted.durationMinutes = event.endMinute - adjusted.startMinute
        case .resizeEnd:
            let end = min(1440, max(event.startMinute + event.minimumDurationMinutes, event.endMinute + delta))
            adjusted.durationMinutes = end - event.startMinute
        }
        return adjusted
    }
}
