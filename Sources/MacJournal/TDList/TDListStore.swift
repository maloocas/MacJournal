import Foundation

// MARK: - [TDList] DataStore extension
//
// All TD List feature mutations live here so the feature is removable
// by deleting the TDList/ folder. See TDListFeature.swift for the
// full removal checklist.

extension DataStore {

    // MARK: - TD Checkoff Tracking

    private func recordCheckoffEvent(itemText: String, section: String, action: TDCheckoffEvent.Action) {
        guard config.tdCheckoffTracking else { return }
        let event = TDCheckoffEvent(
            itemText: itemText,
            section: section,
            action: action,
            timestamp: Date()
        )
        tdCheckoffEvents.append(event)
    }

    // MARK: - Checklist Items (Local)

    private func storedListIndex(on date: Date) -> Int? {
        tdListDays.firstIndex { Calendar.current.isDate($0.date, inSameDayAs: date) }
    }

    private func ensureDay(on date: Date) -> Int {
        if let index = storedListIndex(on: date) { return index }
        tdListDays.append(TDListDay(date: Calendar.current.startOfDay(for: date), items: []))
        return tdListDays.count - 1
    }

    func checklistItems(on date: Date) -> [ChecklistItem] {
        guard let index = storedListIndex(on: date) else { return dailyChecklistItems }
        let day = tdListDays[index]
        guard !dailyChecklistItems.isEmpty else { return day.items }
        var items = day.items
        items.reserveCapacity(items.count + dailyChecklistItems.count)
        for var daily in dailyChecklistItems {
            daily.isChecked = day.checkedDailyIDs.contains(daily.id)
            items.append(daily)
        }
        return items
    }

    enum ChecklistLocation {
        case daily(Int)
        case dated(day: Int, item: Int)
    }

    subscript(task location: ChecklistLocation) -> ChecklistItem {
        get {
            switch location {
            case .daily(let i): return dailyChecklistItems[i]
            case .dated(let day, let i): return tdListDays[day].items[i]
            }
        }
        set {
            switch location {
            case .daily(let i): dailyChecklistItems[i] = newValue
            case .dated(let day, let i): tdListDays[day].items[i] = newValue
            }
        }
    }

    func checklistLocation(id: UUID, on date: Date? = nil) -> ChecklistLocation? {
        if let i = dailyChecklistItems.firstIndex(where: { $0.id == id }) { return .daily(i) }
        if let date {
            guard let day = storedListIndex(on: date),
                  let i = tdListDays[day].items.firstIndex(where: { $0.id == id }) else { return nil }
            return .dated(day: day, item: i)
        }
        for day in tdListDays.indices {
            if let i = tdListDays[day].items.firstIndex(where: { $0.id == id }) { return .dated(day: day, item: i) }
        }
        return nil
    }

    // Ordinary linked tasks can live on another date. Daily completion belongs to the displayed date.
    func checklistItem(id: UUID, on date: Date) -> ChecklistItem? {
        guard let location = checklistLocation(id: id) else { return nil }
        var item = self[task: location]
        if case .daily = location, let day = storedListIndex(on: date) {
            item.isChecked = tdListDays[day].checkedDailyIDs.contains(id)
        }
        return item
    }

    func renameChecklistCategory(_ priority: ChecklistItem.Priority, to name: String) {
        guard config.renameTDCategory(priority, to: name) else { return }
        save(force: true)
    }

    func setChecklistCategoryColor(_ priority: ChecklistItem.Priority, rgb: UInt32) {
        guard config.setTDCategoryColor(priority, rgb: rgb) else { return }
        save(force: true)
    }

    @discardableResult
    func addChecklistCategory(named name: String) -> ChecklistItem.Priority? {
        guard let priority = config.addTDCategory(named: name) else { return nil }
        save(force: true)
        return priority
    }

    func removeChecklistCategory(_ priority: ChecklistItem.Priority) {
        guard config.removeTDCategory(priority) else { return }
        for day in tdListDays.indices where tdListDays[day].items.contains(where: { $0.priority == priority }) {
            tdListDays[day].items.removeAll { $0.priority == priority }
            synchronizeTaskCounts(on: tdListDays[day].date)
        }
        save(force: true)
    }

    @discardableResult
    func synchronizeTodayTaskCounts() -> Bool {
        synchronizeTaskCounts(on: Date())
    }

    @discardableResult
    func synchronizeTaskCounts(on date: Date) -> Bool {
        guard let index = entries.firstIndex(where: { Calendar.current.isDate($0.date, inSameDayAs: date) }) else { return false }
        let day = storedListIndex(on: date).map { tdListDays[$0] }
        guard day != nil || !dailyChecklistItems.isEmpty else { return false }
        let counts = TDListCounts(items: day?.items ?? [])
        let total = counts.totalItems + dailyChecklistItems.count
        let completed = counts.completedItems + (day?.checkedDailyIDs.count ?? 0)
        guard entries[index].totalItems != total || entries[index].completedItems != completed else { return false }
        entries[index].totalItems = total
        entries[index].completedItems = completed
        return true
    }

    func toggleChecklistItem(_ item: ChecklistItem, on date: Date = Date()) {
        guard let index = checklistLocation(id: item.id, on: date) else { return }
        let checked: Bool
        switch index {
        case .daily:
            let day = ensureDay(on: date)
            checked = !tdListDays[day].checkedDailyIDs.contains(item.id)
            if checked { tdListDays[day].checkedDailyIDs.insert(item.id) }
            else { tdListDays[day].checkedDailyIDs.remove(item.id) }
        case .dated(let day, let i):
            tdListDays[day].items[i].isChecked.toggle()
            checked = tdListDays[day].items[i].isChecked
        }
        let updated = self[task: index]
        recordCheckoffEvent(itemText: updated.text, section: updated.priority.rawValue, action: checked ? .checked : .unchecked)
        synchronizeTaskCounts(on: date)
        save(force: true)
    }

    func addChecklistItem(priority: ChecklistItem.Priority, text: String, durationMinutes: Int = 30, on date: Date = Date()) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, config.tdCategories.contains(priority) else { return }
        let item = ChecklistItem(priority: priority, text: trimmed, durationMinutes: durationMinutes)
        if priority == .p4 {
            dailyChecklistItems.append(item)
        } else {
            let day = ensureDay(on: date)
            tdListDays[day].items.append(item)
        }
        synchronizeTaskCounts(on: date)
        save(force: true)
    }

    @discardableResult
    func moveChecklistItem(id: UUID, to priority: ChecklistItem.Priority, on date: Date = Date()) -> Bool {
        guard config.tdCategories.contains(priority), let index = checklistLocation(id: id, on: date) else { return false }
        guard self[task: index].priority != priority else { return true }
        switch index {
        case .daily(let i):
            let day = ensureDay(on: date)
            var item = dailyChecklistItems.remove(at: i)
            item.priority = priority
            item.isChecked = tdListDays[day].checkedDailyIDs.contains(id)
            tdListDays[day].items.append(item)
            removeDailyChecks(id: id)
            // Other dates keep their scheduled blocks, not a link to this new day-only task.
            for i in plannerEvents.indices where plannerEvents[i].checklistItemID == id
                && !Calendar.current.isDate(plannerEvents[i].date, inSameDayAs: date) {
                plannerEvents[i].checklistItemID = nil
            }
        case .dated(let day, let i):
            if priority == .p4 {
                var item = tdListDays[day].items.remove(at: i)
                if item.isChecked { tdListDays[day].checkedDailyIDs.insert(id) }
                item.priority = .p4
                item.isChecked = false
                dailyChecklistItems.append(item)
            } else {
                tdListDays[day].items[i].priority = priority
            }
        }
        save(force: true)
        return true
    }

    func deleteChecklistItem(_ item: ChecklistItem, on date: Date = Date()) {
        guard let index = checklistLocation(id: item.id, on: date) else { return }
        switch index {
        case .daily(let i):
            dailyChecklistItems.remove(at: i)
            removeDailyChecks(id: item.id)
            _ = ensureDay(on: date) // Keep an explicitly empty checklist when the last Daily task is removed.
        case .dated(let day, let i):
            tdListDays[day].items.remove(at: i)
        }
        synchronizeTaskCounts(on: date)
        save(force: true)
    }

    private func removeDailyChecks(id: UUID) {
        for day in tdListDays.indices where tdListDays[day].checkedDailyIDs.contains(id) {
            tdListDays[day].checkedDailyIDs.remove(id)
        }
    }

    func updateChecklistItemText(_ item: ChecklistItem, newText: String, on date: Date = Date()) {
        let trimmed = newText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = checklistLocation(id: item.id, on: date) else { return }
        updateChecklistDetails(at: index, on: date, title: trimmed)
    }

    func updateChecklistItemDuration(_ item: ChecklistItem, minutes: Int, on date: Date = Date()) {
        guard minutes > 0, let index = checklistLocation(id: item.id, on: date) else { return }
        updateChecklistDetails(at: index, on: date, duration: minutes)
    }

    func clearChecklistItemsExceptDaily(on date: Date = Date()) {
        guard let day = storedListIndex(on: date), !tdListDays[day].items.isEmpty else { return }
        tdListDays[day].items.removeAll()
        synchronizeTaskCounts(on: date)
        save(force: true)
    }

    func uncheckAllChecklistItems(on date: Date = Date()) {
        guard let day = storedListIndex(on: date) else { return }
        var changed = !tdListDays[day].checkedDailyIDs.isEmpty
        if changed {
            if config.tdCheckoffTracking {
                for item in dailyChecklistItems where tdListDays[day].checkedDailyIDs.contains(item.id) {
                    recordCheckoffEvent(itemText: item.text, section: item.priority.rawValue, action: .unchecked)
                }
            }
            tdListDays[day].checkedDailyIDs.removeAll()
        }
        for index in tdListDays[day].items.indices where tdListDays[day].items[index].isChecked {
            let item = tdListDays[day].items[index]
            tdListDays[day].items[index].isChecked = false
            recordCheckoffEvent(itemText: item.text, section: item.priority.rawValue, action: .unchecked)
            changed = true
        }
        if changed {
            synchronizeTaskCounts(on: date)
            save(force: true)
        }
    }

    // MARK: - Daily Goals (embedded in TD List views)

    var todayDailyGoals: [DailyGoal] {
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: Date())
        return dailyGoals.filter { cal.startOfDay(for: $0.date) == todayStart }
    }

    func addDailyGoal(text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard todayDailyGoals.count < DailyGoal.maxPerDay else { return }
        let goal = DailyGoal(text: trimmed)
        dailyGoals.append(goal)
        save()
    }

    func toggleDailyGoal(id: UUID) {
        guard let index = dailyGoals.firstIndex(where: { $0.id == id }) else { return }
        dailyGoals[index].isChecked.toggle()
        save()
    }

    func deleteDailyGoal(id: UUID) {
        dailyGoals.removeAll { $0.id == id }
        save()
    }

    func updateDailyGoalText(id: UUID, text: String) {
        guard let index = dailyGoals.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        dailyGoals[index].text = trimmed
        save()
    }

}
