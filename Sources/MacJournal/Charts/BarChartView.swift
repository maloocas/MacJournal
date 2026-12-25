import SwiftUI
import Charts

// MARK: - Bar Chart (Completed vs Total)

struct BarChartView: View {
    @EnvironmentObject var themeManager: ThemeManager
    let completedItems: Int
    let totalItems: Int

    struct BarItem: Identifiable {
        var id: String { type }
        let category: String
        let type: String
        let value: Int
    }

    var bars: [BarItem] {
        [
            BarItem(category: "Tasks", type: "Completed", value: completedItems),
            BarItem(category: "Tasks", type: "Total", value: totalItems),
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(completedItems) completed · \(totalItems) total")
                .font(.system(size: 11))
                .foregroundColor(themeManager.colors.textPrimary)
            Chart(bars) { item in
                BarMark(
                    x: .value("Category", item.category),
                    y: .value("Count", item.value)
                )
                .foregroundStyle(by: .value("Type", item.type))
                .position(by: .value("Type", item.type))
            }
            .chartForegroundStyleScale([
                "Completed": themeManager.colors.accent,
                "Total": themeManager.colors.textSecondary
            ])
            .chartLegend(position: .bottom, spacing: 8)
            .chartYScale(range: .plotDimension(padding: 8))
            .chartXAxis { AxisMarks { AxisValueLabel().foregroundStyle(themeManager.colors.textSecondary) } }
            .frame(height: 120)
            .drawingGroup()
        }
    }
}
