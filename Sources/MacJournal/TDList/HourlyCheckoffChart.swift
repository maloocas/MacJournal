import SwiftUI
import Charts

// MARK: - Hourly Checkoff Distribution Chart

struct HourlyCheckoffCounts {
    let byHour: [Int]
    let total: Int

    init(events: [TDCheckoffEvent], window: DateInterval, calendar: Calendar, vacationDays: Set<VacationDay> = []) {
        var counts = [Int](repeating: 0, count: 24)
        var total = 0
        for event in events where event.action == .checked && event.timestamp >= window.start && event.timestamp < window.end {
            if !vacationDays.isEmpty && vacationDays.contains(VacationDay(event.timestamp, calendar: calendar)) { continue }
            counts[calendar.component(.hour, from: event.timestamp)] += 1
            total += 1
        }
        byHour = counts
        self.total = total
    }
}

struct HourlyCheckoffChart: View {
    @EnvironmentObject var themeManager: ThemeManager
    let counts: HourlyCheckoffCounts

    private let hourLabels = ["12a","1a","2a","3a","4a","5a","6a","7a","8a","9a","10a","11a",
                               "12p","1p","2p","3p","4p","5p","6p","7p","8p","9p","10p","11p"]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Title + total
            HStack {
                Text("TD List Check-Off Events by Hour")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(themeManager.colors.textPrimary)
                    .textCase(.uppercase)
                    .tracking(1.2)

                Spacer()

                Text("\(counts.total) events")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(themeManager.colors.textMuted)
            }
            .padding(.horizontal)

            if counts.total == 0 {
                // Empty state
                VStack(spacing: 8) {
                    Image(systemName: "chart.bar.xaxis.ascending")
                        .font(.system(size: 24))
                        .foregroundColor(themeManager.colors.textMuted)
                    Text("No TD List check-offs in this window.")
                        .font(.system(size: 11))
                        .foregroundColor(themeManager.colors.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 150)
            } else {
                Chart(counts.byHour.indices, id: \.self) { hour in
                    BarMark(
                        x: .value("Hour", hour),
                        y: .value("Count", counts.byHour[hour]),
                        width: .fixed(8)
                    )
                    .foregroundStyle(
                        hour >= 6 && hour < 18
                            ? themeManager.colors.accent
                            : themeManager.colors.accent.opacity(0.55)
                    )
                    .cornerRadius(2)
                }
                .chartXScale(domain: -0.5...23.5, range: .plotDimension(padding: 6))
                .chartYScale(range: .plotDimension(padding: 8))
                .chartXAxis {
                    AxisMarks(values: Array(stride(from: 0, to: 24, by: 3))) { value in
                        AxisGridLine().foregroundStyle(themeManager.colors.chartGrid)
                        AxisValueLabel(anchor: .top, collisionResolution: .disabled) {
                            if let hour = value.as(Int.self) {
                                Text(hourLabels[hour])
                                    .font(.system(size: 9))
                                    .foregroundStyle(themeManager.colors.textSecondary)
                                    .fixedSize()
                            }
                        }
                    }
                }
                .chartYAxis {
                    AxisMarks {
                        AxisGridLine().foregroundStyle(themeManager.colors.chartGrid)
                        AxisValueLabel()
                            .font(.system(size: 9))
                            .foregroundStyle(themeManager.colors.textSecondary)
                    }
                }
                .chartPlotStyle { $0.background(.clear) }
                .frame(height: 150)
                .drawingGroup()
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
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
}
