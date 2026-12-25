import SwiftUI

// MARK: - Dashboard Tab (3-Column Layout)

struct DashboardView: View {
    @EnvironmentObject var store: DataStore
    @EnvironmentObject var themeManager: ThemeManager

    @State private var logSnapshot: DashboardLogSnapshot?
    @State private var avgTDI: Double = 0
    @State private var avgEfficiency: Double = 0
    @State private var avgFocusRatio: Double = 0
    @State private var avgSleep: Double = 0
    @State private var avgReading: Double = 0
    @State private var avgSocial: Double = 0
    @State private var meditationStreak: Int = 0
    @State private var readingStreak: Int = 0

    private var latestEntry: Entry? { logSnapshot?.latest }

    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            leftColumn
                .frame(minWidth: 0, maxWidth: .infinity)
            middleColumn
                .frame(minWidth: 0, maxWidth: .infinity)
            rightColumn
                .frame(minWidth: 0, maxWidth: .infinity)
        }

        .padding(20)
        .background(themeManager.colors.background)
        .onReceive(store.$entries.combineLatest(store.$config)) { entries, config in
            recomputeMetrics(entries: entries, readingTarget: config.readingTarget)
        }
        .onLocalDayRefresh {
            recomputeMetrics(entries: store.entries, readingTarget: store.config.readingTarget)
        }
    }

    // MARK: - Left Column (KPI Wall)

    private var leftColumn: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: "KPIs")

                if let latest = latestEntry, let kpis = latest.kpis {
                    Text("Daily Log · \(latest.dateString)")
                        .font(.system(size: 11))
                        .foregroundColor(themeManager.colors.textMuted)
                    KpiSectionLabel("Performance")

                    CompactKpiCard(
                        label: "TDI",
                        value: "\(kpis.tdi)",
                        unit: "%",
                        delta: deltaString(today: Double(kpis.tdi), avg: avgTDI),
                        accent: MetricColors().tdi
                    )

                    CompactKpiCard(
                        label: "Efficiency",
                        value: "\(kpis.efficiency)",
                        unit: "/100",
                        delta: deltaString(today: Double(kpis.efficiency), avg: avgEfficiency),
                        accent: MetricColors().efficiency
                    )

                    if let focusRatio = kpis.focusRatio {
                        CompactKpiCard(
                            label: "Focus Ratio",
                            value: String(format: "%.2f", focusRatio),
                            unit: "",
                            delta: deltaString(today: focusRatio, avg: avgFocusRatio),
                            accent: Color(red: 0.95, green: 0.70, blue: 0.40)
                        )
                    }

                    KpiSectionLabel("Health & Habits")
                        .padding(.top, 6)

                    CompactKpiCard(
                        label: "Sleep",
                        value: String(format: "%.1f", latest.sleepHours),
                        unit: "h",
                        statusBadge: sleepInRange ? "checkmark.circle.fill" : nil,
                        statusColor: MetricColors().sleep,
                        delta: deltaString(today: latest.sleepHours, avg: avgSleep),
                        accent: MetricColors().sleep
                    )

                    CompactKpiCard(
                        label: "Reading",
                        value: "\(latest.readingPages)",
                        unit: "/\(store.config.readingTarget) pg",
                        progress: min(1.0, Double(latest.readingPages) / Double(max(1, store.config.readingTarget))),
                        statusBadge: readingTargetMet ? "checkmark.circle.fill" : nil,
                        statusColor: MetricColors().reading,
                        delta: deltaString(today: Double(latest.readingPages), avg: avgReading),
                        accent: MetricColors().reading
                    )

                    if let minutes = latest.socialMins {
                        CompactKpiCard(
                            label: "Social Media",
                            value: "\(minutes)",
                            unit: "min",
                            delta: deltaString(today: Double(minutes), avg: avgSocial),
                            accent: MetricColors().social
                        )
                    }

                    if let score = latest.dietScore {
                        CompactKpiCard(
                            label: "Diet Score",
                            value: score > 0 ? "+\(score)" : "\(score)",
                            unit: "",
                            accent: dietColor(score)
                        )
                    }

                    KpiSectionLabel("Execution")
                        .padding(.top, 6)

                    CompactKpiCard(
                        label: "Tasks Completed",
                        value: "\(latest.completedItems)",
                        unit: "/\(latest.totalItems)",
                        progress: latest.totalItems > 0 ? Double(latest.completedItems) / Double(latest.totalItems) : 0,
                        accent: themeManager.colors.accent
                    )

                    KpiSectionLabel("Streaks")
                        .padding(.top, 6)

                    if meditationStreak > 0 {
                        StreakCard(icon: "sparkles", label: "Meditation", count: meditationStreak)
                    }

                    if readingStreak > 0 {
                        StreakCard(icon: "book.fill", label: "Reading Target", count: readingStreak)
                    }

                    if meditationStreak == 0 && readingStreak == 0 {
                        Text("Start a streak — log today.")
                            .font(.system(size: 10))
                            .foregroundColor(themeManager.colors.textMuted)
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity)
                    }

                    if let meditated = latest.meditated {
                        KpiSectionLabel("Quick Check")
                            .padding(.top, 6)

                        CompactKpiCard(
                            label: "Meditated",
                            value: meditated ? "YES" : "NO",
                            unit: "",
                            statusBadge: meditated ? "checkmark.circle.fill" : "xmark.circle.fill",
                            statusColor: meditated ? MetricColors().meditation : themeManager.colors.textMuted,
                            accent: meditated ? MetricColors().meditation : themeManager.colors.textMuted
                        )
                    }
                } else {
                    ForEach(0..<8, id: \.self) { _ in
                        EmptyCompactKpiCard()
                    }
                }

                Spacer().frame(height: 8)
            }
            .padding(.vertical, 4)
        }
    }

    // MARK: - Metric Recompute

    private func recomputeMetrics(entries: [Entry], readingTarget: Int) {
        let calendar = Calendar.current
        let now = Date()
        let snapshot = DashboardLogSnapshot(entries: entries, now: now, calendar: calendar)
        logSnapshot = snapshot

        let baseline: [Entry]
        if let latest = snapshot.latest, let previousDay = calendar.date(byAdding: .day, value: -1, to: latest.date) {
            baseline = StatsTimeline(entries: entries, windowDays: 7, now: previousDay, calendar: calendar).days.compactMap(\.entry)
        } else {
            baseline = []
        }
        let tdiVals = baseline.compactMap { $0.kpis?.tdi }.map(Double.init)
        avgTDI = tdiVals.isEmpty ? 0 : tdiVals.reduce(0, +) / Double(tdiVals.count)

        let effVals = baseline.compactMap { $0.kpis?.efficiency }.map(Double.init)
        avgEfficiency = effVals.isEmpty ? 0 : effVals.reduce(0, +) / Double(effVals.count)

        let focusVals = baseline.compactMap { $0.kpis?.focusRatio }
        avgFocusRatio = focusVals.isEmpty ? 0 : focusVals.reduce(0, +) / Double(focusVals.count)

        let sleepVals = baseline.map { $0.sleepHours }
        avgSleep = sleepVals.isEmpty ? 0 : sleepVals.reduce(0, +) / Double(sleepVals.count)

        let readVals = baseline.map { Double($0.readingPages) }
        avgReading = readVals.isEmpty ? 0 : readVals.reduce(0, +) / Double(readVals.count)

        let socialVals = baseline.compactMap { $0.socialMins.map(Double.init) }
        avgSocial = socialVals.isEmpty ? 0 : socialVals.reduce(0, +) / Double(socialVals.count)

        let today = calendar.startOfDay(for: now)
        meditationStreak = computeStreak(entries: entries, today: today, calendar: calendar) { $0.meditated == true }
        readingStreak = computeStreak(entries: entries, today: today, calendar: calendar) { $0.readingPages >= readingTarget }
    }

    private func deltaString(today: Double, avg: Double) -> String? {
        guard avg > 0 else { return nil }
        let diff = today - avg
        if abs(diff) < 0.01 { return "\u{2014}" }
        let arrow = diff > 0 ? "\u{2191}" : "\u{2193}"
        return "\(arrow) \(String(format: "%.1f", abs(diff)))"
    }

    private var sleepInRange: Bool {
        guard let latest = latestEntry else { return false }
        return latest.sleepHours >= store.config.sleepMin && latest.sleepHours <= store.config.sleepMax
    }

    private var readingTargetMet: Bool {
        guard let latest = latestEntry else { return false }
        return latest.readingPages >= store.config.readingTarget
    }

    private func dietColor(_ score: Int) -> Color {
        if score >= 10 { return Color(red: 0.55, green: 0.80, blue: 0.55) }
        if score >= 0 { return MetricColors().tdi }
        if score >= -5 { return MetricColors().reading }
        return MetricColors().social
    }

    // MARK: - Streaks

    private func computeStreak(entries: [Entry], today: Date, calendar: Calendar, matches: (Entry) -> Bool) -> Int {
        let sorted = entries
            .filter { calendar.startOfDay(for: $0.date) <= today }
            .sorted { $0.date > $1.date }

        guard let todayEntry = sorted.first,
              calendar.startOfDay(for: todayEntry.date) == today,
              matches(todayEntry)
        else { return 0 }

        var count = 1
        var currentDate = today

        for entry in sorted.dropFirst() {
            let entryDay = calendar.startOfDay(for: entry.date)
            let expectedDay = calendar.date(byAdding: .day, value: -1, to: currentDate)!
            if entryDay == expectedDay && matches(entry) {
                count += 1
                currentDate = entryDay
            } else if entryDay < expectedDay {
                break
            }
        }
        return count
    }

    // MARK: - Middle Column (TD List)

    private var middleColumn: some View { // [TDList]
        VStack(alignment: .leading, spacing: 16) {
            ZStack(alignment: .topTrailing) { // [TDList]
                SectionHeader(title: "TD List") // [TDList]
                Button(action: { PopOutWindowManager.shared.toggle() }) { // [TDList]
                    Image(systemName: "arrow.up.backward.and.arrow.down.forward") // [TDList]
                        .font(.system(size: 11)) // [TDList]
                        .foregroundColor(themeManager.colors.textMuted) // [TDList]
                }
                .buttonStyle(.plain) // [TDList]
                .help("Pop out TD List") // [TDList]
                .padding(.trailing, 12) // [TDList]
                .padding(.top, 12) // [TDList]
            }

            checklistContent
        }
    }

    private var checklistContent: some View { // [TDList]
        ScrollView {
            VStack(spacing: 16) {
                ForEach(store.config.tdCategories, id: \.self) { priority in
                    let items = store.checklistItems.filter { $0.priority == priority }
                    SectionBox(title: "\(store.config.tdCategoryTitle(for: priority)) (\(items.count))") {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                                ChecklistItemRow(
                                    item: item,
                                    onToggle: { toggleItem(item) },
                                    onDelete: { deleteItem(item) },
                                    onEdit: nil,
                                    onDurationChange: { store.updateChecklistItemDuration(item, minutes: $0) }
                                )
                                if idx < items.count - 1 {
                                    Divider().overlay(themeManager.colors.borderFaint)
                                }
                            }
                        }
                    }
                    .checklistPriorityDropTarget(
                        priority,
                        store: store,
                        accentColor: themeManager.colors.accent
                    )
                }
            }
        }
    }

    // MARK: - Right Column (Charts)

    private var rightColumn: some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionHeader(title: "Charts")

            ScrollView {
                VStack(spacing: 20) {
                    let entryDate = latestEntry?.dateString
                    ChartBox(title: "Daily KPI Radar", detail: entryDate.map { "\($0) · Scores bounded to 0–100%" }) {
                        if let scores = logSnapshot?.radarScores {
                            RadarChartView(values: scores.map { CGFloat($0.value) },
                                           labels: scores.map { "\($0.label) \(Int($0.value.rounded()))%" })
                                .padding(.horizontal)
                        } else {
                            noChartData
                        }
                    }

                    ChartBox(title: "Task Completion", detail: entryDate) {
                        if let latest = latestEntry {
                            BarChartView(completedItems: latest.completedItems, totalItems: latest.totalItems)
                                .padding(.horizontal)
                        } else {
                            noChartData
                        }
                    }

                    if let counts = logSnapshot?.dietCounts, !counts.isEmpty {
                        ChartBox(title: "Dietary Distribution", detail: logSnapshot?.dietRangeText) {
                            DonutChartView(values: dietSlices(counts))
                                .padding(.horizontal)
                        }
                    }
                }
            }
        }
    }

    private var noChartData: some View {
        Text("No Daily Log data")
            .font(.system(size: 11))
            .foregroundColor(themeManager.colors.textMuted)
            .frame(maxWidth: .infinity, minHeight: 100)
    }

    // MARK: - Checklist Actions // [TDList]

    private func toggleItem(_ item: ChecklistItem) { // [TDList]
        store.toggleChecklistItem(item) // [TDList]
    }

    private func deleteItem(_ item: ChecklistItem) { // [TDList]
        store.deleteChecklistItem(item) // [TDList]
    }

    private func dietSlices(_ counts: [DietCategory: Int]) -> [DonutChartView.Slice] {
        let colors = themeManager.colors
        return DietCategory.allCases.compactMap { category in
            guard let count = counts[category] else { return nil }
            let color: Color
            switch category {
            case .healthy: color = colors.accent
            case .fancy: color = MetricColors().reading
            case .standard: color = colors.textSecondary
            case .junk: color = MetricColors().social
            case .skipped: color = colors.textMuted
            }
            return DonutChartView.Slice(category: category, count: count, color: color)
        }
    }
}

struct DashboardLogSnapshot {
    let latest: Entry?
    let dietCounts: [DietCategory: Int]
    let dietRangeText: String

    init(entries: [Entry], now: Date, calendar: Calendar) {
        let week = StatsTimeline(entries: entries, windowDays: 7, now: now, calendar: calendar)
        latest = entries.lazy.filter { $0.date < week.window.end }.max { $0.date < $1.date }
        var counts: [DietCategory: Int] = [:]
        for day in week.days {
            for entry in day.logs {
                for case let meal? in [entry.breakfast, entry.lunch, entry.dinner] {
                    counts[meal, default: 0] += 1
                }
            }
        }
        dietCounts = counts
        let format = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).month(.abbreviated).day()
        dietRangeText = "\(week.window.start.formatted(format)) – \(now.formatted(format)) · Logged meals"
    }

    var radarScores: [(label: String, value: Double)]? {
        guard let kpis = latest?.kpis else { return nil }
        return [
            ("Task execution", kpis.taskExecution),
            ("Reading score", Double(kpis.readingScore)),
            ("Sleep metric", kpis.sleepMetric)
        ].map { ($0.0, min(100, max(0, $0.1))) }
    }
}

// MARK: - Compact KPI Card

struct CompactKpiCard: View {
    @EnvironmentObject var themeManager: ThemeManager
    let label: String
    let value: String
    let unit: String
    var progress: Double? = nil
    var statusBadge: String? = nil
    var statusColor: Color = .green
    var delta: String? = nil
    var accent: Color = .white

    var body: some View {
        let c = themeManager.colors

        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(c.textMuted)
                .textCase(.uppercase)
                .tracking(0.8)

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundColor(accent)

                if !unit.isEmpty {
                    Text(unit)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(c.textMuted)
                }

                Spacer()

                if let badge = statusBadge {
                    Image(systemName: badge)
                        .font(.system(size: 12))
                        .foregroundColor(statusColor)
                }

                if let delta = delta {
                    let isUp = delta.contains("\u{2191}")
                    let isNeutral = delta == "\u{2014}"
                    Text(delta)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(isNeutral ? c.textMuted : (isUp ? Color(red: 0.55, green: 0.80, blue: 0.55) : MetricColors().social))
                }
            }

            if let progress = progress {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(c.borderFaint)
                            .frame(height: 3)
                        RoundedRectangle(cornerRadius: 2)
                            .fill(accent)
                            .frame(width: max(3, geo.size.width * progress), height: 3)
                    }
                }
                .frame(height: 3)
                .padding(.top, 2)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(c.surface)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(c.border, lineWidth: 1)
        }
    }
}

// MARK: - Empty Compact KPI Card

struct EmptyCompactKpiCard: View {
    @EnvironmentObject var themeManager: ThemeManager

    var body: some View {
        let c = themeManager.colors
        VStack(alignment: .leading, spacing: 4) {
            Text("No Data")
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(c.textMuted)
                .textCase(.uppercase)
                .tracking(0.8)

            Text("--")
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(c.textMuted)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(c.surface)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(c.border, lineWidth: 1)
        }
    }
}

// MARK: - Streak Card

struct StreakCard: View {
    @EnvironmentObject var themeManager: ThemeManager
    let icon: String
    let label: String
    let count: Int

    var body: some View {
        let c = themeManager.colors

        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 14))
                .foregroundColor(c.accent)

            Text("\(count)")
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(c.textPrimary)

            Text(label.lowercased())
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(c.textSecondary)

            Spacer()

            Text(count == 1 ? "day" : "days")
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(c.textMuted)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(c.surface)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(c.border, lineWidth: 1)
        }
    }
}

// MARK: - KPI Section Label

struct KpiSectionLabel: View {
    @EnvironmentObject var themeManager: ThemeManager
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .foregroundColor(themeManager.colors.textMuted)
            .textCase(.uppercase)
            .tracking(1.5)
            .padding(.leading, 4)
    }
}

// MARK: - Chart Box

private struct ChartBox<Content: View>: View {
    @EnvironmentObject var themeManager: ThemeManager
    let title: String
    let detail: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(themeManager.colors.textSecondary)
                    .textCase(.uppercase)
                    .tracking(1.5)
                if let detail {
                    Text(detail)
                        .font(.system(size: 10))
                        .foregroundColor(themeManager.colors.textMuted)
                }
            }
            .padding(.horizontal)

            content
        }
        .padding(.vertical, 16)
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(themeManager.colors.surface)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(themeManager.colors.border, lineWidth: 1)
        }
    }
}




