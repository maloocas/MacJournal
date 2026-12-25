import XCTest
@testable import MacJournal

final class StatsTimelineTests: XCTestCase {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }()

    func testTrendShowsLoggedZeroAndBreaksAcrossAnUnloggedDayDuringDaylightSavingChange() {
        let zero = entry(on: date(9, hour: 22), pages: 0)
        let logged = entry(on: date(7, hour: 18), pages: 12)
        let earlier = entry(on: date(6, hour: 12), pages: 8)
        let timeline = StatsTimeline(
            entries: [zero, entry(on: date(5, hour: 23), pages: 99), logged, earlier,
                      entry(on: date(7, hour: 8), pages: 99), entry(on: date(11), pages: 99)],
            windowDays: 5,
            now: date(10, hour: 13),
            calendar: calendar
        )

        let points = timeline.points { Double($0.readingPages) }
        XCTAssertEqual(timeline.days.map(\.date), (6...10).map { date($0) })
        XCTAssertEqual(points.map(\.date), [date(6), date(7), date(7), date(9)])
        XCTAssertEqual(points.map(\.value), [8, 99, 12, 0])
        XCTAssertEqual(points[0].segment, points[2].segment)
        XCTAssertNotEqual(points[2].segment, points[3].segment)
        XCTAssertEqual(points.map(\.position), [0, 0.75, 1.25, 3])
        XCTAssertNil(DailyTrendAxis(timeline: timeline, calendar: calendar).badgeValue(in: points))
    }

    func testOneDayWindowDistinguishesNoEntryFromLoggedZero() {
        let now = date(10, hour: 13)
        let empty = StatsTimeline(entries: [], windowDays: 1, now: now, calendar: calendar)
        XCTAssertTrue(empty.points(\.sleepHours).isEmpty)
        XCTAssertEqual(empty.window.start, date(10))
        XCTAssertEqual(empty.window.end, date(11))

        let logged = StatsTimeline(entries: [entry(on: now, pages: 0)], windowDays: 1, now: now, calendar: calendar)
        XCTAssertEqual(logged.points(\.sleepHours).map(\.value), [0])
        let axis = DailyTrendAxis(timeline: logged, calendar: calendar)
        XCTAssertEqual(axis.dates, [date(10)])
        XCTAssertEqual(axis.badgeValue(in: logged.points(\.sleepHours)), 0)
        XCTAssertTrue(axis.domain.contains(logged.points(\.sleepHours)[0].position))
    }

    func testCheckoffEventsUseLocalCalendarWindowAndIgnoreUnchecks() {
        let timeline = StatsTimeline(entries: [], windowDays: 3, now: date(10, hour: 13), calendar: calendar)
        let dates = [date(7, hour: 23), date(8), date(8, hour: 16), date(9, hour: 16), date(10, hour: 23), date(11)]
        let checked = dates.map { TDCheckoffEvent(itemText: "Task", section: "p1", action: .checked, timestamp: $0) }
        let unchecked = TDCheckoffEvent(itemText: "Task", section: "p1", action: .unchecked, timestamp: date(8, hour: 16))
        let counts = HourlyCheckoffCounts(events: checked + [unchecked], window: timeline.window, calendar: calendar)

        XCTAssertEqual(counts.total, 4)
        XCTAssertEqual(counts.byHour[0], 1)
        XCTAssertEqual(counts.byHour[16], 2)
        XCTAssertEqual(counts.byHour[23], 1)
    }

    func testDashboardUsesLatestNonFutureLogAndCountsOnlyLoggedMealsInItsWeek() {
        let firstDay = entry(on: date(4), pages: 0)
        let outside = entry(on: date(3, hour: 23), pages: 0)
        let future = entry(on: date(11), pages: 100)
        var today = entry(on: date(10, hour: 9), pages: 25)
        today.breakfast = .healthy
        today.lunch = .fancy
        today.totalItems = 4
        today.completedItems = 3
        today.sleepHours = 7
        today.socialMins = 180
        today.computeKPIs(config: AppConfig())

        let dashboard = DashboardLogSnapshot(entries: [future, firstDay, today, outside],
                                              now: date(10, hour: 13), calendar: calendar)
        XCTAssertEqual(dashboard.latest?.id, today.id)
        XCTAssertEqual(dashboard.dietCounts, [.healthy: 1, .fancy: 1, .skipped: 4])
        XCTAssertEqual(dashboard.radarScores?.map(\.value), [75, 50, 100])
    }

    @MainActor
    func testTaskBarsPreserveBothLoggedCountsWhenCompletedExceedsTotal() {
        let chart = BarChartView(completedItems: 5, totalItems: 2)
        XCTAssertEqual(chart.bars.first { $0.type == "Completed" }?.value, 5)
        XCTAssertEqual(chart.bars.first { $0.type == "Total" }?.value, 2)
    }

    @MainActor
    func testManualLogCountsSurviveReloadAndImportButStillSyncOnChecklistChanges() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = DataStore(directory: directory)
        let now = Date()
        store.addChecklistItem(priority: .p1, text: "Tracked task", on: now)
        var logged = entry(on: now, pages: 0)
        logged.totalItems = 8
        logged.completedItems = 6
        try store.addOrUpdate(entry: &logged)

        let export = directory.appendingPathComponent("export.json")
        try store.exportJSON(to: export)
        let imported = DataStore(directory: directory.appendingPathComponent("imported"))
        _ = try imported.importJSON(url: export)
        for copy in [DataStore(directory: directory), imported] {
            let saved = try XCTUnwrap(copy.entries.first)
            XCTAssertEqual(saved.totalItems, 8)
            XCTAssertEqual(saved.completedItems, 6)
            XCTAssertEqual(saved.kpis?.tdi, 75)

            let task = try XCTUnwrap(copy.checklistItems(on: now).first)
            copy.toggleChecklistItem(task, on: now)
            XCTAssertEqual(copy.entries.first?.completedItems, 1)
            XCTAssertEqual(copy.entries.first?.kpis?.tdi, 100)
        }
    }

    @MainActor
    func testUpdatedAndDeletedFinalLogAreReflectedAfterReload() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = DataStore(directory: directory)
        let now = date(10, hour: 13)
        var logged = entry(on: now, pages: 45)
        try store.addOrUpdate(entry: &logged)
        logged.readingPages = 0
        try store.addOrUpdate(entry: &logged)

        let reopened = DataStore(directory: directory)
        let updated = StatsTimeline(entries: reopened.entries, windowDays: 1, now: now, calendar: calendar)
        XCTAssertEqual(updated.points { Double($0.readingPages) }.map(\.value), [0])
        try reopened.deleteEntry(id: logged.id)
        XCTAssertTrue(DataStore(directory: directory).entries.isEmpty)
    }

    func testLogSpacingKeepsDistinctRecordsOnTheSameDayAndNeverInsertsMissingValues() {
        let logs = [entry(on: date(7, hour: 18), pages: 9), entry(on: date(7, hour: 3), pages: 4),
                    entry(on: date(9), pages: 0), entry(on: date(11), pages: 60)]
        let timeline = StatsTimeline(entries: logs, windowDays: 5, now: date(10), calendar: calendar, spacing: .logs)
        let points = timeline.points { Double($0.readingPages) }
        let axis = DailyTrendAxis(timeline: timeline, calendar: calendar)
        XCTAssertEqual(points.map(\.value), [4, 9, 0])
        XCTAssertEqual(points.map(\.position), [0, 1, 2])
        XCTAssertEqual(axis.dates, [date(7), date(7), date(9)])
        XCTAssertEqual(Set(points.map(\.segment)).count, 1)
        XCTAssertEqual(axis.badgeValue(in: points), 0)
        XCTAssertEqual(DashboardLogSnapshot(entries: logs, now: date(10), calendar: calendar).dietCounts, [.skipped: 9])
    }

    func testVacationBreaksAllTrendsEvenWithoutALogOrWithMultipleLogs() {
        let daysOff: Set<VacationDay> = [VacationDay(date(8, hour: 23), calendar: calendar),
                                         VacationDay(date(9), calendar: calendar)]
        var before = entry(on: date(7), pages: 3)
        before.totalItems = 4
        before.completedItems = 2
        before.computeKPIs(config: AppConfig())
        var after = entry(on: date(10), pages: 0)
        after.computeKPIs(config: AppConfig())
        let logs = [before, entry(on: date(8, hour: 1), pages: 25), entry(on: date(8, hour: 19), pages: 50), after]
        for spacing: StatsSpacing in [.logs, .calendar] {
            let timeline = StatsTimeline(entries: logs, windowDays: 4, now: date(10), calendar: calendar,
                                         spacing: spacing, vacationDays: daysOff)
            let axis = DailyTrendAxis(timeline: timeline, calendar: calendar)
            XCTAssertEqual(axis.dates, (7...10).map { date($0) })
            XCTAssertEqual(timeline.days.flatMap(\.logs).map(\.id), [before.id, after.id])
            XCTAssertEqual(timeline.days.filter(\.isVacation).map(\.date), [date(8), date(9)])
            for points in [
                timeline.points { $0.kpis.map { Double($0.efficiency) } },
                timeline.points { $0.kpis.map { Double($0.tdi) } },
                timeline.points { Double($0.readingPages) },
                timeline.points(\.sleepHours),
                timeline.points { Double($0.completedItems) }
            ] {
                XCTAssertEqual(points.map(\.position), [0, 3])
                XCTAssertEqual(points.map(\.date), [date(7), date(10)])
                XCTAssertNotEqual(points.first?.segment, points.last?.segment)
            }
            XCTAssertEqual(axis.badgeValue(in: timeline.points { Double($0.readingPages) }), 0)
        }
    }

    func testVacationAtWindowEdgesDoesNotShowABadgeOrCountCheckoffs() {
        let daysOff: Set<VacationDay> = [VacationDay(date(8), calendar: calendar), VacationDay(date(10), calendar: calendar)]
        let logs = [entry(on: date(9), pages: 14), entry(on: date(10), pages: 23)]
        for spacing: StatsSpacing in [.logs, .calendar] {
            let timeline = StatsTimeline(entries: logs, windowDays: 3, now: date(10), calendar: calendar,
                                         spacing: spacing, vacationDays: daysOff)
            let axis = DailyTrendAxis(timeline: timeline, calendar: calendar)
            let points = timeline.points { Double($0.readingPages) }
            XCTAssertEqual(axis.dates, (8...10).map { date($0) })
            XCTAssertEqual(points.map(\.position), [1])
            XCTAssertNil(axis.badgeValue(in: points))
            let vacationOnly = StatsTimeline(entries: logs, windowDays: 1, now: date(10), calendar: calendar,
                                             spacing: spacing, vacationDays: daysOff)
            XCTAssertTrue(vacationOnly.points(\.sleepHours).isEmpty)
            XCTAssertEqual(DailyTrendAxis(timeline: vacationOnly, calendar: calendar).dates, [date(10)])
        }
        let events = (8...10).map {
            TDCheckoffEvent(itemText: "Task", section: "p1", action: .checked, timestamp: date($0, hour: 23))
        }
        let counts = HourlyCheckoffCounts(events: events, window: DateInterval(start: date(8), end: date(11)),
                                          calendar: calendar, vacationDays: daysOff)
        XCTAssertEqual(counts.total, 1)
        XCTAssertEqual(counts.byHour[23], 1)
    }

    @MainActor
    func testVacationPersistsWithoutCreatingALogAndUndoRestoresSavedMetrics() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = DataStore(directory: directory)
        let selected = date(10, hour: 12)
        let day = Calendar.current.startOfDay(for: selected)
        try store.toggleVacation(on: selected)
        let reopened = DataStore(directory: directory)
        XCTAssertEqual(reopened.vacationDays, [VacationDay(day)])
        XCTAssertTrue(reopened.entries.isEmpty)

        let export = directory.appendingPathComponent("export.json")
        try reopened.exportJSON(to: export)
        let importedURL = directory.appendingPathComponent("imported")
        let imported = DataStore(directory: importedURL)
        _ = try imported.importJSON(url: export)
        XCTAssertEqual(DataStore(directory: importedURL).vacationDays, [VacationDay(day)])

        var log = entry(on: selected, pages: 33)
        try reopened.addOrUpdate(entry: &log, reflection: "Kept")
        let saved = DataStore(directory: directory)
        let hidden = StatsTimeline(entries: saved.entries, windowDays: 1, now: selected, calendar: .current,
                                   spacing: .logs, vacationDays: saved.vacationDays)
        XCTAssertTrue(hidden.points { Double($0.readingPages) }.isEmpty)
        try saved.toggleVacation(on: day)
        let restored = DataStore(directory: directory)
        XCTAssertTrue(restored.vacationDays.isEmpty)
        XCTAssertEqual(restored.entries.first?.id, log.id)
        XCTAssertEqual(restored.journalEntry(for: selected)?.text, "Kept")
        let visible = StatsTimeline(entries: restored.entries, windowDays: 1, now: selected, calendar: .current,
                                    spacing: .logs, vacationDays: restored.vacationDays)
        XCTAssertEqual(visible.points { Double($0.readingPages) }.map(\.value), [33])
    }

    @MainActor
    func testCurrentLogsOmitRetiredMeasurementsAndEditsKeepHistoricalScores() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = DataStore(directory: directory)
        var historical = Entry(date: date(7, hour: 12), sleepHours: 8, socialMins: 60,
                               breakfast: .healthy, lunch: .junk, dinner: .skipped,
                               totalItems: 4, completedItems: 2, readingPages: 0, meditated: false)
        try store.addOrUpdate(entry: &historical)
        var edit = Entry(id: historical.id, date: historical.date, sleepHours: 8,
                         totalItems: 4, completedItems: 2, readingPages: 25)
        try store.addOrUpdate(entry: &edit)
        var new = Entry(date: date(9, hour: 12), sleepHours: 8, totalItems: 4, completedItems: 2, readingPages: 25)
        try store.addOrUpdate(entry: &new)
        let reopened = DataStore(directory: directory)
        let previous = try XCTUnwrap(reopened.entries.first { $0.id == historical.id })
        XCTAssertEqual(previous.socialMins, 60)
        XCTAssertEqual(previous.meditated, false)
        XCTAssertEqual(previous.breakfast, .healthy)
        XCTAssertEqual(previous.lunch, .junk)
        XCTAssertEqual(previous.dinner, .skipped)
        XCTAssertEqual(previous.kpis?.efficiency, 65)
        let current = try XCTUnwrap(reopened.entries.first { $0.id == new.id })
        XCTAssertNil(current.socialMins)
        XCTAssertNil(current.meditated)
        XCTAssertNil(current.dietScore)
        XCTAssertNil(current.kpis?.focusRatio)
        XCTAssertEqual(current.kpis?.efficiency, 85)
        let dashboard = DashboardLogSnapshot(entries: reopened.entries, now: date(10), calendar: calendar)
        XCTAssertEqual(dashboard.dietCounts, [.healthy: 1, .junk: 1, .skipped: 1])
    }

    func testTravelPreservesTheSelectedDayAndOriginalInstantForLogsAndReflections() throws {
        let pacific = calendar.timeZone
        let mountain = try XCTUnwrap(TimeZone(identifier: "America/Denver"))
        let late = date(6, hour: 23)
        let stamp = LogTimestamp(late, utcOffset: pacific.secondsFromGMT(for: late))
        var log = entry(on: late, pages: 42)
        log.logTimestamp = stamp
        var reflection = JournalEntry(date: late, text: "Reflection")
        reflection.logTimestamp = stamp
        let data = try JSONEncoder().encode(AppData(entries: [log], config: AppConfig(), journalEntries: [reflection]))
        let decoded = try JSONDecoder().decode(AppData.self, from: data)
        var destination = calendar
        destination.timeZone = mountain
        let saved = try XCTUnwrap(decoded.entries.first)
        XCTAssertEqual(destination.component(.day, from: late), 7)
        XCTAssertEqual(destination.component(.day, from: saved.logTimestamp.localDate(in: mountain)), 6)
        XCTAssertEqual(saved.logTimestamp.instant, late)
        XCTAssertEqual(decoded.journalEntries?.first?.logTimestamp, stamp)
    }

    @MainActor
    func testEditingAndMovingDuplicateDateOnlyAffectsSelectedLogAndItsReflection() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let day = Calendar.current.startOfDay(for: date(10, hour: 12))
        let first = entry(on: day.addingTimeInterval(3600), pages: 15)
        var second = entry(on: day.addingTimeInterval(7200), pages: 40)
        let reflection = JournalEntry(date: first.date, text: "First")
        let file = directory.appendingPathComponent("data.json")
        let data = try JSONEncoder().encode(AppData(entries: [first, second], config: AppConfig(), journalEntries: [reflection]))
        try data.write(to: file)

        let store = DataStore(directory: directory)
        XCTAssertNil(store.journalEntry(for: second.date))
        second.readingPages = 30
        try store.addOrUpdate(entry: &second, reflection: "Second")
        let afterEdit = DataStore(directory: directory)
        XCTAssertEqual(afterEdit.entries.map(\.readingPages), [30, 15])
        XCTAssertEqual(afterEdit.journalEntry(for: first.date)?.text, "First")

        let previous = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: -1, to: day))
        try afterEdit.moveLog(id: second.id, to: previous)
        XCTAssertThrowsError(try afterEdit.moveLog(id: first.id, to: previous))
        let reopened = DataStore(directory: directory)
        XCTAssertEqual(reopened.entries.map(\.id), [first.id, second.id])
        XCTAssertEqual(reopened.entries.map(\.readingPages), [15, 30])
        let moved = try XCTUnwrap(reopened.entries.last)
        XCTAssertTrue(Calendar.current.isDate(moved.date, inSameDayAs: previous))
        XCTAssertEqual(reopened.journalEntry(for: moved.date)?.text, "Second")
        XCTAssertEqual(reopened.journalEntry(for: first.date)?.text, "First")

        let exported = directory.appendingPathComponent("original.json")
        try data.write(to: exported)
        let imported = DataStore(directory: directory.appendingPathComponent("imported"))
        XCTAssertEqual(try imported.importJSON(url: exported).imported, 2)
        XCTAssertEqual(try imported.importJSON(url: exported).skipped, 2)
        XCTAssertEqual(imported.entries.map(\.readingPages), [40, 15])
    }

    @MainActor
    func testFailedWritesDoNotPublishUnsavedLogsOrReflectionsAndCanBeRetried() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = DataStore(directory: directory)
        var log = entry(on: date(10), pages: 9)
        try Data().write(to: directory)
        XCTAssertThrowsError(try store.toggleVacation(on: log.date))
        XCTAssertTrue(store.vacationDays.isEmpty)
        XCTAssertThrowsError(try store.addOrUpdate(entry: &log, reflection: "Draft"))
        XCTAssertTrue(store.entries.isEmpty)
        XCTAssertTrue(store.journalEntries.isEmpty)
        try FileManager.default.removeItem(at: directory)
        try store.addOrUpdate(entry: &log, reflection: "Draft")
        let reopened = DataStore(directory: directory)
        XCTAssertEqual(reopened.entries.first?.readingPages, 9)
        XCTAssertEqual(reopened.journalEntries.first?.text, "Draft")
    }

    @MainActor
    func testUnreadableStoreIsNotOverwrittenByDailyLogOrBackgroundSave() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("data.json")
        let original = Data("{\"entries\":[".utf8)
        try original.write(to: file)
        let store = DataStore(directory: directory)
        XCTAssertNotNil(store.persistenceError)
        var log = entry(on: date(10), pages: 8)
        XCTAssertThrowsError(try store.addOrUpdate(entry: &log))
        store.save(force: true)
        XCTAssertEqual(try Data(contentsOf: file), original)
    }

    private func date(_ day: Int, hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour))!
    }

    private func entry(on date: Date, pages: Int) -> Entry {
        Entry(date: date, sleepHours: 0, socialMins: 0, breakfast: .skipped, lunch: .skipped, dinner: .skipped,
              totalItems: 0, completedItems: 0, readingPages: pages, meditated: false)
    }
}
