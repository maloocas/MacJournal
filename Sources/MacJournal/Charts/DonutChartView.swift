import SwiftUI

struct DonutChartView: View {
    @EnvironmentObject var themeManager: ThemeManager

    struct Slice: Identifiable {
        var id: DietCategory { category }
        let category: DietCategory
        let count: Int
        let color: Color
    }

    let values: [Slice]

    var body: some View {
        VStack(spacing: 10) {
            Canvas { context, size in
                let total = values.reduce(0) { $0 + $1.count }
                let outer = min(size.width, size.height) / 2 - 1
                guard total > 0, outer > 0 else { return }
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let inner = outer * 0.55

                if let slice = values.first, values.count == 1 {
                    var path = Path()
                    for r in [outer, inner] {
                        path.addEllipse(in: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r))
                    }
                    context.fill(path, with: .color(slice.color), style: FillStyle(eoFill: true))
                } else {
                    var angle = -Double.pi / 2
                    for slice in values {
                        let end = angle + 2 * .pi * Double(slice.count) / Double(total)
                        var path = Path()
                        path.addArc(center: center, radius: outer, startAngle: .radians(angle), endAngle: .radians(end), clockwise: false)
                        path.addLine(to: CGPoint(x: center.x + inner * cos(end), y: center.y + inner * sin(end)))
                        path.addArc(center: center, radius: inner, startAngle: .radians(end), endAngle: .radians(angle), clockwise: true)
                        path.closeSubpath()
                        context.fill(path, with: .color(slice.color))
                        angle = end
                    }
                }
            }
            .frame(height: 105)
            .accessibilityHidden(true)

            VStack(spacing: 4) {
                ForEach(values) { slice in
                    HStack(spacing: 6) {
                        Circle().fill(slice.color).frame(width: 8, height: 8)
                        Text(slice.category.rawValue)
                        Spacer()
                        Text("\(slice.count)").monospacedDigit()
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .font(.system(size: 10))
            .foregroundColor(themeManager.colors.textPrimary)
        }
    }
}
