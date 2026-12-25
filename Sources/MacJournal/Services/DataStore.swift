import Foundation
import AppKit

// MARK: - Data Store (JSON-based persistence)

@MainActor
class DataStore: ObservableObject {
    @Published var entries: [Entry] = []
    @Published private(set) var vacationDays: Set<VacationDay> = []
    @Published var journalEntries: [JournalEntry] = []
    @Published var config: AppConfig = AppConfig()
    @Published var tdCheckoffEvents: [TDCheckoffEvent] = [] // [TDList]
    @Published var tdListDays: [TDListDay] = []             // [TDList] Per-date checklist storage
    @Published var dailyChecklistItems: [ChecklistItem] = []
    private var checklistItemsDate = Calendar.current.startOfDay(for: Date())

    var checklistItems: [ChecklistItem] {
        checklistItems(on: Date())
    }
    @Published var plannerEvents: [PlannerEvent] = []
    @Published var morningBriefing: MorningBriefing? = nil
    @Published var isGeneratingBriefing = false
    @Published var briefingError: String? = nil
    @Published var goals: [Goal] = []
    @Published var subscriptions: [Subscription] = []
    @Published var trapShootingSets: [TrapShootingSet] = []
    @Published var trapAnalysis: TrapAnalysis? = nil
    @Published var isGeneratingTrapAnalysis = false
    @Published var trapAnalysisError: String? = nil

    @Published var dailyGoals: [DailyGoal] = [] // [TDList]
    @Published var studyDays: [StudyDayRecord] = []
    @Published var practiceTests: [PracticeTestRecord] = []
    @Published var collegeApps = CollegeAppsPlan()
    @Published var collegeAppsChatMessages: [CollegeAppsChatMessage] = []
    @Published private(set) var isCollegeAppsChatResponding = false
    @Published private(set) var collegeAppsChatError: String?
    private let collegeAppsChatService: CollegeAppsChatService
    private var collegeAppsChatTask: Task<Void, Never>?
    private var collegeAppsChatRequestID: UUID?

    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    private let maxBackups = 20

    static let shared = DataStore()

    private let directory: URL
    private var dataURL: URL { directory.appendingPathComponent("data.json") }
    @Published private(set) var persistenceError: String?
    private var loadFailed = false

    private var backupsDir: URL {
        let dir = directory.appendingPathComponent("Backups", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    init(collegeAppsChatService: CollegeAppsChatService = CollegeAppsChatService(), directory: URL? = nil) {
        self.collegeAppsChatService = collegeAppsChatService
        self.directory = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MacJournal", isDirectory: true)
        load()
    }

    // MARK: - Persistence

    func load() {
        let appData: AppData
        do {
            appData = try decoder.decode(AppData.self, from: Data(contentsOf: dataURL))
        } catch CocoaError.fileReadNoSuchFile {
            return
        } catch {
            loadFailed = true
            persistenceError = "Could not load data.json. Saving is disabled to protect the file. \(error.localizedDescription)"
            return
        }
        loadFailed = false
        persistenceError = nil
        entries = appData.entries
        vacationDays = appData.vacationDays
        journalEntries = appData.journalEntries ?? []
        config = appData.config
        tdCheckoffEvents = appData.tdCheckoffEvents ?? [] // [TDList]
        let today = Calendar.current.startOfDay(for: Date())
        let lists = appData.checklistStorage(today: today)
        tdListDays = lists.days
        dailyChecklistItems = lists.daily
        plannerEvents = appData.plannerEvents ?? []
        morningBriefing = appData.morningBriefing
        goals = appData.goals ?? []
        subscriptions = appData.subscriptions ?? []
        sortEntries()
        sortJournal()
        trapShootingSets = appData.trapShootingSets ?? []
        trapAnalysis = appData.trapAnalysis

        dailyGoals = appData.dailyGoals ?? [] // [TDList]
        studyDays = appData.studyDays ?? []
        practiceTests = appData.practiceTests ?? []
        collegeApps = appData.collegeApps ?? CollegeAppsPlan()
        collegeAppsChatMessages = appData.collegeAppsChatMessages ?? []
        sortStudyDays()
        sortPracticeTests()
        if lists.migrated { synchronizeTaskCounts(on: today) }
        recalculateAllKPIs()
        ThemeManager.shared.applyAccent(config.accentColor)
        if lists.migrated { save(force: true) }
    }

    func refreshTodayChecklist() {
        let today = Calendar.current.startOfDay(for: Date())
        guard today != checklistItemsDate else { return }
        checklistItemsDate = today
        objectWillChange.send()
    }

    func save(force: Bool = false) {
        refreshTodayChecklist()
        sortEntries()
        recalculateAllKPIs()
        // Safety: never overwrite non-empty data with empty data
        let isFirstSave = !FileManager.default.fileExists(atPath: dataURL.path)
        if !isFirstSave && !force {
            // Don't save if we somehow lost all records — data is safe on disk
            if entries.isEmpty && vacationDays.isEmpty && journalEntries.isEmpty && studyDays.isEmpty && practiceTests.isEmpty && tdListDays.isEmpty && dailyChecklistItems.isEmpty {
                return
            }
        }
        do {
            try persist(entries: entries, journal: journalEntries, vacationDays: vacationDays)
        } catch {
            persistenceError = "Changes not saved. \(error.localizedDescription)"
        }
    }

    private func persist(entries: [Entry], journal: [JournalEntry], vacationDays: Set<VacationDay>) throws {
        guard !loadFailed else { throw LogError.unreadableStore }
        let data = try encodedExportData(entries: entries, journal: journal, vacationDays: vacationDays)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: dataURL, options: .atomic)
        if persistenceError != nil { persistenceError = nil }
        writeBackup(data: data)
    }

    // MARK: - College Apps Chat

    @discardableResult
    func sendCollegeAppsMessage(_ text: String, focusedSection: String) -> Bool {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isCollegeAppsChatResponding else { return false }
        guard !config.llmConfig.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            collegeAppsChatError = CollegeAppsChatError.missingAPIKey.localizedDescription
            return false
        }
        collegeAppsChatMessages.append(CollegeAppsChatMessage(role: .user, content: text))
        collegeAppsChatError = nil
        isCollegeAppsChatResponding = true
        save(force: true)

        let requestID = UUID()
        collegeAppsChatRequestID = requestID
        let plan = collegeApps
        let messages = collegeAppsChatMessages
        let llmConfig = config.llmConfig
        collegeAppsChatTask = Task {
            do {
                let reply = try await collegeAppsChatService.reply(plan: plan, focusedSection: focusedSection, messages: messages, config: llmConfig)
                guard !Task.isCancelled, collegeAppsChatRequestID == requestID else { return }
                collegeAppsChatMessages.append(CollegeAppsChatMessage(role: .assistant, content: reply))
                save(force: true)
            } catch {
                guard !Task.isCancelled, collegeAppsChatRequestID == requestID else { return }
                collegeAppsChatError = error.localizedDescription
            }
            guard collegeAppsChatRequestID == requestID else { return }
            isCollegeAppsChatResponding = false
            collegeAppsChatTask = nil
            collegeAppsChatRequestID = nil
        }
        return true
    }

    func cancelCollegeAppsChatReply() {
        collegeAppsChatRequestID = nil
        collegeAppsChatTask?.cancel()
        collegeAppsChatTask = nil
        isCollegeAppsChatResponding = false
        collegeAppsChatError = nil
    }

    func clearCollegeAppsChat() {
        cancelCollegeAppsChatReply()
        collegeAppsChatMessages = []
        save(force: true)
    }

    // MARK: - Automatic Backups

    private func writeBackup(data: Data) {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd_HHmmss"
        let stamp = df.string(from: Date())
        let backupURL = backupsDir.appendingPathComponent("macjournal_backup_\(stamp).json")
        try? data.write(to: backupURL, options: .atomic)
        pruneBackups()
    }

    private func pruneBackups() {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: backupsDir,
            includingPropertiesForKeys: [.creationDateKey],
            options: .skipsHiddenFiles
        ) else { return }

        let sorted = files
            .filter { $0.lastPathComponent.hasPrefix("macjournal_backup_") && $0.pathExtension == "json" }
            .sorted { a, b -> Bool in
                let da = (try? a.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
                let db = (try? b.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
                return da > db
            }

        if sorted.count > maxBackups {
            for file in sorted[maxBackups...] {
                try? FileManager.default.removeItem(at: file)
            }
        }
    }

    // MARK: - Entry Operations

    enum LogError: LocalizedError {
        case unreadableStore, occupiedDate, missingEntry

        var errorDescription: String? {
            switch self {
            case .unreadableStore: return "Could not load data.json. Saving is disabled to protect the file."
            case .occupiedDate: return "There is already a log or reflection on that date. Choose an empty day."
            case .missingEntry: return "This log is no longer available. Reopen the Daily Log."
            }
        }
    }

    func toggleVacation(on date: Date) throws {
        let day = VacationDay(date)
        var updated = vacationDays
        if updated.remove(day) == nil { updated.insert(day) }
        try persist(entries: entries, journal: journalEntries, vacationDays: updated)
        vacationDays = updated
    }

    // Publish the log and its reflection together only after the atomic write succeeds.
    func addOrUpdate(entry: inout Entry, reflection: String = "") throws {
        var updated = entries
        let calendar = Calendar.current
        if let index = entries.firstIndex(where: { $0.id == entry.id }) {
            // Apply only editable fields so older measurements survive a Daily Log edit.
            var saved = entries[index]
            saved.sleepHours = entry.sleepHours
            saved.totalItems = entry.totalItems
            saved.completedItems = entry.completedItems
            saved.readingPages = entry.readingPages
            saved.computeKPIs(config: config)
            updated[index] = saved
            entry = saved
        } else {
            guard !entries.contains(where: { calendar.isDate($0.date, inSameDayAs: entry.date) }) else {
                throw LogError.occupiedDate
            }
            entry.computeKPIs(config: config)
            updated.append(entry)
            updated.sort { $0.date > $1.date }
        }

        var journal = journalEntries
        let trimmed = reflection.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            let words = trimmed.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }
            let text = words.count > 200 ? words.prefix(200).joined(separator: " ") : trimmed
            if let existing = journalEntry(for: entry.date), let index = journal.firstIndex(where: { $0.id == existing.id }) {
                journal[index].text = text
            } else {
                var newReflection = JournalEntry(date: entry.date, text: text)
                newReflection.logTimestamp = entry.logTimestamp
                journal.append(newReflection)
                journal.sort { $0.date > $1.date }
            }
        }
        try persist(entries: updated, journal: journal, vacationDays: vacationDays)
        entries = updated
        if !trimmed.isEmpty { journalEntries = journal }
    }

    func moveLog(id: UUID, to day: Date) throws {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { throw LogError.missingEntry }
        let calendar = Calendar.current
        let original = entries[index]
        guard !calendar.isDate(original.date, inSameDayAs: day) else { return }
        guard !entries.contains(where: { calendar.isDate($0.date, inSameDayAs: day) }),
              !journalEntries.contains(where: { calendar.isDate($0.date, inSameDayAs: day) }) else {
            throw LogError.occupiedDate
        }
        let time = calendar.dateComponents([.hour, .minute, .second], from: original.date)
        let moved = calendar.date(bySettingHour: time.hour!, minute: time.minute!, second: time.second!, of: day) ?? day
        var updated = entries
        var journal = journalEntries
        let stamp = LogTimestamp(moved)
        updated[index].logTimestamp = stamp
        updated.sort { $0.date > $1.date }
        if let reflection = journalEntry(for: original.date),
           let i = journal.firstIndex(where: { $0.id == reflection.id }) {
            journal[i].logTimestamp = stamp
            journal.sort { $0.date > $1.date }
        }
        try persist(entries: updated, journal: journal, vacationDays: vacationDays)
        entries = updated
        journalEntries = journal
    }

    func deleteEntry(id: UUID) throws {
        let updated = entries.filter { $0.id != id }
        try persist(entries: updated, journal: journalEntries, vacationDays: vacationDays)
        entries = updated
    }

    func updateConfig(_ newConfig: AppConfig) {
        config = newConfig
        recalculateAllKPIs()
        save()
    }

    // MARK: - Goals

    func addGoal(text: String, dueDate: Date? = nil) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let goal = Goal(text: trimmed, dueDate: dueDate)
        goals.append(goal)
        save()
    }

    func updateGoal(id: UUID, text: String, dueDate: Date? = nil) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard let idx = goals.firstIndex(where: { $0.id == id }) else { return }
        goals[idx].text = trimmed
        goals[idx].dueDate = dueDate
        save()
    }

    func deleteGoal(id: UUID) {
        goals.removeAll { $0.id == id }
        save()
    }

    // MARK: - Subscriptions

    func addSubscription(name: String, amount: Double, billingCycle: BillingCycle, nextPaymentDate: Date, notes: String) {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty, amount > 0 else { return }
        let trimmedNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let sub = Subscription(name: trimmedName, amount: amount, billingCycle: billingCycle, nextPaymentDate: nextPaymentDate, notes: trimmedNotes)
        subscriptions.append(sub)
        save()
    }

    func updateSubscription(id: UUID, name: String, amount: Double, billingCycle: BillingCycle, nextPaymentDate: Date, notes: String) {
        guard let idx = subscriptions.firstIndex(where: { $0.id == id }) else { return }
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty, amount > 0 else { return }
        subscriptions[idx].name = trimmedName
        subscriptions[idx].amount = amount
        subscriptions[idx].billingCycle = billingCycle
        subscriptions[idx].nextPaymentDate = nextPaymentDate
        subscriptions[idx].notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        save()
    }

    func deleteSubscription(id: UUID) {
        subscriptions.removeAll { $0.id == id }
        save()
    }

    // MARK: - Morning Briefing

    func generateBriefing() {
        guard config.llmConfig.morningBriefingEnabled else {
            briefingError = "Morning briefing is disabled in Settings"
            return
        }
        isGeneratingBriefing = true
        briefingError = nil
        Task {
            let service = MorningBriefingService()
            do {
                let briefing = try await service.generate(
                    entries: entries,
                    journalEntries: journalEntries,
                    config: config,
                    llmConfig: config.llmConfig
                )
                morningBriefing = briefing
                save()
            } catch {
                briefingError = error.localizedDescription
            }
            isGeneratingBriefing = false
        }
    }

    func clearBriefingError() {
        briefingError = nil
    }

    // MARK: - Journal Operations

    func deleteJournalEntry(id: UUID) {
        journalEntries.removeAll { $0.id == id }
        save()
    }

    func journalEntry(for date: Date) -> JournalEntry? {
        if let exact = journalEntries.first(where: { $0.date == date }) { return exact }
        let calendar = Calendar.current
        // Legacy logs can share a calendar date. Don't borrow a sibling's reflection.
        guard !entries.contains(where: { $0.date != date && calendar.isDate($0.date, inSameDayAs: date) }) else { return nil }
        return journalEntries.first { calendar.isDate($0.date, inSameDayAs: date) }
    }

    private func sortJournal() {
        journalEntries.sort { $0.date > $1.date }
    }
    // MARK: - Study Plan
    func studyDay(for date: Date) -> StudyDayRecord? {
        studyDays.first { Calendar.current.isDate($0.date, inSameDayAs: date) }
    }

    func saveStudyDay(_ record: StudyDayRecord) {
        var record = record
        record.date = Calendar.current.startOfDay(for: record.date)
        studyDays.removeAll { Calendar.current.isDate($0.date, inSameDayAs: record.date) }
        studyDays.append(record)
        sortStudyDays()
        save()
    }

    func deleteStudyDay(id: UUID) {
        studyDays.removeAll { $0.id == id }
        save(force: true)
    }

    func savePracticeTest(_ record: PracticeTestRecord) {
        if let index = practiceTests.firstIndex(where: { $0.id == record.id }) {
            practiceTests[index] = record
        } else {
            practiceTests.append(record)
        }
        sortPracticeTests()
        save()
    }

    func deletePracticeTest(id: UUID) {
        practiceTests.removeAll { $0.id == id }
        save(force: true)
    }

    private func sortStudyDays() {
        studyDays.sort { $0.date > $1.date }
    }

    private func sortPracticeTests() {
        practiceTests.sort { $0.date > $1.date }
    }


    // MARK: - Derived Data

    var chronoEntries: [Entry] {
        entries.reversed()
    }

    // MARK: - Helpers

    private func sortEntries() {
        entries.sort { $0.date > $1.date }
    }

    private func recalculateAllKPIs() {
        for i in entries.indices {
            entries[i].computeKPIs(config: config)
        }
    }

    // MARK: - Import / Export

    func importJSON(url: URL) throws -> (imported: Int, skipped: Int) {
        let data = try Data(contentsOf: url)
        let container = try decoder.decode(AppData.self, from: data)

        vacationDays.formUnion(container.vacationDays)
        let calendar = Calendar.current
        let existingDays = Set(entries.map { calendar.startOfDay(for: $0.date) })
        var ids = Set(entries.map(\.id))
        var importedDays: Set<Date> = []
        var imported = 0
        var skipped = 0
        for var entry in container.entries {
            let day = calendar.startOfDay(for: entry.date)
            guard !existingDays.contains(day), ids.insert(entry.id).inserted else {
                skipped += 1
                continue
            }
            entry.computeKPIs(config: config)
            entries.append(entry)
            importedDays.insert(day)
            imported += 1
        }
        for record in container.studyDays ?? [] {
            guard !studyDays.contains(where: { Calendar.current.isDate($0.date, inSameDayAs: record.date) }) else { continue }
            studyDays.append(record)
        }
        for record in container.practiceTests ?? [] {
            guard !practiceTests.contains(where: { $0.id == record.id }) else { continue }
            practiceTests.append(record)
        }
        if let importedPlan = container.collegeApps {
            cancelCollegeAppsChatReply()
            collegeApps = importedPlan
        }
        if let messages = container.collegeAppsChatMessages {
            cancelCollegeAppsChatReply()
            collegeAppsChatMessages = messages
        }
        let categoryConfigChanged = config.mergeTDCategoryConfiguration(from: container.config)
        let incoming = container.checklistStorage(today: Calendar.current.startOfDay(for: Date()))
        var knownIDs = Set(dailyChecklistItems.map(\.id))
        for day in tdListDays { knownIDs.formUnion(day.items.map(\.id)) }
        let newDaily = incoming.daily.filter { knownIDs.insert($0.id).inserted }
        dailyChecklistItems.append(contentsOf: newDaily)
        let dailyIDs = Set(dailyChecklistItems.map(\.id))
        var listsChanged = !newDaily.isEmpty
        for day in incoming.days {
            let additions = day.items.filter { knownIDs.insert($0.id).inserted }
            let checks = day.checkedDailyIDs.intersection(dailyIDs)
            if let i = tdListDays.firstIndex(where: { Calendar.current.isDate($0.date, inSameDayAs: day.date) }) {
                let newChecks = checks.subtracting(tdListDays[i].checkedDailyIDs)
                guard !newChecks.isEmpty || !additions.isEmpty else { continue }
                tdListDays[i].items.append(contentsOf: additions)
                tdListDays[i].checkedDailyIDs.formUnion(newChecks)
            } else {
                tdListDays.append(TDListDay(date: day.date, items: additions, checkedDailyIDs: checks))
            }
            if !importedDays.contains(calendar.startOfDay(for: day.date)) {
                synchronizeTaskCounts(on: day.date)
            }
            listsChanged = true
        }
        if let importedEvents = container.plannerEvents {
            var eventIDs = Set(plannerEvents.map(\.id))
            for event in importedEvents where eventIDs.insert(event.id).inserted {
                plannerEvents.append(event)
            }
        }
        if let importedCheckoffs = container.tdCheckoffEvents {
            var eventIDs = Set(tdCheckoffEvents.map(\.id))
            for event in importedCheckoffs where eventIDs.insert(event.id).inserted {
                tdCheckoffEvents.append(event)
            }
        }
        sortStudyDays()
        sortPracticeTests()
        save(force: categoryConfigChanged || listsChanged || container.collegeApps != nil
             || container.collegeAppsChatMessages != nil || container.plannerEvents != nil
             || container.tdCheckoffEvents != nil)
        return (imported, skipped)
    }

    private func encodedExportData(entries: [Entry], journal: [JournalEntry], vacationDays: Set<VacationDay>) throws -> Data {
        let appData = AppData(
            entries: entries,
            config: config,
            vacationDays: vacationDays,
            journalEntries: journal,
            tdCheckoffEvents: tdCheckoffEvents,
            dailyChecklistItems: dailyChecklistItems,
            tdListDays: tdListDays,
            morningBriefing: morningBriefing,
            goals: goals,
            subscriptions: subscriptions,
            trapShootingSets: trapShootingSets,
            trapAnalysis: trapAnalysis,
            dailyGoals: dailyGoals,
            studyDays: studyDays,
            practiceTests: practiceTests,
            collegeApps: collegeApps,
            collegeAppsChatMessages: collegeAppsChatMessages,
            plannerEvents: plannerEvents
        )
        return try encoder.encode(appData)
    }

    func exportJSON(to url: URL) throws {
        try encodedExportData(entries: entries, journal: journalEntries, vacationDays: vacationDays).write(to: url, options: .atomic)
    }

    func exportJSON(savePanel: Bool = true) -> URL? {
        guard savePanel else { return nil }

        let panel = NSSavePanel()
        panel.title = "Export MacJournal Data"
        panel.nameFieldStringValue = "MacJournal_export.json"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        do {
            try exportJSON(to: url)
            return url
        } catch {
            persistenceError = "Export failed. \(error.localizedDescription)"
            return nil
        }
    }

    func exportCSV(savePanel: Bool = true) -> URL? {
        var csvString = "Date,Sleep Hours,Social Mins,Breakfast,Lunch,Dinner,Total Items,Completed Items,Reading Pages,Meditated,TDI,Efficiency,Focus Ratio,Sleep Metric,Reading Score,Task Execution\n"
        
        for entry in entries {
            // Escape values if needed, though most fields don't contain commas.
            let row = [
                entry.dateString,
                String(entry.sleepHours),
                entry.socialMins.map(String.init) ?? "",
                entry.breakfast?.rawValue ?? "",
                entry.lunch?.rawValue ?? "",
                entry.dinner?.rawValue ?? "",
                String(entry.totalItems),
                String(entry.completedItems),
                String(entry.readingPages),
                entry.meditated.map(String.init) ?? "",
                String(entry.kpis?.tdi ?? 0),
                String(entry.kpis?.efficiency ?? 0),
                (entry.kpis?.focusRatio).map { String(format: "%.2f", $0) } ?? "",
                String(format: "%.2f", entry.kpis?.sleepMetric ?? 0.0),
                String(entry.kpis?.readingScore ?? 0),
                String(format: "%.2f", entry.kpis?.taskExecution ?? 0.0)
            ].joined(separator: ",")
            csvString.append(row + "\n")
        }
        
        guard let data = csvString.data(using: .utf8) else { return nil }
        
        if savePanel {
            let panel = NSSavePanel()
            panel.title = "Export MacJournal Data as CSV"
            panel.nameFieldStringValue = "MacJournal_export.csv"
            panel.allowedContentTypes = [.commaSeparatedText]
            guard panel.runModal() == .OK, let url = panel.url else { return nil }
            try? data.write(to: url, options: .atomic)
            return url
        }
        return nil
    }

    /// Imports entries from a legacy JSON export (web app format).
    /// diet (array of strings), plus legacy professional/personal task counts,
    /// readingPages, and meditated.
    func importLegacyJSON(url: URL) throws -> Int {
        let rawData = try Data(contentsOf: url)
        guard let json = try JSONSerialization.jsonObject(with: rawData) as? [[String: Any]] else {
            throw MigrationError.invalidFormat
        }

        var imported = 0
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd"

        for raw in json {
            guard let dateStr = raw["date"] as? String,
                  let date = dateFormatter.date(from: dateStr)
            else { continue }

            // Skip if we already have this date
            if entries.contains(where: { Calendar.current.isDate($0.date, inSameDayAs: date) }) {
                continue
            }

            let dietStrings = raw["diet"] as? [String] ?? []
            func meal(_ index: Int) -> DietCategory? {
                guard dietStrings.indices.contains(index) else { return nil }
                return DietCategory(rawValue: dietStrings[index])
            }

            var entry = Entry(
                date: date,
                sleepHours: raw["sleepHours"] as? Double ?? 0,
                socialMins: raw["socialMins"] as? Int,
                breakfast: meal(0),
                lunch: meal(1),
                dinner: meal(2),
                totalItems: (raw["proTotal"] as? Int ?? 0) + (raw["perTotal"] as? Int ?? 0),
                completedItems: (raw["proDone"] as? Int ?? 0) + (raw["perDone"] as? Int ?? 0),
                readingPages: raw["readingPages"] as? Int ?? 0,
                meditated: raw["meditated"] as? Bool
            )
            entry.computeKPIs(config: config)
            entries.append(entry)
            imported += 1
        }
        save()
        return imported
    }

    enum MigrationError: Error, LocalizedError {
        case invalidFormat
        case invalidDate

        var errorDescription: String? {
            switch self {
            case .invalidFormat: return "Invalid JSON format. Expected an array of entry objects."
            case .invalidDate: return "Invalid date format. Expected yyyy-MM-dd."
            }
        }
    }

    // MARK: - Trap Shooting

    func addTrapShootingSet(_ set: TrapShootingSet) {
        trapShootingSets.append(set)
        sortTrapShootingSets()
        save()
    }

    func updateTrapShootingSet(_ set: TrapShootingSet) {
        guard let idx = trapShootingSets.firstIndex(where: { $0.id == set.id }) else { return }
        trapShootingSets[idx] = set
        sortTrapShootingSets()
        save()
    }

    func deleteTrapShootingSet(_ set: TrapShootingSet) {
        trapShootingSets.removeAll { $0.id == set.id }
        save()
    }

    func deleteTrapShootingSet(id: UUID) {
        trapShootingSets.removeAll { $0.id == id }
        save()
    }

    private func sortTrapShootingSets() {
        trapShootingSets.sort { $0.date > $1.date }
    }

    // MARK: - Trap Shooting Analysis

    func generateTrapAnalysis() {
        guard config.llmConfig.morningBriefingEnabled else {
            trapAnalysisError = "LLM integration is disabled in Settings"
            return
        }
        isGeneratingTrapAnalysis = true
        trapAnalysisError = nil
        Task {
            let service = TrapAnalysisService()
            do {
                let analysis = try await service.generate(
                    sets: trapShootingSets,
                    llmConfig: config.llmConfig
                )
                trapAnalysis = analysis
                save()
            } catch {
                trapAnalysisError = error.localizedDescription
            }
            isGeneratingTrapAnalysis = false
        }
    }

    func clearTrapAnalysisError() {
        trapAnalysisError = nil
    }


}
