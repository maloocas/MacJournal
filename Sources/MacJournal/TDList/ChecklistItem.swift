import Foundation

// MARK: - Checklist Item Model

struct ChecklistItem: Identifiable, Equatable, Codable {
    struct Priority: RawRepresentable, Codable, Hashable {
        let rawValue: String

        // Keep existing persisted IDs while allowing new, UUID-backed sections.
        static let p0 = Priority(rawValue: "P0")
        static let p1 = Priority(rawValue: "P1")
        static let p2 = Priority(rawValue: "P2")
        static let p3 = Priority(rawValue: "P3")
        static let p4 = Priority(rawValue: "P4")
        static let defaults: [Priority] = [.p0, .p1, .p2, .p3, .p4]

        init(rawValue: String) {
            self.rawValue = rawValue
        }

        init(from decoder: Decoder) throws {
            self.init(rawValue: try decoder.singleValueContainer().decode(String.self))
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            try container.encode(rawValue)
        }

        var title: String {
            self == .p3 ? "Meetings" : (self == .p4 ? "Daily" : rawValue)
        }
    }

    let id: UUID
    var priority: Priority
    var text: String
    var isChecked: Bool
    var durationMinutes: Int

    private enum CodingKeys: String, CodingKey {
        case id
        case priority
        case text
        case isChecked
        case durationMinutes
    }

    init(id: UUID = UUID(), priority: Priority = .p1, text: String, isChecked: Bool = false, durationMinutes: Int = 30) {
        self.id = id
        self.priority = priority
        self.text = text
        self.isChecked = isChecked
        self.durationMinutes = durationMinutes > 0 ? durationMinutes : 30
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        let storedPriority = try container.decodeIfPresent(String.self, forKey: .priority)
        // Preserve tasks from the removed Upcoming section in the default category.
        if storedPriority == "Upcoming" {
            priority = .p1
        } else if let storedPriority {
            priority = Priority(rawValue: storedPriority)
        } else {
            priority = .p1
        }
        text = try container.decode(String.self, forKey: .text)
        isChecked = try container.decode(Bool.self, forKey: .isChecked)
        let storedDuration = try container.decodeIfPresent(Int.self, forKey: .durationMinutes) ?? 30
        durationMinutes = storedDuration > 0 ? storedDuration : 30
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(priority, forKey: .priority)
        try container.encode(text, forKey: .text)
        try container.encode(isChecked, forKey: .isChecked)
        try container.encode(durationMinutes, forKey: .durationMinutes)
    }
}

struct TDListDay: Codable, Equatable, Identifiable {
    var date: Date
    var items: [ChecklistItem]
    var checkedDailyIDs: Set<UUID>

    var id: Date { Calendar.current.startOfDay(for: date) }

    init(date: Date, items: [ChecklistItem], checkedDailyIDs: Set<UUID> = []) {
        self.date = date
        self.items = items
        self.checkedDailyIDs = checkedDailyIDs
    }

    private enum CodingKeys: String, CodingKey {
        case date
        case items
        case checkedDailyIDs
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        date = try container.decode(Date.self, forKey: .date)
        items = try container.decode([ChecklistItem].self, forKey: .items)
        checkedDailyIDs = try container.decodeIfPresent(Set<UUID>.self, forKey: .checkedDailyIDs) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(date, forKey: .date)
        try container.encode(items, forKey: .items)
        try container.encode(checkedDailyIDs, forKey: .checkedDailyIDs)
    }
}

extension AppData {
    /// Lift old Daily rows into definitions, keeping their original day and UUID for checks and planner links.
    func checklistStorage(today: Date) -> (days: [TDListDay], daily: [ChecklistItem], migrated: Bool) {
        var days = tdListDays ?? []
        var migrated = false
        if tdListDays == nil, checklistItems != nil || dailyRecurringTasks != nil {
            var items = checklistItems ?? []
            var ids = Set(items.map(\.id))
            for task in dailyRecurringTasks ?? [] where ids.insert(task.id).inserted {
                items.append(task.migratedChecklistItem(on: today))
                if let completed = task.lastCompletedDate, !Calendar.current.isDate(completed, inSameDayAs: today) {
                    if let i = days.firstIndex(where: { Calendar.current.isDate($0.date, inSameDayAs: completed) }) {
                        days[i].checkedDailyIDs.insert(task.id)
                    } else {
                        days.append(TDListDay(date: Calendar.current.startOfDay(for: completed), items: [], checkedDailyIDs: [task.id]))
                    }
                }
            }
            if !items.isEmpty { days.append(TDListDay(date: today, items: items)) }
            migrated = true
        }

        var daily = dailyChecklistItems ?? []
        var ids = Set(daily.map(\.id))
        for i in days.indices where days[i].items.contains(where: { $0.priority == .p4 }) {
            for var item in days[i].items where item.priority == .p4 {
                if item.isChecked { days[i].checkedDailyIDs.insert(item.id) }
                if ids.insert(item.id).inserted {
                    item.isChecked = false
                    daily.append(item)
                }
            }
            days[i].items.removeAll { $0.priority == .p4 }
            migrated = true
        }
        return (days, daily, migrated)
    }
}

struct TDListCounts: Equatable {
    let totalItems: Int
    let completedItems: Int

    init(items: [ChecklistItem]) {
        var totalItems = 0
        var completedItems = 0
        for item in items {
            totalItems += 1
            if item.isChecked {
                completedItems += 1
            }
        }
        self.totalItems = totalItems
        self.completedItems = completedItems
    }
}
