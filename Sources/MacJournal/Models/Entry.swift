import Foundation

// MARK: - Diet Categories

enum DietCategory: String, Codable, CaseIterable {
    case healthy = "Healthy Meal"
    case fancy = "Fancy Meal"
    case standard = "Quick/Standard"
    case junk = "Junk Food"
    case skipped = "Skipped"
}

// MARK: - KPI Results

struct KPIs: Codable {
    var tdi: Int           // Tasks Done Index (0-100)
    var efficiency: Int    // Efficiency Score (0-100)
    var focusRatio: Double? // Only available on logs that tracked social minutes
    var sleepMetric: Double
    var readingScore: Int
    var taskExecution: Double

    private enum CodingKeys: String, CodingKey {
        case tdi
        case efficiency
        case focusRatio
        case sleepMetric
        case readingScore
        case taskExecution
    }

    init(tdi: Int, efficiency: Int, focusRatio: Double?, sleepMetric: Double, readingScore: Int, taskExecution: Double) {
        self.tdi = tdi
        self.efficiency = efficiency
        self.focusRatio = focusRatio
        self.sleepMetric = sleepMetric
        self.readingScore = readingScore
        self.taskExecution = taskExecution
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        tdi = try container.decode(Int.self, forKey: .tdi)
        efficiency = try container.decode(Int.self, forKey: .efficiency)
        focusRatio = try container.decodeIfPresent(Double.self, forKey: .focusRatio)
        sleepMetric = try container.decode(Double.self, forKey: .sleepMetric)
        readingScore = try container.decode(Int.self, forKey: .readingScore)
        if let taskExecution = try container.decodeIfPresent(Double.self, forKey: .taskExecution) {
            self.taskExecution = taskExecution
        } else {
            self.taskExecution = Double(tdi)
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(tdi, forKey: .tdi)
        try container.encode(efficiency, forKey: .efficiency)
        try container.encodeIfPresent(focusRatio, forKey: .focusRatio)
        try container.encode(sleepMetric, forKey: .sleepMetric)
        try container.encode(readingScore, forKey: .readingScore)
        try container.encode(taskExecution, forKey: .taskExecution)
    }
}

// A Daily Log date is a wall-clock selection, not a meeting that moves when travelling.
// Keep the original instant for old readers and the offset for reconstructing the selected day.
struct LogTimestamp: Equatable {
    let instant: Date
    let utcOffset: Int

    init(_ instant: Date, utcOffset: Int? = nil) {
        self.instant = instant
        self.utcOffset = utcOffset ?? TimeZone.current.secondsFromGMT(for: instant)
    }

    func localDate(in zone: TimeZone = .current) -> Date {
        guard zone.secondsFromGMT(for: instant) != utcOffset,
              let originalZone = TimeZone(secondsFromGMT: utcOffset) else { return instant }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = originalZone
        let wallTime = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second, .nanosecond], from: instant)
        calendar.timeZone = zone
        return calendar.date(from: wallTime) ?? instant
    }
}

// A vacation belongs to a calendar date even when there is no Daily Log for it.
struct VacationDay: Hashable, Codable {
    private let year: Int
    private let month: Int
    private let day: Int

    init(_ date: Date, calendar: Calendar = .current) {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let parts = gregorian.dateComponents([.year, .month, .day], from: date)
        year = parts.year!
        month = parts.month!
        day = parts.day!
    }
}

// MARK: - Daily Entry

struct Entry: Identifiable, Codable {
    var id: UUID
    var logTimestamp: LogTimestamp
    var date: Date { logTimestamp.localDate() }
    var sleepHours: Double
    var totalItems: Int
    var completedItems: Int
    var readingPages: Int
    var kpis: KPIs?

    // Historical measurements. Missing is distinct from zero, skipped or false.
    var socialMins: Int?
    var breakfast: DietCategory?
    var lunch: DietCategory?
    var dinner: DietCategory?
    var meditated: Bool?

    private enum CodingKeys: String, CodingKey {
        case id
        case date
        case logUTCOffset
        case sleepHours
        case socialMins
        case breakfast
        case lunch
        case dinner
        case totalItems
        case completedItems
        case proTotal
        case proDone
        case perTotal
        case perDone
        case readingPages
        case meditated
        case kpis
    }

    var dateString: String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    var dietScore: Int? {
        guard breakfast != nil || lunch != nil || dinner != nil else { return nil }
        var score = 0
        for meal in [breakfast, lunch, dinner] {
            if meal == .healthy { score += 5 }
            if meal == .junk || meal == .skipped { score -= 5 }
        }
        return score
    }

    init(id: UUID = UUID(), date: Date, sleepHours: Double, socialMins: Int? = nil,
         breakfast: DietCategory? = nil, lunch: DietCategory? = nil, dinner: DietCategory? = nil,
         totalItems: Int, completedItems: Int,
         readingPages: Int, meditated: Bool? = nil) {
        self.id = id
        logTimestamp = LogTimestamp(date)
        self.sleepHours = sleepHours
        self.socialMins = socialMins
        self.breakfast = breakfast
        self.lunch = lunch
        self.dinner = dinner
        self.totalItems = totalItems
        self.completedItems = completedItems
        self.readingPages = readingPages
        self.meditated = meditated
        self.kpis = nil
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        logTimestamp = try LogTimestamp(container.decode(Date.self, forKey: .date),
                                        utcOffset: container.decodeIfPresent(Int.self, forKey: .logUTCOffset))
        sleepHours = try container.decode(Double.self, forKey: .sleepHours)
        socialMins = try container.decodeIfPresent(Int.self, forKey: .socialMins)
        breakfast = try container.decodeIfPresent(DietCategory.self, forKey: .breakfast)
        lunch = try container.decodeIfPresent(DietCategory.self, forKey: .lunch)
        dinner = try container.decodeIfPresent(DietCategory.self, forKey: .dinner)
        let legacyProTotal = try container.decodeIfPresent(Int.self, forKey: .proTotal) ?? 0
        let legacyProDone = try container.decodeIfPresent(Int.self, forKey: .proDone) ?? 0
        let legacyPerTotal = try container.decodeIfPresent(Int.self, forKey: .perTotal) ?? 0
        let legacyPerDone = try container.decodeIfPresent(Int.self, forKey: .perDone) ?? 0
        totalItems = try container.decodeIfPresent(Int.self, forKey: .totalItems) ?? legacyProTotal + legacyPerTotal
        completedItems = try container.decodeIfPresent(Int.self, forKey: .completedItems) ?? legacyProDone + legacyPerDone
        readingPages = try container.decode(Int.self, forKey: .readingPages)
        meditated = try container.decodeIfPresent(Bool.self, forKey: .meditated)
        kpis = try container.decodeIfPresent(KPIs.self, forKey: .kpis)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(logTimestamp.instant, forKey: .date)
        try container.encode(logTimestamp.utcOffset, forKey: .logUTCOffset)
        try container.encode(sleepHours, forKey: .sleepHours)
        try container.encodeIfPresent(socialMins, forKey: .socialMins)
        try container.encodeIfPresent(breakfast, forKey: .breakfast)
        try container.encodeIfPresent(lunch, forKey: .lunch)
        try container.encodeIfPresent(dinner, forKey: .dinner)
        try container.encode(totalItems, forKey: .totalItems)
        try container.encode(completedItems, forKey: .completedItems)
        try container.encode(readingPages, forKey: .readingPages)
        try container.encodeIfPresent(meditated, forKey: .meditated)
        try container.encodeIfPresent(kpis, forKey: .kpis)
    }

    mutating func computeKPIs(config: AppConfig) {
        let tdi = totalItems > 0 ? (Double(completedItems) / Double(totalItems)) * 100.0 : 0.0

        var sleepScore = 0.0
        if sleepHours >= config.sleepMin && sleepHours <= config.sleepMax {
            sleepScore = 10.0
        } else if sleepHours < config.sleepPenaltyThreshold {
            sleepScore = -10.0
        }

        let readingContribution = min(Double(readingPages), Double(config.readingTarget)) * (20.0 / Double(config.readingTarget))
        let socialPenalty = Double(socialMins ?? 0) * config.socialWeight
        var efficiency = 50.0 + (tdi * 0.3) + readingContribution + Double(dietScore ?? 0) + sleepScore - socialPenalty
        efficiency = max(0, min(100, efficiency))

        let focusRatio = socialMins.map { minutes in
            (Double(completedItems) * 10 + Double(readingPages)) / (Double(minutes) + 1)
        }

        let sleepMetric = sleepHours >= config.sleepMin ? 100.0 : (sleepHours / config.sleepMin) * 100.0
        let readingScore = min(100.0, (Double(readingPages) / Double(config.readingTarget)) * 100.0)
        let taskExecution = totalItems > 0 ? (Double(completedItems) / Double(totalItems)) * 100.0 : 0.0

        self.kpis = KPIs(
            tdi: Int(round(tdi)),
            efficiency: Int(round(efficiency)),
            focusRatio: focusRatio,
            sleepMetric: sleepMetric,
            readingScore: Int(round(readingScore)),
            taskExecution: taskExecution
        )
    }
}
