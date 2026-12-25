import SwiftUI

// MARK: - Stats Tab (Glass Charts with KPI Summary)

struct StatsView: View {
    @EnvironmentObject var store: DataStore
    @EnvironmentObject var themeManager: ThemeManager
    @State private var showCharts = false

    private let colors = MetricColors()

    @AppStorage("statsSpacing") private var spacing: StatsSpacing = .logs
    @State private var recentEntries: [Entry] = []
    @State private var calendarDays: [StatsTimeline.Day] = []
    @State private var chartData: [ChartDataItem] = []
    @State private var dateAxis: DailyTrendAxis?
    @State private var hourlyCheckoffs: HourlyCheckoffCounts? // [TDList]

    struct ChartDataItem: Identifiable {
        let id: String
        let data: [TrendPoint]
        let title: String
        let subtitle: String
        let lineColor: Color
        let yAxisDomain: ClosedRange<Double>?
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                SectionHeader(title: "Temporal Trends")

                if !recentEntries.isEmpty {
                    kpiSummaryRow
                        .padding(.horizontal)
                        .opacity(showCharts ? 1 : 0)
                }

                chartGrid
                    .padding(.horizontal)
                    .opacity(showCharts ? 1 : 0)
            }
            .padding(.vertical, 16)
            .onAppear {
                withAnimation(.easeIn(duration: 0.3)) {
                    showCharts = true
                }
            }
        }
        .background(themeManager.colors.background)
        .onReceive(store.$entries.combineLatest(store.$config, store.$tdCheckoffEvents, store.$vacationDays)) { entries, config, events, vacations in // [TDList]
            refreshChartData(entries: entries, config: config, events: events, vacationDays: vacations)
        }
        .onLocalDayRefresh { refresh() }
        .onChange(of: spacing) { _ in refresh() }
    }

    private func refresh() {
        refreshChartData(entries: store.entries, config: store.config, events: store.tdCheckoffEvents, vacationDays: store.vacationDays) // [TDList]
    }

    private func refreshChartData(entries: [Entry], config: AppConfig, events: [TDCheckoffEvent], vacationDays: Set<VacationDay>) {
        let calendar = Calendar.current
        let now = Date()
        let timeline = StatsTimeline(entries: entries, windowDays: config.statsWindowDays, now: now, calendar: calendar,
                                     spacing: spacing, vacationDays: vacationDays)
        recentEntries = timeline.days.flatMap(\.logs)
        calendarDays = timeline.days
        dateAxis = DailyTrendAxis(timeline: timeline, calendar: calendar)
        let tdi = timeline.points { $0.kpis.map { Double($0.tdi) } }
        let tdiDomain = tdi.reduce(0.0...100.0) { domain, point in
            min(domain.lowerBound, point.value)...max(domain.upperBound, point.value)
        }

        chartData = [
            ChartDataItem(id: "efficiency", data: timeline.points { $0.kpis.map { Double($0.efficiency) } }, title: "Overall Efficiency", subtitle: "Daily score, 0–100", lineColor: colors.efficiency, yAxisDomain: 0...100),
            ChartDataItem(id: "tdi", data: tdi, title: "Tasks Done Index", subtitle: "Completed ÷ total tasks (%)", lineColor: colors.tdi, yAxisDomain: tdiDomain),
            ChartDataItem(id: "reading", data: timeline.points { Double($0.readingPages) }, title: "Reading Volume", subtitle: "Pages per day", lineColor: colors.reading, yAxisDomain: nil),
            ChartDataItem(id: "sleep", data: timeline.points(\.sleepHours), title: "Sleep Duration", subtitle: "Hours per night", lineColor: colors.sleep, yAxisDomain: nil),
            ChartDataItem(id: "tasks", data: timeline.points { Double($0.completedItems) }, title: "Tasks Completed", subtitle: "Total done per day", lineColor: colors.tasks, yAxisDomain: nil),
        ]

        hourlyCheckoffs = config.tdCheckoffTracking // [TDList]
            ? HourlyCheckoffCounts(events: events, window: timeline.window, calendar: calendar, vacationDays: vacationDays) : nil // [TDList]
    }

    // MARK: - KPI Summary Row

    private var kpiSummaryRow: some View {
        let entries = recentEntries
        let avgEff = entries.compactMap { $0.kpis.map { Double($0.efficiency) } }
        let avgTDI = entries.compactMap { $0.kpis.map { Double($0.tdi) } }
        let totalRead = entries.reduce(0) { $0 + $1.readingPages }
        let avgSleep = average(entries.map { $0.sleepHours })

        return HStack(spacing: 14) {
            KpiStatCard(label: "Avg Efficiency", value: avgEff.isEmpty ? "—" : String(format: "%.0f", average(avgEff)), unit: "%", color: colors.efficiency)
            KpiStatCard(label: "Avg TDI", value: avgTDI.isEmpty ? "—" : String(format: "%.1f", average(avgTDI)), unit: "%", color: colors.tdi)
            KpiStatCard(label: "Total Reading", value: "\(totalRead)", unit: "pg", color: colors.reading)
            KpiStatCard(label: "Avg Sleep", value: String(format: "%.1f", avgSleep), unit: "hrs", color: colors.sleep)
        }
    }

    // MARK: - Chart Grid (2 columns)

    private var chartGrid: some View {
        VStack(alignment: .leading, spacing: 18) {
            if let dateAxis {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(dateAxis.rangeText)
                        Spacer()
                        Picker("Spacing", selection: $spacing) {
                            Text("Saved logs").tag(StatsSpacing.logs)
                            Text("Calendar days").tag(StatsSpacing.calendar)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 240)
                    }
                    Text(spacing == .logs
                         ? "Saved logs are evenly spaced. Vacation days leave a gap."
                         : "Vacation days and days without a saved log are gaps. Badges show today’s last log.")
                        .foregroundColor(themeManager.colors.textSecondary)
                    DisclosureGroup("Review dates") {
                        LazyVStack(alignment: .leading, spacing: 6) {
                            ForEach(calendarDays.reversed(), id: \.date) { day in
                                HStack(alignment: .top) {
                                    Text(day.date.formatted(dateAxis.format))
                                        .frame(width: 60, alignment: .leading)
                                    if day.isVacation {
                                        Label("Vacation", systemImage: "sun.max").foregroundColor(themeManager.colors.accent)
                                    } else if day.logs.isEmpty {
                                        Text("No saved log").foregroundColor(themeManager.colors.textMuted)
                                    } else {
                                        VStack(alignment: .leading, spacing: 4) {
                                            ForEach(day.logs) { log in
                                                Text("\(log.date.formatted(date: .omitted, time: .shortened)) · \(log.sleepHours, specifier: "%.1f") h sleep · \(log.readingPages) pages · \(log.completedItems)/\(log.totalItems) tasks")
                                            }
                                        }
                                    }
                                }
                            }
                            Text("To correct a date, open Daily Log → Recent Entries → Move date.")
                                .foregroundColor(themeManager.colors.textSecondary)
                        }
                        .padding(.top, 6)
                    }
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(themeManager.colors.textPrimary)
                .padding(.horizontal, 4)
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 18) {
                ForEach(chartData) { item in
                    GlassLineChart(data: item.data, title: item.title, subtitle: item.subtitle, lineColor: item.lineColor,
                                   yAxisDomain: item.yAxisDomain, dateAxis: dateAxis)
                }

                if let hourlyCheckoffs { // [TDList]
                    HourlyCheckoffChart(counts: hourlyCheckoffs) // [TDList]
                }
            }
        }
    }

    // MARK: - Helpers

    private func average(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        return values.reduce(0, +) / Double(values.count)
    }
}

enum StatsSpacing: String {
    case logs, calendar
}

struct StatsTimeline {
    struct Day {
        let date: Date
        let logs: [Entry]
        let isVacation: Bool
        var entry: Entry? { logs.last }
        var savedLogSlots: Int { isVacation ? 1 : logs.count }
    }

    let days: [Day]
    let window: DateInterval
    let spacing: StatsSpacing

    init(entries: [Entry], windowDays: Int, now: Date, calendar: Calendar, spacing: StatsSpacing = .calendar,
         vacationDays: Set<VacationDay> = []) {
        let today = calendar.startOfDay(for: now)
        let start = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1 - max(1, windowDays), to: today)!)
        var entriesByDay: [Date: [Entry]] = [:]
        for entry in entries where entry.date >= start {
            let day = calendar.startOfDay(for: entry.date)
            guard day <= today else { continue }
            entriesByDay[day, default: []].append(entry)
        }

        var days: [Day] = []
        var day = start
        while day <= today {
            let isVacation = !vacationDays.isEmpty && vacationDays.contains(VacationDay(day, calendar: calendar))
            let logs = isVacation ? [] : (entriesByDay[day]?.sorted { $0.date < $1.date } ?? [])
            days.append(Day(date: day, logs: logs, isVacation: isVacation))
            day = calendar.dateInterval(of: .day, for: day)!.end
        }
        self.days = days
        self.spacing = spacing
        window = DateInterval(start: start, end: day)
    }

    func points(_ value: (Entry) -> Double?) -> [TrendPoint] {
        var points: [TrendPoint] = []
        var segment = 0
        var logIndex = 0
        for (dayIndex, day) in days.enumerated() {
            if day.isVacation || (spacing == .calendar && day.logs.isEmpty) { segment += 1 }
            for (index, entry) in day.logs.enumerated() {
                // Spread same-day observations within their own calendar slot, never onto another date.
                let x = spacing == .logs ? Double(logIndex + index)
                    : Double(dayIndex) + (Double(index) + 0.5) / Double(day.logs.count) - 0.5
                guard let measurement = value(entry) else {
                    segment += 1
                    continue
                }
                points.append(TrendPoint(date: day.date, value: measurement, segment: segment, position: x))
            }
            logIndex += day.savedLogSlots
        }
        return points
    }
}

// MARK: - KPI Stat Card (glass, compact)

struct KpiStatCard: View {
    @EnvironmentObject var themeManager: ThemeManager
    let label: String
    let value: String
    let unit: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(themeManager.colors.textMuted)
                .textCase(.uppercase)
                .tracking(0.8)

            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundColor(color)
                if !unit.isEmpty {
                    Text(unit)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(themeManager.colors.textMuted)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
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
