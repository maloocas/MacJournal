import Foundation

// Local planner records are the only writable event source. Calendar IDs are remembered
// from calendars.insert, never selected by name from the readable calendar list.
@MainActor
final class GoogleCalendarPlannerMirror {
    struct Account: Codable {
        let calendarID: String
        var uploadedEvents: [PlannerEvent] = []
        // Persist intent before a request: an interrupted upload can still be deleted later.
        var pendingEventIDs: Set<UUID> = []
    }

    private let url: URL
    private var accounts: [String: Account]?

    init(directory: URL) {
        url = directory.appendingPathComponent("planner-mirror.json")
    }

    func synchronize(events: [PlannerEvent], accountID: String, api: GoogleCalendarAPI,
                     accessToken: String, applyRemote: (PlannerEvent, PlannerEvent?) -> Bool,
                     checkValidity: () throws -> Void) async throws -> String {
        try load()
        if accounts?[accountID] == nil {
            let calendarID = try await api.createMacJournalCalendar(accessToken: accessToken)
            try checkValidity()
            accounts?[accountID] = Account(calendarID: calendarID)
            try save()
        }
        guard var account = accounts?[accountID] else { throw GoogleCalendarAPIError.invalidResponse }
        try save()
        var baseline = Dictionary(uniqueKeysWithValues: account.uploadedEvents.map { ($0.id, $0) })
        let desiredIDs = Set(events.map(\.id))
        let deletedIDs = Set(baseline.keys).union(account.pendingEventIDs).subtracting(desiredIDs)
        for id in deletedIDs.sorted(by: { $0.uuidString < $1.uuidString }) {
            try checkValidity()
            try await api.deletePlannerEvent(id: id, calendarID: account.calendarID, accessToken: accessToken)
            try checkValidity()
            baseline.removeValue(forKey: id)
            account.pendingEventIDs.remove(id)
            account.uploadedEvents = Array(baseline.values)
            accounts?[accountID] = account
            try save()
        }
        for event in events {
            try checkValidity()
            var remote: GoogleCalendarEvent?
            if baseline[event.id] != nil {
                // An exact-ID read finds moves outside the selected day and cancelled events.
                remote = try await api.fetchPlannerEvent(id: event.id, calendarID: account.calendarID, accessToken: accessToken)
                try checkValidity()
                if remote == nil {
                    // Remote deletion wins over a stale local edit; never resurrect it.
                    if applyRemote(event, nil) {
                        baseline.removeValue(forKey: event.id)
                        account.pendingEventIDs.remove(event.id)
                        account.uploadedEvents = Array(baseline.values)
                        accounts?[accountID] = account
                        try save()
                    }
                    continue
                }
            }
            if baseline[event.id] != event || account.pendingEventIDs.contains(event.id) {
                account.pendingEventIDs.insert(event.id)
                accounts?[accountID] = account
                try save()
                try await api.savePlannerEvent(event, calendarID: account.calendarID, accessToken: accessToken)
                try checkValidity()
                remote = try await api.fetchPlannerEvent(id: event.id, calendarID: account.calendarID, accessToken: accessToken)
                try checkValidity()
            }
            guard let remote else { throw GoogleCalendarAPIError.invalidResponse }
            let updated = PlannerEvent.fromRemote(remote, id: event.id, checklistItemID: event.checklistItemID)
            // The store compares against the pre-request record, preserving concurrent edits.
            // Acknowledge the baseline only after applying the local record.
            if (updated == event || applyRemote(event, updated)),
               baseline[event.id] != updated || account.pendingEventIDs.contains(event.id) {
                baseline[event.id] = updated
                account.pendingEventIDs.remove(event.id)
                account.uploadedEvents = Array(baseline.values)
                accounts?[accountID] = account
                try save()
            }
        }
        return account.calendarID
    }

    func hides(_ event: GoogleCalendarEvent, accountID: String?, localEvents: [PlannerEvent]) -> Bool {
        guard let accountID, let account = accounts?[accountID], event.calendarID == account.calendarID else { return false }
        let matches: (UUID) -> Bool = {
            event.id == account.calendarID + "\u{0}" + GoogleCalendarAPI.plannerEventID($0)
        }
        return account.uploadedEvents.contains { matches($0.id) }
            || account.pendingEventIDs.contains(where: matches)
            || localEvents.contains { matches($0.id) }
    }

    func load() throws {
        guard accounts == nil else { return }
        if FileManager.default.fileExists(atPath: url.path) {
            accounts = try JSONDecoder().decode([String: Account].self, from: Data(contentsOf: url))
        } else {
            accounts = [:]
        }
    }

    private func save() throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(accounts ?? [:]).write(to: url, options: [.atomic])
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
