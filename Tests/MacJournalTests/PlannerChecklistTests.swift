import XCTest
@testable import MacJournal

@MainActor
final class PlannerChecklistTests: XCTestCase {
    func testDropAndEditsSyncAllBlocksByTaskIDAcrossDatesAndReload() async throws {
        try withStore { store, directory in
            let task = ChecklistItem(priority: .p0, text: "Research", durationMinutes: 37)
            let unrelated = ChecklistItem(priority: .p1, text: task.text, durationMinutes: 50)
            let today = Calendar.current.startOfDay(for: Date())
            store.tdListDays = [TDListDay(date: today, items: [task, unrelated])]
            let tomorrow = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: 1, to: today))

            XCTAssertFalse(store.handlePlannerDrop("not a task", on: today, at: 600))
            XCTAssertFalse(store.handlePlannerDrop(UUID().uuidString, on: today, at: 600))
            XCTAssertTrue(store.handlePlannerDrop(task.id.uuidString, on: today, at: 1425))
            XCTAssertTrue(store.handlePlannerDrop(task.id.uuidString, on: tomorrow, at: 720))
            XCTAssertTrue(store.handlePlannerDrop(unrelated.id.uuidString, on: today, at: 600))
            XCTAssertTrue(store.addPlannerEvent(title: task.text, on: today, at: 900))
            let first = store.plannerEvents[0]
            let second = store.plannerEvents[1]
            let unrelatedBlocks = Array(store.plannerEvents[2...])
            XCTAssertEqual(first.checklistItemID, task.id)
            XCTAssertEqual(first.durationMinutes, 37)
            XCTAssertEqual(first.endMinute, 1440)

            store.updateChecklistItemText(task, newText: " Draft outline ")
            store.updateChecklistItemDuration(task, minutes: 52)
            XCTAssertEqual(store.plannerEvents.prefix(2).map(\.title), ["Draft outline", "Draft outline"])
            XCTAssertEqual(store.plannerEvents.prefix(2).map(\.durationMinutes), [52, 52])
            XCTAssertEqual(store.plannerEvents.prefix(2).map(\.startMinute), [1388, 720])

            XCTAssertTrue(store.updatePlannerEvent(id: second.id, title: " Review outline ", startMinute: 740, durationMinutes: 23))
            XCTAssertEqual(store.checklistItems[0].text, "Review outline")
            XCTAssertEqual(store.checklistItems[0].durationMinutes, 23)
            XCTAssertEqual(store.plannerEvents.prefix(2).map(\.title), ["Review outline", "Review outline"])
            XCTAssertEqual(store.plannerEvents.prefix(2).map(\.durationMinutes), [23, 23])
            XCTAssertEqual(store.plannerEvents.prefix(2).map(\.startMinute), [1388, 740])
            XCTAssertEqual(store.plannerEvents.prefix(2).map(\.date), [today, tomorrow])
            XCTAssertEqual(store.checklistItems[1], unrelated)
            XCTAssertEqual(Array(store.plannerEvents[2...]), unrelatedBlocks)

            let restored = DataStore(directory: directory)
            XCTAssertEqual(restored.checklistItems, store.checklistItems)
            XCTAssertEqual(restored.plannerEvents, store.plannerEvents)
            restored.updateChecklistItemText(task, newText: "Final outline")
            XCTAssertEqual(restored.plannerEvents.prefix(2).map(\.title), ["Final outline", "Final outline"])
        }
    }

    func testLegacyDailyTasksMigrateIntoTodayWithoutChangingIdentityOrCompletion() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let task = LegacyDailyRecurringTask(id: UUID(), text: "Stretch", lastCompletedDate: Date())
        let legacyTaskObject = try JSONSerialization.jsonObject(with: JSONEncoder().encode(task))
        var payload = try XCTUnwrap(JSONSerialization.jsonObject(
            with: JSONEncoder().encode(AppData(entries: [], config: AppConfig()))
        ) as? [String: Any])
        payload["dailyRecurringTasks"] = [legacyTaskObject]
        let data = try JSONSerialization.data(withJSONObject: payload)
        try data.write(to: directory.appendingPathComponent("data.json"))

        let store = DataStore(directory: directory)
        let migrated = try XCTUnwrap(store.checklistItems.first)
        XCTAssertEqual(migrated.id, task.id)
        XCTAssertEqual(migrated.priority, .p4)
        XCTAssertEqual(migrated.text, task.text)
        XCTAssertTrue(migrated.isChecked)
        let migratedData = try Data(contentsOf: directory.appendingPathComponent("data.json"))
        let migratedObject = try XCTUnwrap(JSONSerialization.jsonObject(with: migratedData) as? [String: Any])
        XCTAssertNil(migratedObject["checklistItems"])
        XCTAssertNil(migratedObject["dailyRecurringTasks"])
        let reopened = DataStore(directory: directory)
        XCTAssertEqual(reopened.checklistItems.map(\.id), [task.id])
    }

    func testDatedStorageOverridesUndatedLegacyKeysWithoutChangingTodayCounts() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let yesterday = try XCTUnwrap(calendar.date(byAdding: .day, value: -1, to: today))
        let historicalTask = ChecklistItem(priority: .p1, text: "Historical")
        let staleLegacyTask = ChecklistItem(priority: .p0, text: "Stale legacy")
        let entry = Entry(date: today, sleepHours: 8, socialMins: 0, breakfast: .healthy, lunch: .healthy,
                          dinner: .healthy, totalItems: 6, completedItems: 2, readingPages: 0, meditated: false)
        let legacyData = AppData(entries: [entry], config: AppConfig(), checklistItems: [staleLegacyTask],
                                 tdListDays: [TDListDay(date: yesterday, items: [historicalTask])])
        let url = directory.appendingPathComponent("data.json")
        let originalData = try JSONEncoder().encode(legacyData)
        try originalData.write(to: url)

        let store = DataStore(directory: directory)

        XCTAssertEqual(store.checklistItems(on: yesterday), [historicalTask])
        XCTAssertTrue(store.checklistItems.isEmpty)
        XCTAssertEqual(store.entries.first?.totalItems, 6)
        XCTAssertEqual(store.entries.first?.completedItems, 2)
        XCTAssertEqual(try Data(contentsOf: url), originalData)
    }

    func testChecklistJSONExportAndImportMergeListsAndCategoryPresentation() async throws {
        let sourceDirectory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let destinationDirectory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {
            try? FileManager.default.removeItem(at: sourceDirectory)
            try? FileManager.default.removeItem(at: destinationDirectory)
        }
        let source = DataStore(directory: sourceDirectory)
        let destination = DataStore(directory: destinationDirectory)
        let calendar = Calendar.current
        let importDate = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: Date())))
        let unrelatedDate = try XCTUnwrap(calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: Date())))
        let section = try XCTUnwrap(source.addChecklistCategory(named: "Imported category"))
        source.setChecklistCategoryColor(section, rgb: 0x123456)
        let sharedID = UUID()
        let importedTask = ChecklistItem(id: sharedID, priority: section, text: "Imported title")
        let newTask = ChecklistItem(priority: section, text: "New imported task")
        source.tdListDays = [TDListDay(date: importDate, items: [importedTask, newTask])]
        let otherDayTask = ChecklistItem(priority: .p1, text: "Keep this date")
        destination.tdListDays = [
            TDListDay(date: importDate, items: [ChecklistItem(id: sharedID, priority: section, text: "Local title")]),
            TDListDay(date: unrelatedDate, items: [otherDayTask])
        ]
        destination.save(force: true)

        let exportURL = destinationDirectory.appendingPathComponent("export.json")
        try source.exportJSON(to: exportURL)
        let exportedData = try Data(contentsOf: exportURL)
        let exportedAppData = try JSONDecoder().decode(AppData.self, from: exportedData)
        XCTAssertNil(exportedAppData.checklistItems)
        XCTAssertEqual(exportedAppData.tdListDays?.first?.items, [importedTask, newTask])
        _ = try destination.importJSON(url: exportURL)

        XCTAssertEqual(destination.checklistItems(on: importDate).map(\.id), [sharedID, newTask.id])
        XCTAssertEqual(destination.checklistItems(on: importDate).first?.text, "Local title")
        XCTAssertEqual(destination.checklistItems(on: unrelatedDate), [otherDayTask])
        XCTAssertEqual(destination.config.tdCategoryTitle(for: section), "Imported category")
        XCTAssertEqual(destination.config.tdCategoryColors[section.rawValue], 0x123456)

        let reopened = DataStore(directory: destinationDirectory)
        XCTAssertEqual(reopened.checklistItems(on: importDate), destination.checklistItems(on: importDate))
        XCTAssertEqual(reopened.checklistItems(on: unrelatedDate), [otherDayTask])
    }

    func testChecklistTasksAreIsolatedByDateAndPersistAfterReload() async throws {
        try withStore { store, directory in
            let today = Calendar.current.startOfDay(for: Date())
            let tomorrow = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: 1, to: today))
            let task = ChecklistItem(priority: .p0, text: "Plan")
            store.tdListDays = [TDListDay(date: today, items: [task])]

            store.addChecklistItem(priority: .p1, text: "Tomorrow only", on: tomorrow)
            let tomorrowTask = try XCTUnwrap(store.checklistItems(on: tomorrow).first)
            XCTAssertEqual(store.checklistItems, [task])
            XCTAssertTrue(store.moveChecklistItem(id: tomorrowTask.id, to: .p2, on: tomorrow))
            store.toggleChecklistItem(tomorrowTask, on: tomorrow)
            XCTAssertEqual(store.checklistItems(on: tomorrow).first?.priority, .p2)
            XCTAssertEqual(store.checklistItems(on: tomorrow).first?.isChecked, true)
            XCTAssertEqual(store.checklistItems, [task])

            let restored = DataStore(directory: directory)
            XCTAssertEqual(restored.checklistItems, [task])
            XCTAssertEqual(restored.checklistItems(on: tomorrow), store.checklistItems(on: tomorrow))
        }
    }

    func testMovingPreservesDurationAndBothResizeHandlesUpdateTheTask() async throws {
        withStore { store, _ in
            let date = Calendar.current.startOfDay(for: Date())
            let task = ChecklistItem(text: "Write", durationMinutes: 37)
            store.tdListDays = [TDListDay(date: date, items: [task])]
            store.scheduleChecklistItem(id: task.id, on: date, at: 540)
            store.scheduleChecklistItem(id: task.id, on: date, at: 720)
            let event = store.plannerEvents[0]

            store.replacePlannerEvent(PlannerEventMouseEdit.move.applying(to: event, quarterHours: 2))
            XCTAssertEqual(store.plannerEvents.map(\.startMinute), [570, 720])
            XCTAssertEqual(store.checklistItems[0].durationMinutes, 37)

            let tail = PlannerEventMouseEdit.resizeEnd.applying(to: store.plannerEvents[0], quarterHours: 1)
            store.replacePlannerEvent(tail)
            XCTAssertEqual(store.checklistItems[0].durationMinutes, 52)
            XCTAssertEqual(store.plannerEvents.map(\.durationMinutes), [52, 52])

            store.replacePlannerEvent(PlannerEventMouseEdit.resizeStart.applying(to: tail, quarterHours: 96))
            XCTAssertEqual(store.checklistItems[0].durationMinutes, 1)
            XCTAssertEqual(store.plannerEvents.map(\.durationMinutes), [1, 1])
            XCTAssertEqual(store.plannerEvents[0].endMinute, tail.endMinute)

            store.updateChecklistItemDuration(task, minutes: Int.max)
            XCTAssertEqual(store.checklistItems[0].durationMinutes, 1440)
            XCTAssertEqual(store.plannerEvents.map(\.startMinute), [0, 0])
            XCTAssertEqual(store.plannerEvents.map(\.endMinute), [1440, 1440])
        }
    }

    func testSectionColorAndCompletionFollowTheLinkedTaskAfterChangesAndReload() async throws {
        withStore { store, directory in
            let date = Calendar.current.startOfDay(for: Date())
            let task = ChecklistItem(priority: .p0, text: "Read")
            store.tdListDays = [TDListDay(date: date, items: [task])]
            store.scheduleChecklistItem(id: task.id, on: date, at: 600)
            let block = store.plannerEvents[0]
            store.setChecklistCategoryColor(.p0, rgb: 0x22CC77)
            store.setChecklistCategoryColor(.p4, rgb: 0xFF8930)
            store.renameChecklistCategory(.p0, to: "Home")
            store.toggleChecklistItem(task)

            let restored = DataStore(directory: directory)
            let item = restored.checklistItems.first { $0.id == block.checklistItemID }
            XCTAssertEqual(item?.priority, .p0)
            XCTAssertEqual(item?.isChecked, true)
            XCTAssertEqual(restored.config.tdCategoryColors["P0"], 0x22CC77)
            XCTAssertEqual(restored.config.tdCategoryTitle(for: .p0), "Home")

            XCTAssertTrue(restored.moveChecklistItem(id: task.id, to: .p4))
            restored.removeChecklistCategory(.p0)
            restored.uncheckAllChecklistItems()
            let reloaded = DataStore(directory: directory)
            XCTAssertEqual(reloaded.checklistItems.first?.priority, .p4)
            XCTAssertEqual(reloaded.checklistItems.first?.isChecked, false)
            XCTAssertEqual(reloaded.config.tdCategoryColors, ["P4": 0xFF8930])
            XCTAssertEqual(reloaded.plannerEvents, [block])
            reloaded.deletePlannerEvent(id: block.id)
            XCTAssertEqual(reloaded.checklistItems.first?.id, task.id)
        }
    }

    func testDailyDefaultsRepeatButScheduledBlocksAndCheckmarksDoNot() async throws {
        try withStore { store, directory in
            let first = Calendar.current.startOfDay(for: Date())
            let second = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: 1, to: first))
            let third = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: 2, to: first))
            store.addChecklistItem(priority: .p4, text: "Walk", durationMinutes: 37, on: first)
            let daily = try XCTUnwrap(store.checklistItems(on: second).first)
            XCTAssertEqual(daily.text, "Walk")
            XCTAssertEqual(daily.durationMinutes, 37)
            XCTAssertTrue(store.plannerEvents.isEmpty)
            store.toggleChecklistItem(daily, on: first)
            XCTAssertEqual(store.checklistItem(id: daily.id, on: first)?.isChecked, true)
            XCTAssertEqual(store.checklistItems(on: second), [daily])
            XCTAssertTrue(store.scheduleChecklistItem(id: daily.id, on: first, at: 602))
            let original = try XCTUnwrap(store.plannerEvents.first)
            XCTAssertEqual(store.plannerEvents.map(\.date), [first])
            XCTAssertTrue(store.scheduleChecklistItem(id: daily.id, on: second, at: 735))
            let secondBlock = store.plannerEvents[1]
            XCTAssertTrue(store.updatePlannerEvent(id: secondBlock.id, title: "Long walk", startMinute: 750, durationMinutes: 48))
            XCTAssertEqual(store.plannerEvents[0], original)
            XCTAssertEqual(store.checklistItems(on: third).first?.durationMinutes, 48)
            XCTAssertEqual(store.checklistItems(on: first).first?.text, "Long walk")
            store.updateChecklistItemDuration(daily, minutes: 24, on: first)
            XCTAssertEqual(store.plannerEvents.map(\.durationMinutes), [24, 48])
            XCTAssertEqual(store.plannerEvents.map(\.startMinute), [602, 750])
            store.toggleChecklistItem(daily, on: second)
            store.uncheckAllChecklistItems(on: first)
            let exported = directory.appendingPathComponent("export.json")
            try store.exportJSON(to: exported)
            let imported = DataStore(directory: directory.appendingPathComponent("imported"))
            _ = try imported.importJSON(url: exported)
            for copy in [DataStore(directory: directory), imported] {
                XCTAssertEqual([first, second, third].map { copy.checklistItems(on: $0).first?.isChecked }, [false, true, false])
                XCTAssertEqual(copy.checklistItems(on: third).map(\.durationMinutes), [24])
                XCTAssertEqual(copy.plannerEvents, store.plannerEvents)
            }
            XCTAssertTrue(store.moveChecklistItem(id: daily.id, to: .p1, on: second))
            XCTAssertTrue(store.checklistItems(on: first).isEmpty)
            XCTAssertTrue(store.checklistItems(on: third).isEmpty)
            XCTAssertEqual(store.checklistItems(on: second).first?.isChecked, true)
            XCTAssertNil(store.plannerEvents[0].checklistItemID)
            XCTAssertEqual(DataStore(directory: directory).plannerEvents, store.plannerEvents)
        }
    }

    func testEarlierDatedDailyRowMigratesWithoutSchedulingFutureDays() async throws {
        try withStore { _, directory in
            let today = Calendar.current.startOfDay(for: Date())
            let before = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: -1, to: today))
            let item = ChecklistItem(priority: .p4, text: "Read", isChecked: true, durationMinutes: 17)
            let block = PlannerEvent(date: before, title: item.text, startMinute: 595, durationMinutes: 17, checklistItemID: item.id)
            let data = AppData(entries: [], config: AppConfig(), tdListDays: [.init(date: before, items: [item])], plannerEvents: [block])
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try JSONEncoder().encode(data).write(to: directory.appendingPathComponent("data.json"))
            let migrated = DataStore(directory: directory)
            XCTAssertEqual(migrated.checklistItems(on: before), [item])
            XCTAssertEqual(migrated.checklistItems.first?.id, item.id)
            XCTAssertEqual(migrated.checklistItems.first?.isChecked, false)
            migrated.clearChecklistItemsExceptDaily(on: before)
            XCTAssertEqual(DataStore(directory: directory).checklistItems.first?.durationMinutes, 17)
            XCTAssertEqual(migrated.plannerEvents, [block])
            migrated.deleteChecklistItem(item, on: today)
            XCTAssertTrue(migrated.checklistItems(on: before).isEmpty)
            XCTAssertEqual(migrated.plannerEvents, [block])
        }
    }

    private func withStore(_ body: (DataStore, URL) throws -> Void) rethrows {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try body(DataStore(directory: directory), directory)
    }
}
