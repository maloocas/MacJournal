import Foundation

// MARK: - Application Configuration

struct AppConfig: Codable {
    var readingTarget: Int = 50
    var socialWeight: Double = 0.25
    var sleepMin: Double = 7.0
    var sleepMax: Double = 9.0
    var sleepPenaltyThreshold: Double = 6.0
    var tdCheckoffTracking: Bool = false // [TDList]
    var tdCategoryNames: [String: String] = [:] // [TDList]
    private(set) var tdCategoryColors: [String: UInt32] = [:] // [TDList] 0xRRGGBB by section ID
    private(set) var tdCategories: [ChecklistItem.Priority] = ChecklistItem.Priority.defaults // [TDList]
    var statsWindowDays: Int = 30
    var accentColor: String = "blue"
    var llmConfig: LLMConfig = LLMConfig()

    init(readingTarget: Int = 50,
         socialWeight: Double = 0.25,
         sleepMin: Double = 7.0,
         sleepMax: Double = 9.0,
         sleepPenaltyThreshold: Double = 6.0,
         tdCheckoffTracking: Bool = false, // [TDList]
         tdCategoryNames: [String: String] = [:], // [TDList]
         tdCategories: [ChecklistItem.Priority] = ChecklistItem.Priority.defaults, // [TDList]
         statsWindowDays: Int = 30,
         accentColor: String = "blue",
         llmConfig: LLMConfig = LLMConfig()) {
        self.readingTarget = readingTarget
        self.socialWeight = socialWeight
        self.sleepMin = sleepMin
        self.sleepMax = sleepMax
        self.sleepPenaltyThreshold = sleepPenaltyThreshold
        self.tdCheckoffTracking = tdCheckoffTracking // [TDList]
        self.tdCategoryNames = tdCategoryNames // [TDList]
        self.tdCategories = Self.categoriesKeepingDaily(tdCategories) // [TDList]
        self.statsWindowDays = statsWindowDays
        self.accentColor = accentColor
        self.llmConfig = llmConfig
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        readingTarget = try container.decodeIfPresent(Int.self, forKey: .readingTarget) ?? 50
        socialWeight = try container.decodeIfPresent(Double.self, forKey: .socialWeight) ?? 0.25
        sleepMin = try container.decodeIfPresent(Double.self, forKey: .sleepMin) ?? 7.0
        sleepMax = try container.decodeIfPresent(Double.self, forKey: .sleepMax) ?? 9.0
        sleepPenaltyThreshold = try container.decodeIfPresent(Double.self, forKey: .sleepPenaltyThreshold) ?? 6.0
        tdCheckoffTracking = try container.decodeIfPresent(Bool.self, forKey: .tdCheckoffTracking) ?? false // [TDList]
        tdCategoryNames = try container.decodeIfPresent([String: String].self, forKey: .tdCategoryNames) ?? [:] // [TDList]
        tdCategoryColors = try container.decodeIfPresent([String: UInt32].self, forKey: .tdCategoryColors) ?? [:] // [TDList]
        tdCategories = Self.categoriesKeepingDaily(try container.decodeIfPresent([ChecklistItem.Priority].self, forKey: .tdCategories) ?? ChecklistItem.Priority.defaults) // [TDList]
        statsWindowDays = try container.decodeIfPresent(Int.self, forKey: .statsWindowDays) ?? 30
        accentColor = try container.decodeIfPresent(String.self, forKey: .accentColor) ?? "blue"
        llmConfig = try container.decodeIfPresent(LLMConfig.self, forKey: .llmConfig) ?? LLMConfig()
    }

    // [TDList] Stable priority IDs keep tasks in place when their category is renamed.
    func tdCategoryTitle(for priority: ChecklistItem.Priority) -> String {
        guard priority != .p4 else { return "Daily" }
        return tdCategoryNames[priority.rawValue] ?? priority.title
    }

    mutating func setTDCategoryColor(_ priority: ChecklistItem.Priority, rgb: UInt32) -> Bool {
        guard tdCategories.contains(priority), tdCategoryColors[priority.rawValue] != rgb else { return false }
        tdCategoryColors[priority.rawValue] = rgb
        return true
    }

    @discardableResult
    mutating func renameTDCategory(_ priority: ChecklistItem.Priority, to name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard priority != .p4, tdCategories.contains(priority), !trimmed.isEmpty else { return false }
        tdCategoryNames[priority.rawValue] = trimmed
        return true
    }

    @discardableResult
    mutating func addTDCategory(named name: String) -> ChecklistItem.Priority? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let priority = ChecklistItem.Priority(rawValue: UUID().uuidString)
        tdCategories.insert(priority, at: tdCategories.count - 1)
        tdCategoryNames[priority.rawValue] = trimmed
        return priority
    }

    @discardableResult
    mutating func removeTDCategory(_ priority: ChecklistItem.Priority) -> Bool {
        guard priority != .p4, tdCategories.contains(priority) else { return false }
        tdCategories.removeAll { $0 == priority }
        tdCategoryNames.removeValue(forKey: priority.rawValue)
        tdCategoryColors.removeValue(forKey: priority.rawValue)
        return true
    }
    mutating func mergeTDCategoryConfiguration(from imported: AppConfig) -> Bool {
        var changed = false
        for priority in imported.tdCategories where priority != .p4 {
            if !tdCategories.contains(priority) {
                tdCategories.insert(priority, at: tdCategories.count - 1)
                changed = true
            }
            if let name = imported.tdCategoryNames[priority.rawValue],
               tdCategoryNames[priority.rawValue] != name {
                tdCategoryNames[priority.rawValue] = name
                changed = true
            }
            if let color = imported.tdCategoryColors[priority.rawValue],
               tdCategoryColors[priority.rawValue] != color {
                tdCategoryColors[priority.rawValue] = color
                changed = true
            }
        }
        return changed
    }


    private static func categoriesKeepingDaily(_ categories: [ChecklistItem.Priority]) -> [ChecklistItem.Priority] {
        var seen: Set<ChecklistItem.Priority> = [.p4]
        return categories.filter { seen.insert($0).inserted } + [.p4]
    }
}

// MARK: - Persisted Data Container

struct AppData: Codable {
    var entries: [Entry]
    var config: AppConfig
    var vacationDays: Set<VacationDay>
    var journalEntries: [JournalEntry]?
    var tdCheckoffEvents: [TDCheckoffEvent]? // [TDList]
    var checklistItems: [ChecklistItem]?     // [TDList] Legacy today-only list
    var dailyChecklistItems: [ChecklistItem]? // [TDList] Shared P4 definitions
    var tdListDays: [TDListDay]?             // [TDList] Date-specific lists
    var morningBriefing: MorningBriefing?
    var goals: [Goal]?
    var subscriptions: [Subscription]?
    var trapShootingSets: [TrapShootingSet]?
    var trapAnalysis: TrapAnalysis?
    var dailyGoals: [DailyGoal]? // [TDList]
    var dailyRecurringTasks: [LegacyDailyRecurringTask]? // [TDList] Decode-only legacy field
    var studyDays: [StudyDayRecord]?
    var practiceTests: [PracticeTestRecord]?
    var collegeApps: CollegeAppsPlan?
    var collegeAppsChatMessages: [CollegeAppsChatMessage]?
    var plannerEvents: [PlannerEvent]?
    init(entries: [Entry], config: AppConfig, vacationDays: Set<VacationDay> = [], journalEntries: [JournalEntry]? = nil, tdCheckoffEvents: [TDCheckoffEvent]? = nil, checklistItems: [ChecklistItem]? = nil, dailyChecklistItems: [ChecklistItem]? = nil, tdListDays: [TDListDay]? = nil, morningBriefing: MorningBriefing? = nil, goals: [Goal]? = nil, subscriptions: [Subscription]? = nil, trapShootingSets: [TrapShootingSet]? = nil, trapAnalysis: TrapAnalysis? = nil, dailyGoals: [DailyGoal]? = nil, studyDays: [StudyDayRecord]? = nil, practiceTests: [PracticeTestRecord]? = nil, collegeApps: CollegeAppsPlan? = nil, collegeAppsChatMessages: [CollegeAppsChatMessage]? = nil, plannerEvents: [PlannerEvent]? = nil) { // [TDList]
        self.vacationDays = vacationDays
        self.dailyChecklistItems = dailyChecklistItems
        self.entries = entries
        self.config = config
        self.journalEntries = journalEntries
        self.tdCheckoffEvents = tdCheckoffEvents // [TDList]
        self.checklistItems = checklistItems     // [TDList] Legacy today-only list
        self.tdListDays = tdListDays             // [TDList]
        self.morningBriefing = morningBriefing
        self.goals = goals
        self.subscriptions = subscriptions
        self.trapShootingSets = trapShootingSets
        self.trapAnalysis = trapAnalysis
        self.dailyGoals = dailyGoals // [TDList]
        self.dailyRecurringTasks = nil // [TDList] Legacy field is never written.
        self.studyDays = studyDays
        self.practiceTests = practiceTests
        self.collegeApps = collegeApps
        self.collegeAppsChatMessages = collegeAppsChatMessages
        self.plannerEvents = plannerEvents
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        entries = try container.decode([Entry].self, forKey: .entries)
        config = try container.decode(AppConfig.self, forKey: .config)
        vacationDays = try container.decodeIfPresent(Set<VacationDay>.self, forKey: .vacationDays) ?? []
        journalEntries = try container.decodeIfPresent([JournalEntry].self, forKey: .journalEntries)
        // Silently drop corrupted checkoff events — never let them sink the entire load
        tdCheckoffEvents = (try? container.decodeIfPresent([TDCheckoffEvent].self, forKey: .tdCheckoffEvents)) ?? nil // [TDList]
        // Silently drop corrupted checklist items — never let them sink the entire load
        checklistItems = (try? container.decodeIfPresent([ChecklistItem].self, forKey: .checklistItems)) ?? nil // [TDList]
        tdListDays = (try? container.decodeIfPresent([TDListDay].self, forKey: .tdListDays)) ?? nil // [TDList]
        dailyChecklistItems = try container.decodeIfPresent([ChecklistItem].self, forKey: .dailyChecklistItems)
        // Silently drop corrupted briefing — never let it sink the entire load
        morningBriefing = (try? container.decodeIfPresent(MorningBriefing.self, forKey: .morningBriefing)) ?? nil
        // Silently drop corrupted goals — never let them sink the entire load
        goals = (try? container.decodeIfPresent([Goal].self, forKey: .goals)) ?? nil
        // Silently drop corrupted subscriptions — never let them sink the entire load
        subscriptions = (try? container.decodeIfPresent([Subscription].self, forKey: .subscriptions)) ?? nil
        trapShootingSets = (try? container.decodeIfPresent([TrapShootingSet].self, forKey: .trapShootingSets)) ?? nil
        trapAnalysis = (try? container.decodeIfPresent(TrapAnalysis.self, forKey: .trapAnalysis)) ?? nil
        // Silently drop corrupted daily goals — never let them sink the entire load
        dailyGoals = (try? container.decodeIfPresent([DailyGoal].self, forKey: .dailyGoals)) ?? nil // [TDList]
        studyDays = (try? container.decodeIfPresent([StudyDayRecord].self, forKey: .studyDays)) ?? nil
        collegeApps = try container.decodeIfPresent(CollegeAppsPlan.self, forKey: .collegeApps)
        collegeAppsChatMessages = try container.decodeIfPresent([CollegeAppsChatMessage].self, forKey: .collegeAppsChatMessages)
        plannerEvents = (try? container.decodeIfPresent([PlannerEvent].self, forKey: .plannerEvents)) ?? nil
        // Decode the old Daily list shape for migration to P4 by DataStore.load().
        dailyRecurringTasks = (try? container.decodeIfPresent([LegacyDailyRecurringTask].self, forKey: .dailyRecurringTasks)) ?? nil // [TDList]
    }

}
