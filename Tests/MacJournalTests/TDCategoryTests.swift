import XCTest
@testable import MacJournal

final class TDCategoryTests: XCTestCase {
    func testRenamedCategoriesSurviveSavingWithoutChangingTaskIdentity() throws {
        var config = try JSONDecoder().decode(AppConfig.self, from: Data("{}".utf8))
        for priority in config.tdCategories where priority != .p4 {
            XCTAssertTrue(config.renameTDCategory(priority, to: "  Custom \(priority.rawValue) \n"))
        }
        let item = ChecklistItem(priority: .p3, text: "Meet advisor", isChecked: true)
        let saved = AppData(entries: [], config: config, checklistItems: [item])
        let restored = try JSONDecoder().decode(AppData.self, from: JSONEncoder().encode(saved))
        for priority in config.tdCategories where priority != .p4 {
            XCTAssertEqual(restored.config.tdCategoryTitle(for: priority), "Custom \(priority.rawValue)")
        }
        XCTAssertEqual(restored.checklistItems, [item])
    }

    func testDailyCannotBeRenamedAndBlankNamesDoNotReplaceExistingNames() {
        var config = AppConfig(tdCategoryNames: ["P4": "Not Daily"])
        XCTAssertFalse(config.renameTDCategory(.p4, to: "Other"))
        XCTAssertEqual(config.tdCategoryTitle(for: .p4), "Daily")
        XCTAssertTrue(config.renameTDCategory(.p0, to: "Work"))
        XCTAssertFalse(config.renameTDCategory(.p0, to: " \n\t "))
        XCTAssertEqual(config.tdCategoryTitle(for: .p0), "Work")
    }

    func testUpcomingTasksMigrateWithoutLosingTaskDataAndCountTowardProgress() throws {
        let id = UUID()
        let json = """
        [{"id":"\(id)","priority":"Upcoming","text":"Plan trip","isChecked":true},
         {"id":"\(UUID())","priority":"P4","text":"Read","isChecked":false}]
        """
        let items = try JSONDecoder().decode([ChecklistItem].self, from: Data(json.utf8))
        XCTAssertEqual(items[0], ChecklistItem(id: id, priority: .p1, text: "Plan trip", isChecked: true))
        let counts = TDListCounts(items: items)
        XCTAssertEqual(counts.totalItems, 2)
        XCTAssertEqual(counts.completedItems, 1)
        let saved = try JSONSerialization.jsonObject(with: JSONEncoder().encode(items)) as! [[String: Any]]
        XCTAssertEqual(saved[0]["priority"] as? String, "P1")
        XCTAssertFalse(AppConfig().tdCategories.contains { $0.rawValue == "Upcoming" })
    }

    func testCustomSectionsWithSameNameKeepIndependentTasksAcrossSaving() throws {
        var config = AppConfig()
        let first = try XCTUnwrap(config.addTDCategory(named: "  Projects \n"))
        let second = try XCTUnwrap(config.addTDCategory(named: "Projects"))
        XCTAssertNotEqual(first, second)
        XCTAssertEqual(config.tdCategoryTitle(for: first), "Projects")
        let items = [
            ChecklistItem(priority: first, text: "Build desk", isChecked: true),
            ChecklistItem(priority: second, text: "Plan garden")
        ]
        let saved = AppData(entries: [], config: config, checklistItems: items)
        let restored = try JSONDecoder().decode(AppData.self, from: JSONEncoder().encode(saved))
        XCTAssertEqual(restored.config.tdCategories, config.tdCategories)
        XCTAssertEqual(restored.checklistItems, items)
        config = restored.config
        XCTAssertTrue(config.renameTDCategory(first, to: "Home"))
        XCTAssertEqual(config.tdCategoryTitle(for: second), "Projects")
        XCTAssertTrue(config.removeTDCategory(first))
        XCTAssertTrue(config.tdCategories.contains(second))
        XCTAssertEqual(config.tdCategoryTitle(for: second), "Projects")
    }

    func testRemovingAllOtherSectionsKeepsDailyAfterReloadAndAllowsAddingAgain() throws {
        var config = AppConfig()
        XCTAssertNil(config.addTDCategory(named: " \n\t "))
        for priority in config.tdCategories where priority != .p4 {
            XCTAssertTrue(config.removeTDCategory(priority))
            XCTAssertFalse(config.renameTDCategory(priority, to: "Removed"))
        }
        XCTAssertFalse(config.removeTDCategory(.p4))
        config = try JSONDecoder().decode(AppConfig.self, from: JSONEncoder().encode(config))
        XCTAssertEqual(config.tdCategories, [.p4])
        let added = try XCTUnwrap(config.addTDCategory(named: "New section"))
        XCTAssertEqual(config.tdCategories, [added, .p4])
        XCTAssertTrue(config.removeTDCategory(added))
        XCTAssertFalse(config.removeTDCategory(added))
        XCTAssertEqual(config.tdCategories, [.p4])
    }
}
