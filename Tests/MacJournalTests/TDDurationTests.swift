import XCTest
@testable import MacJournal

final class TDDurationTests: XCTestCase {
    func testLegacyTaskLoadsWithDefaultDurationAndState() throws {
        let id = UUID()
        let json = """
        {"id":"\(id)","priority":"P4","text":"Read","isChecked":true}
        """
        let item = try JSONDecoder().decode(ChecklistItem.self, from: Data(json.utf8))
        XCTAssertEqual(item.id, id)
        XCTAssertEqual(item.priority, .p4)
        XCTAssertEqual(item.text, "Read")
        XCTAssertTrue(item.isChecked)
        XCTAssertEqual(item.durationMinutes, 30)
    }

    func testDurationsSurviveAppDataExportAndRoundTrip() throws {
        let items = [
            ChecklistItem(priority: .p0, text: "Write", durationMinutes: 90),
            ChecklistItem(priority: .p4, text: "Read", isChecked: true, durationMinutes: 15)
        ]
        let data = AppData(entries: [], config: AppConfig(), checklistItems: items)
        let restored = try JSONDecoder().decode(AppData.self, from: JSONEncoder().encode(data))
        XCTAssertEqual(restored.checklistItems, items)
    }

    func testMissingNullAndNonpositiveImportedDurationsDefaultToThirty() throws {
        let cases = ["", ",\"durationMinutes\":null", ",\"durationMinutes\":0", ",\"durationMinutes\":-30"]
        for duration in cases {
            let json = """
            {"id":"\(UUID())","priority":"P1","text":"Plan","isChecked":false\(duration)}
            """
            let item = try JSONDecoder().decode(ChecklistItem.self, from: Data(json.utf8))
            XCTAssertEqual(item.text, "Plan")
            XCTAssertEqual(item.durationMinutes, 30)
        }
    }
}
