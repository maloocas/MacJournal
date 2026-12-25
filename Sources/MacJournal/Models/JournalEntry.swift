import Foundation

// MARK: - Journal Entry (100–200 word daily reflections)

struct JournalEntry: Identifiable, Codable, Equatable {
    var id: UUID
    var logTimestamp: LogTimestamp
    var date: Date { logTimestamp.localDate() }
    var text: String

    var dateString: String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    var displayDate: String {
        let f = DateFormatter()
        f.dateStyle = .long
        f.timeStyle = .none
        return f.string(from: date)
    }

    init(id: UUID = UUID(), date: Date, text: String) {
        self.id = id
        logTimestamp = LogTimestamp(date)
        self.text = text
    }

    private enum CodingKeys: String, CodingKey { case id, date, logUTCOffset, text }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        logTimestamp = try LogTimestamp(container.decode(Date.self, forKey: .date),
                                        utcOffset: container.decodeIfPresent(Int.self, forKey: .logUTCOffset))
        text = try container.decode(String.self, forKey: .text)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(logTimestamp.instant, forKey: .date)
        try container.encode(logTimestamp.utcOffset, forKey: .logUTCOffset)
        try container.encode(text, forKey: .text)
    }
}
