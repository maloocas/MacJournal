import Foundation

// MARK: - Goal Model

struct Goal: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var text: String
    var dueDate: Date?
    var createdAt: Date = Date()

    init(id: UUID = UUID(), text: String, dueDate: Date? = nil, createdAt: Date = Date()) {
        self.id = id
        self.text = text
        self.dueDate = dueDate
        self.createdAt = createdAt
    }
}

struct NextGoalDeadline {
    let dueDate: Date
    let goals: [Goal]

    init?(goals: [Goal], now: Date, calendar: Calendar) {
        let today = calendar.startOfDay(for: now)
        guard let first = goals.lazy.compactMap(\.dueDate).filter({ $0 >= today }).min(),
              let day = calendar.dateInterval(of: .day, for: first) else { return nil }

        dueDate = day.start
        self.goals = goals.filter { goal in
            guard let date = goal.dueDate else { return false }
            return date >= day.start && date < day.end
        }
    }
}

struct GoalCountdown {
    let days: Int
    let hours: Int
    let minutes: Int

    init?(dueDate: Date, now: Date, calendar: Calendar) {
        guard let deadline = calendar.dateInterval(of: .day, for: dueDate)?.end,
              now < deadline else { return nil }

        // Keep the last partial minute visible until the next local day begins.
        let totalMinutes = Int(ceil(deadline.timeIntervalSince(now) / 60))
        days = totalMinutes / (24 * 60)
        hours = totalMinutes / 60 % 24
        minutes = totalMinutes % 60
    }
}
