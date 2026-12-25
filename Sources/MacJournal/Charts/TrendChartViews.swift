import SwiftUI
import Charts

// MARK: - Glass Line Chart (Reusable, per-chart color)

struct GlassLineChart: View {
    @EnvironmentObject var themeManager: ThemeManager
    let data: [TrendPoint]
    let title: String
    let subtitle: String
    let lineColor: Color
    let yAxisDomain: ClosedRange<Double>?
    let xByRound: Bool
    let dateAxis: DailyTrendAxis?

    init(
        data: [TrendPoint],
        title: String,
        subtitle: String = "",
        lineColor: Color,
        yAxisDomain: ClosedRange<Double>? = nil,
        xByRound: Bool = false,
        dateAxis: DailyTrendAxis? = nil
    ) {
        self.data = data
        self.title = title
        self.subtitle = subtitle
        self.lineColor = lineColor
        self.yAxisDomain = yAxisDomain
        self.xByRound = xByRound
        self.dateAxis = dateAxis
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Header
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(themeManager.colors.textPrimary)
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 10, weight: .regular))
                            .foregroundColor(themeManager.colors.textMuted)
                    }
                }
                Spacer()
                if let dateAxis {
                    let badge = dateAxis.badgeValue(in: data)
                    Text(badge.map(formattedValue) ?? "—")
                        .accessibilityLabel(badge.map { "\(dateAxis.badgeLabel): \(formattedValue($0))" } ?? "No saved value")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(badge == nil ? themeManager.colors.textMuted : lineColor)
                } else if let latest = data.last {
                    Text(formattedValue(latest.value))
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(lineColor)
                }
            }
            .padding(.horizontal, 4)

            // Chart
            Group {
                if xByRound {
                    roundChart
                } else if let dateAxis {
                    dailyChart(axis: dateAxis)
                } else {
                    dateChart
                }
            }
            .chartYAxis {
                AxisMarks {
                    AxisGridLine().foregroundStyle(themeManager.colors.chartGrid)
                    AxisValueLabel()
                        .font(.system(size: 9))
                        .foregroundStyle(themeManager.colors.textMuted)
                }
            }
            .modifier(TrendYScale(domain: resolvedYDomain))
            .chartPlotStyle {
                $0.background(.clear)
            }
            .frame(height: 150)
            .drawingGroup()
            .overlay {
                if dateAxis != nil, data.isEmpty {
                    Text("No logged values in this window")
                        .font(.system(size: 11))
                        .foregroundColor(themeManager.colors.textMuted)
                }
            }
        }
        .padding(18)
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(themeManager.colors.surface)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(themeManager.colors.border, lineWidth: 1)
        }
    }

    private var resolvedYDomain: ClosedRange<Double>? {
        if let yAxisDomain { return yAxisDomain }
        if !xByRound, data.allSatisfy({ $0.value == 0 }) { return 0...1 }
        return nil
    }

    // MARK: - Chart Branches

    private var roundChart: some View {
        Chart(Array(data.enumerated()), id: \.offset) { index, point in
            marks(x: .value("Round", index + 1), value: point.value)
        }
        .chartXScale(domain: 1...max(1, data.count))
        .chartXAxis {
            AxisMarks(values: .stride(by: Double(max(1, data.count / 5)))) { value in
                AxisGridLine()
                    .foregroundStyle(themeManager.colors.chartGrid)
                AxisValueLabel {
                    if let round = value.as(Double.self) {
                        Text("\(Int(round))")
                            .font(.system(size: 9))
                            .foregroundStyle(themeManager.colors.textMuted)
                    }
                }
            }
        }
    }

    private func dailyChart(axis: DailyTrendAxis) -> some View {
        Chart(data) { point in
            marks(x: .value("Position", point.position), value: point.value, segment: point.segment)
        }
        .chartXScale(domain: axis.domain, range: .plotDimension(padding: 18))
        .chartXAxis {
            AxisMarks(values: axis.ticks) { value in
                AxisGridLine().foregroundStyle(themeManager.colors.chartGrid)
                AxisValueLabel(anchor: .top) {
                    if let index = value.as(Int.self), axis.dates.indices.contains(index) {
                        Text(axis.dates[index].formatted(axis.format))
                            .font(.system(size: 9))
                            .foregroundColor(themeManager.colors.textMuted)
                            .fixedSize()
                    }
                }
            }
        }
    }

    private var dateChart: some View {
        Chart(data) { point in
            marks(x: .value("Date", point.date), value: point.value)
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: .day, count: max(1, data.count / 5))) {
                AxisGridLine().foregroundStyle(themeManager.colors.chartGrid)
                AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                    .font(.system(size: 9))
                    .foregroundStyle(themeManager.colors.textMuted)
            }
        }
    }

    @ChartContentBuilder
    private func marks<V: Plottable>(x: PlottableValue<V>, value: Double, segment: Int = 0) -> some ChartContent {
        let y = PlottableValue.value("Value", value)
        let series = PlottableValue.value("Logged run", segment)

        LineMark(x: x, y: y, series: series)
            .foregroundStyle(lineColor)
            .lineStyle(StrokeStyle(lineWidth: 2))
            .interpolationMethod(.linear)

        AreaMark(x: x, y: y, series: series)
            .foregroundStyle(
                LinearGradient(
                    gradient: Gradient(colors: [
                        lineColor.opacity(0.18),
                        lineColor.opacity(0.04),
                        Color.clear
                    ]),
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .interpolationMethod(.linear)

        PointMark(x: x, y: y)
            .foregroundStyle(lineColor)
            .symbolSize(dateAxis != nil ? 16 : data.count > 30 ? 0 : 4)
    }

    private func formattedValue(_ v: Double) -> String {
        if v == floor(v) { return String(format: "%.0f", v) }
        return String(format: "%.1f", v)
    }
}

struct DailyTrendAxis {
    let dates: [Date]
    let ticks: [Int]
    let format: Date.FormatStyle
    let rangeText: String
    let spacing: StatsSpacing

    var domain: ClosedRange<Double> { -0.5...max(0.5, Double(dates.count) - 0.5) }
    var badgeLabel: String { spacing == .logs ? "Latest log" : "Today" }

    func badgeValue(in points: [TrendPoint]) -> Double? {
        guard let point = points.last, point.date == dates.last else { return nil }
        if spacing == .logs && point.position != Double(dates.count - 1) { return nil }
        return point.value
    }

    init(timeline: StatsTimeline, calendar: Calendar) {
        spacing = timeline.spacing
        let days = timeline.days
        let count = days.reduce(0) { $0 + $1.logs.count }
        let dayCount = days.reduce(0) { $0 + ($1.logs.isEmpty ? 0 : 1) }
        if timeline.spacing == .logs {
            dates = days.flatMap { day in repeatElement(day.date, count: day.savedLogSlots) }
        } else {
            dates = days.map(\.date)
        }
        let last = dates.count - 1
        let intervals = min(4, max(1, last))
        ticks = last < 1 ? Array(dates.indices) : (0...intervals).map { $0 * last / intervals }
        let format = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).month(.abbreviated).day()
        self.format = format
        let firstDate = timeline.window.start.formatted(format)
        let range = days.count == 1 ? firstDate : "\(firstDate) – \(days.last!.date.formatted(format))"
        rangeText = "\(range) · \(count) \(count == 1 ? "log" : "logs") on \(dayCount) of \(days.count) days"
    }
}

// MARK: - Data Model

struct TrendPoint: Identifiable {
    var id: Double { position }
    let date: Date
    let value: Double
    let segment: Int
    let position: Double

    init(date: Date, value: Double, segment: Int = 0, position: Double? = nil) {
        self.date = date
        self.value = value
        self.segment = segment
        self.position = position ?? date.timeIntervalSince1970
    }

    init(date: Date, value: Int) {
        self.init(date: date, value: Double(value))
    }
}

// MARK: - Metric Color Palette

struct MetricColors {
    let efficiency  = Color(red: 0.55, green: 0.75, blue: 0.55)  // sage green
    let tdi         = Color(red: 0.45, green: 0.70, blue: 0.50)  // deeper sage
    let reading     = Color(red: 0.95, green: 0.72, blue: 0.42)  // warm amber
    let sleep       = Color(red: 0.60, green: 0.50, blue: 0.85)  // soft purple
    let social      = Color(red: 0.92, green: 0.45, blue: 0.42)  // coral red
    let meditation  = Color(red: 0.42, green: 0.78, blue: 0.82)  // teal
    let tasks       = Color(red: 0.55, green: 0.75, blue: 0.55)  // sage (matches efficiency)
}

private struct TrendYScale: ViewModifier {
    let domain: ClosedRange<Double>?

    func body(content: Content) -> some View {
        let range = PlotDimensionScaleRange.plotDimension(padding: 8)
        if let domain {
            content.chartYScale(domain: domain, range: range)
        } else {
            content.chartYScale(range: range)
        }
    }
}
