import AppKit
import SwiftUI

struct LocalPlannerEventCard: View {
    static let coordinateSpaceName = "plannerTimeline"

    @EnvironmentObject private var themeManager: ThemeManager
    let event: PlannerEvent
    let tint: Color
    let isCompleted: Bool
    let startMinute: Double
    let endMinute: Double
    let allowsMouseEdit: Bool
    let pointsPerQuarterHour: CGFloat
    let onEdit: () -> Void
    let onCommit: (PlannerEvent) -> Void
    @GestureState private var activeEdit: ActiveEdit?

    private struct ActiveEdit {
        let kind: PlannerEventMouseEdit
        let quarterHours: Int
    }

    var body: some View {
        let shown = activeEdit.map { $0.kind.applying(to: event, quarterHours: $0.quarterHours) } ?? event
        let sourceStart = event.remoteEvent?.start
        let sourceEnd = event.remoteEvent?.end
        let displayStart = shown.remoteEvent.map { remote in
            startMinute + remote.start.timeIntervalSince(sourceStart ?? remote.start) / 60
        } ?? Double(shown.startMinute)
        let displayEnd = shown.remoteEvent.map { remote in
            endMinute + remote.end.timeIntervalSince(sourceEnd ?? remote.end) / 60
        } ?? Double(shown.endMinute)
        let height = max(18, CGFloat(displayEnd - displayStart) / 15 * pointsPerQuarterHour - 2)
        let gripHeight: CGFloat = shown.durationMinutes <= 15 ? 3 : 4
        let centerDelta = (displayStart + displayEnd - startMinute - endMinute) / 2

        VStack(spacing: 0) {
            if allowsMouseEdit { resizeHandle(.resizeStart, height: gripHeight) }
            Button(action: onEdit) {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 3) {
                        if isCompleted {
                            Image(systemName: "checkmark")
                                .font(.system(size: 8, weight: .semibold))
                        }
                        Text(shown.title)
                            .font(.system(size: 10, weight: .semibold))
                            .strikethrough(isCompleted)
                            .lineLimit(1)
                    }
                    if displayEnd - displayStart > 15 {
                        Text("\(time(displayStart))–\(time(displayEnd))")
                            .font(.system(size: 8, design: .monospaced))
                            .lineLimit(1)
                    }
                }
                .foregroundColor(themeManager.colors.textPrimary)
                .padding(.horizontal, 5)
                .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
                .contentShape(Rectangle())
            }
            .frame(height: height - (allowsMouseEdit ? 2 * gripHeight : 0))
            .buttonStyle(.plain)
            .highPriorityGesture(mouseEdit(.move), including: allowsMouseEdit ? .all : .none)
            .onHover { inside in
                if inside && allowsMouseEdit { NSCursor.openHand.set() } else { NSCursor.arrow.set() }
            }
            .help("\(shown.title) · \(time(displayStart))–\(time(displayEnd))\(isCompleted ? " · Completed" : "")")
            if allowsMouseEdit { resizeHandle(.resizeEnd, height: gripHeight) }
        }
        .frame(height: height)
        .background(tint.opacity(0.22))
        .overlay(RoundedRectangle(cornerRadius: 5).stroke(tint.opacity(0.7), lineWidth: activeEdit == nil ? 1 : 2)
            .allowsHitTesting(false))
        .clipShape(RoundedRectangle(cornerRadius: 5))
        // The parent retains the original lane and center until release. Offset the live
        // preview around that center, so top resizing keeps the bottom edge anchored.
        .offset(y: CGFloat(centerDelta) / 15 * pointsPerQuarterHour)
        .onDisappear { NSCursor.arrow.set() }
    }

    private func resizeHandle(_ kind: PlannerEventMouseEdit, height: CGFloat) -> some View {
        Rectangle()
            .fill(tint.opacity(0.8))
            .frame(width: 16, height: 1)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .contentShape(Rectangle())
            .gesture(mouseEdit(kind))
            .onHover { inside in
                if inside { NSCursor.resizeUpDown.set() } else { NSCursor.arrow.set() }
            }
            .help(kind == .resizeStart ? "Drag to adjust start in 15-minute steps" : "Drag to adjust end in 15-minute steps")
    }

    private func mouseEdit(_ kind: PlannerEventMouseEdit) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named(Self.coordinateSpaceName))
            .updating($activeEdit) { value, state, _ in
                state = ActiveEdit(kind: kind, quarterHours: steps(for: value.translation.height))
            }
            .onEnded { value in
                let updated = kind.applying(to: event, quarterHours: steps(for: value.translation.height))
                if updated != event { onCommit(updated) }
            }
    }

    private func steps(for translation: CGFloat) -> Int {
        PlannerEventMouseEdit.quarterHours(forTranslation: Double(translation), pointsPerQuarterHour: Double(pointsPerQuarterHour))
    }

    private func time(_ minute: Double) -> String {
        let seconds = Int((minute * 60).rounded())
        return String(format: "%02d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
    }
}
