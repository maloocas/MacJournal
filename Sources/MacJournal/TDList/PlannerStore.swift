import Foundation

extension DataStore {
    @discardableResult
    func scheduleChecklistItem(id: UUID, on date: Date, at minute: Int) -> Bool {
        guard let index = checklistLocation(id: id) else { return false }
        let item = self[task: index]
        let event = PlannerEvent(date: date, title: item.text, startMinute: minute,
                                 durationMinutes: item.durationMinutes, checklistItemID: id)
        if event.durationMinutes != item.durationMinutes {
            self[task: index].durationMinutes = event.durationMinutes
        }
        plannerEvents.append(event)
        save(force: true)
        return true
    }

    @discardableResult
    func addPlannerEvent(title: String, on date: Date, at minute: Int, durationMinutes: Int = 30) -> Bool {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return false }
        plannerEvents.append(PlannerEvent(date: date, title: title, startMinute: minute, durationMinutes: durationMinutes))
        save(force: true)
        return true
    }

    @discardableResult
    func updatePlannerEvent(id: UUID, title: String, startMinute: Int, durationMinutes: Int) -> Bool {
        guard let index = plannerEvents.firstIndex(where: { $0.id == id }) else { return false }
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return false }
        var event = plannerEvents[index]
        if event.startMinute != startMinute || event.durationMinutes != durationMinutes {
            event.setLocalTiming(startMinute: startMinute, durationMinutes: durationMinutes)
        }
        event.title = title
        commitPlannerEvent(event, at: index)
        return true
    }

    // Returns whether additional blocks changed and need to be sent to Google.
    @discardableResult
    func replacePlannerEvent(_ updated: PlannerEvent) -> Bool {
        guard let index = plannerEvents.firstIndex(where: { $0.id == updated.id }) else { return false }
        return commitPlannerEvent(updated, at: index)
    }

    @discardableResult
    private func commitPlannerEvent(_ updated: PlannerEvent, at index: Int) -> Bool {
        let old = plannerEvents[index]
        guard old != updated else { return false }
        var events = plannerEvents
        events[index] = updated
        var changedSiblings = false
        if let itemID = updated.checklistItemID, let location = checklistLocation(id: itemID) {
            let title = updated.title != old.title ? updated.title : nil
            // Extended Google events keep their source timing, outside the single-day task duration.
            let duration = updated.durationMinutes != old.durationMinutes && updated.durationMinutes <= 1440
                ? updated.durationMinutes : nil
            let linkDate = self[task: location].priority == .p4 ? updated.date : nil
            if let title { self[task: location].text = title }
            if let duration { self[task: location].durationMinutes = duration }
            changedSiblings = Self.updateLinkedPlannerEvents(
                in: &events, itemID: itemID, on: linkDate, title: title, duration: duration, excluding: updated.id
            )
        }
        plannerEvents = events
        save(force: true)
        return changedSiblings
    }

    func updateChecklistDetails(at index: ChecklistLocation, on date: Date, title: String? = nil, duration: Int? = nil) {
        let item = self[task: index]
        let linkDate = item.priority == .p4 ? date : nil
        let hasBlocks = plannerEvents.contains { $0.isLinked(to: item.id, on: linkDate) }
        let duration = duration.map { hasBlocks ? PlannerEvent.checklistDuration($0) : $0 }
        guard title.map({ $0 != item.text }) == true || duration.map({ $0 != item.durationMinutes }) == true else { return }
        if let title { self[task: index].text = title }
        if let duration { self[task: index].durationMinutes = duration }
        if hasBlocks {
            var events = plannerEvents
            if Self.updateLinkedPlannerEvents(in: &events, itemID: item.id, on: linkDate, title: title, duration: duration) {
                plannerEvents = events
            }
        }
        save(force: true)
    }


    private static func updateLinkedPlannerEvents(
        in events: inout [PlannerEvent], itemID: UUID, on date: Date?, title: String?, duration: Int?, excluding eventID: UUID? = nil
    ) -> Bool {
        guard title != nil || duration != nil else { return false }
        var changed = false
        for index in events.indices where events[index].id != eventID && events[index].isLinked(to: itemID, on: date) {
            if let title, events[index].title != title {
                events[index].title = title
                changed = true
            }
            if let duration, events[index].durationMinutes != duration {
                let start = events[index].startMinute
                events[index].setLocalTiming(startMinute: start, durationMinutes: duration)
                changed = true
            }
        }
        return changed
    }

    func deletePlannerEvent(id: UUID) {
        guard plannerEvents.contains(where: { $0.id == id }) else { return }
        plannerEvents.removeAll { $0.id == id }
        save(force: true)
    }

    @discardableResult
    func handlePlannerDrop(_ payload: String, on date: Date, at minute: Int) -> Bool {
        guard let id = UUID(uuidString: payload) else { return false }
        return scheduleChecklistItem(id: id, on: date, at: minute)
    }
}
