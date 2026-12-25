import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct DayPlannerView: View {
    @EnvironmentObject private var store: DataStore
    @EnvironmentObject private var themeManager: ThemeManager
    @EnvironmentObject private var googleCalendar: GoogleCalendarController

    @Binding var daySelection: PlannerDaySelection
    @State private var editingEvent: PlannerEvent?
    @State private var showingNewEvent = false
    @State private var targetedMinute: Int?
    @State private var viewingGoogleEvent: GoogleCalendarEvent?
    @State private var showingGoogleSettings = false

    private let hourHeight: CGFloat = 80
    private var slotHeight: CGFloat { hourHeight / 4 }
    private var timelineHeight: CGFloat { hourHeight * 24 }
    private var allDayLocalEvents: [PlannerEvent] {
        store.plannerEvents.filter { event in
            guard let remote = event.remoteEvent, remote.isAllDay,
                  let nextDay = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: daySelection.selectedDate)) else { return false }
            return remote.end > Calendar.current.startOfDay(for: daySelection.selectedDate)
                && remote.start < nextDay
        }
    }

    var body: some View {
        let googleEvents = googleCalendar.events(on: daySelection.selectedDate)
        VStack(spacing: 0) {
            header
            googleCalendarStatus(eventCount: googleEvents.count)
            allDayGoogleEvents(googleEvents)
            timeline(googleEvents: googleEvents)
        }
        .padding(10)
        .background(themeManager.colors.surface)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(themeManager.colors.border, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .onLocalDayRefresh(perform: refreshDay)
        .task(id: daySelection.selectedDate) {
            await googleCalendar.synchronize(on: daySelection.selectedDate)
        }
        .sheet(item: $editingEvent) { event in
            PlannerEventEditor(event: event, isNew: false, onSave: { title, minute, duration in
                guard let current = store.plannerEvents.first(where: { $0.id == event.id }) else { return }
                store.updatePlannerEvent(
                    id: event.id, title: title == event.title ? current.title : title,
                    startMinute: minute == event.startMinute ? current.startMinute : minute,
                    durationMinutes: duration == event.durationMinutes ? current.durationMinutes : duration
                )
            }, onDelete: { store.deletePlannerEvent(id: event.id) })
                .environmentObject(themeManager)
        }
        .sheet(isPresented: $showingNewEvent) {
            PlannerEventEditor(event: nil, initialMinute: targetedMinute ?? 9 * 60, isNew: true, onSave: { title, minute, duration in
                _ = store.addPlannerEvent(title: title, on: daySelection.selectedDate, at: minute, durationMinutes: duration)
            }, onDelete: {})
                .environmentObject(themeManager)
        }
        .popover(item: $viewingGoogleEvent) { event in
            GoogleCalendarEventDetailView(event: event)
                .environmentObject(themeManager)
        }
    }

    private var header: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Button { shiftDate(-1) } label: { Image(systemName: "chevron.left") }
                    .accessibilityLabel("Previous day")
                DatePicker("", selection: $daySelection.selectedDate, displayedComponents: .date)
                    .datePickerStyle(.field).labelsHidden().frame(maxWidth: .infinity)
                Button { shiftDate(1) } label: { Image(systemName: "chevron.right") }
                    .accessibilityLabel("Next day")
            }
            .font(.system(size: 11))
            HStack {
                Button("Today") { daySelection.selectedDate = Calendar.current.startOfDay(for: Date()) }
                    .font(.system(size: 10, weight: .medium))
                Spacer()
                Text(daySelection.selectedDate.formatted(date: .complete, time: .omitted))
                    .font(.system(size: 11, weight: .semibold)).lineLimit(1)
                Spacer()
                Button { showingNewEvent = true } label: {
                    Label("New", systemImage: "plus").labelStyle(.iconOnly)
                }
                .help("New event")
            }
        }
        .foregroundColor(themeManager.colors.textPrimary)
        .tint(themeManager.colors.accent)
        .padding(.bottom, 8)
    }
    private func googleCalendarStatus(eventCount: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Button { showingGoogleSettings = true } label: {
                    Label("Google Calendar", systemImage: "calendar")
                }
                .popover(isPresented: $showingGoogleSettings) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Google Calendar").font(.headline)
                        GoogleCalendarSettingsView()
                    }
                    .padding(16)
                    .frame(width: 370)
                    .environmentObject(googleCalendar)
                    .environmentObject(themeManager)
                }
                Spacer()
                if googleCalendar.isRefreshing {
                    ProgressView().controlSize(.small)
                }
                if googleCalendar.isConnected {
                    Button {
                        Task { await googleCalendar.synchronize(force: true, on: daySelection.selectedDate) }
                    } label: { Image(systemName: "arrow.clockwise") }
                    .disabled(googleCalendar.isRefreshing || googleCalendar.needsReconnect)
                    .help("Refresh Google events for today, the next seven days, and the selected date")
                } else {
                    Text("Not connected").foregroundColor(themeManager.colors.textMuted)
                }
            }
            if googleCalendar.needsReconnect {
                Text("Reconnect Google to read all calendars and sync MacJournal events.").foregroundColor(.orange)
            } else if let error = googleCalendar.errorMessage {
                Text(error)
                    .foregroundColor(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let syncedAt = googleCalendar.lastSyncedAt {
                Text("Google · \(eventCount) imported events on this date · \(googleCalendar.calendars.count) calendars")
                    .foregroundColor(themeManager.colors.textSecondary)
                Text("Synced \(syncedAt.formatted(date: .abbreviated, time: .shortened))")
                    .foregroundColor(themeManager.colors.textMuted)
            }
        }
        .font(.system(size: 10))
        .foregroundColor(themeManager.colors.textSecondary)
        .padding(.bottom, 8)
    }

    @ViewBuilder
    private func allDayGoogleEvents(_ googleEvents: [GoogleCalendarEvent]) -> some View {
        let events = googleEvents.filter(\.isAllDay)
        let localEvents = allDayLocalEvents
        if !events.isEmpty || !localEvents.isEmpty {
            ScrollView(.vertical) {
                VStack(spacing: 3) {
                    ForEach(localEvents) { event in
                        let style = localStyle(for: event)
                        Button { editingEvent = event } label: {
                            HStack {
                                Label(event.title, systemImage: style.isCompleted ? "checkmark" : "calendar")
                                    .strikethrough(style.isCompleted)
                                    .lineLimit(1)
                                Spacer()
                                Text("\(event.remoteEvent?.calendarName ?? "Google Calendar") · All day").font(.system(size: 9)).lineLimit(1)
                            }
                            .font(.system(size: 11))
                            .foregroundColor(themeManager.colors.textPrimary)
                            .padding(6)
                            .background(style.tint.opacity(0.22))
                            .clipShape(RoundedRectangle(cornerRadius: 5))
                        }
                        .buttonStyle(.plain)
                    }
                    ForEach(events) { event in
                        Button { viewingGoogleEvent = event } label: {
                            HStack {
                                Label(event.title, systemImage: "lock.fill").lineLimit(1)
                                Spacer()
                                Text("\(event.calendarName) · All day").font(.system(size: 9)).lineLimit(1)
                            }
                            .font(.system(size: 11))
                            .foregroundColor(themeManager.colors.textPrimary)
                            .padding(6)
                            .background(themeManager.colors.accent.opacity(0.22))
                            .clipShape(RoundedRectangle(cornerRadius: 5))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(height: min(CGFloat(events.count + localEvents.count) * 31, 124))
            .padding(.bottom, 6)
        }
    }


    private func timeline(googleEvents: [GoogleCalendarEvent]) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                GeometryReader { geometry in
                    ZStack(alignment: .topLeading) {
                        grid
                        eventCards(width: geometry.size.width, googleEvents: googleEvents)
                        TimelineView(.everyMinute) { context in
                            PlannerCurrentTimeBar(
                                now: context.date,
                                selectedDate: daySelection.selectedDate,
                                hourHeight: hourHeight
                            )
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .allowsHitTesting(false)
                    }
                    .frame(width: geometry.size.width, height: timelineHeight, alignment: .topLeading)
                    .coordinateSpace(name: LocalPlannerEventCard.coordinateSpaceName)
                    .contentShape(Rectangle())
                    .onDrop(of: [UTType.text], delegate: PlannerTimelineDropDelegate(
                        slotHeight: slotHeight,
                        targetedMinute: $targetedMinute,
                        onDrop: { payload, minute in _ = store.handlePlannerDrop(payload, on: daySelection.selectedDate, at: minute) }
                    ))
                }
                .frame(height: timelineHeight)
            }
            .scrollIndicators(.visible)
            .onAppear { proxy.scrollTo(32, anchor: .top) }
            .onChange(of: daySelection.selectedDate) { _ in proxy.scrollTo(32, anchor: .top) }
        }
        .overlay(alignment: .topLeading) {
            if let minute = targetedMinute {
                Text(String(format: "%02d:%02d", minute / 60, minute % 60))
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .foregroundColor(themeManager.colors.accent)
                    .padding(.leading, 3).padding(.top, 2)
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(themeManager.colors.border, lineWidth: 1))
    }

    private var grid: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                ForEach(0..<96, id: \.self) { slot in
                    ZStack(alignment: .topLeading) {
                        if slot.isMultiple(of: 4) {
                            Text(String(format: "%02d:00", slot / 4))
                                .font(.system(size: 9, weight: .medium, design: .monospaced))
                                .foregroundColor(themeManager.colors.textSecondary)
                                .offset(y: -6)
                        } else {
                            Text(String(format: ":%02d", (slot % 4) * 15))
                                .font(.system(size: 8, design: .monospaced))
                                .foregroundColor(themeManager.colors.textMuted)
                        }
                    }
                    .frame(height: slotHeight, alignment: .topLeading)
                    .id(slot)
                }
            }
            .frame(width: 42, alignment: .leading)

            VStack(spacing: 0) {
                ForEach(0..<96, id: \.self) { slot in
                    Rectangle()
                        .fill(targetedMinute == slot * 15 ? themeManager.colors.accent.opacity(0.20) : .clear)
                        .overlay(alignment: .top) {
                            Rectangle().fill(slot.isMultiple(of: 4) ? themeManager.colors.border : themeManager.colors.borderFaint)
                                .frame(height: slot.isMultiple(of: 4) ? 1 : 0.5)
                        }
                        .frame(height: slotHeight)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func eventCards(width: CGFloat, googleEvents: [GoogleCalendarEvent]) -> some View {
        let placements = eventPlacements(googleEvents: googleEvents)
        let availableWidth = max(1, width - 42)
        return ForEach(placements) { placement in
            let entry = placement.event
            let laneWidth = availableWidth / CGFloat(max(placement.laneCount, 1))
            Group {
                switch entry {
                case .local(let event, let start, let end):
                    let style = localStyle(for: event)
                    LocalPlannerEventCard(
                        event: event,
                        tint: style.tint,
                        isCompleted: style.isCompleted,
                        startMinute: start,
                        endMinute: end,
                        allowsMouseEdit: event.allowsMouseTimeEditing,
                        pointsPerQuarterHour: slotHeight,
                        onEdit: { editingEvent = event },
                        onCommit: { updated in
                            guard event.allowsMouseTimeEditing, Calendar.current.isDate(event.date, inSameDayAs: daySelection.selectedDate) else { return }
                            store.replacePlannerEvent(updated)
                        }
                    )
                case .google(let event, _, _):
                    Button { viewingGoogleEvent = event } label: { googleTimelineCard(event) }
                }
            }
            .buttonStyle(.plain)
            .frame(width: max(1, laneWidth - 3), height: max(2, CGFloat(entry.endMinute - entry.startMinute) / 15 * slotHeight - 2))
            .position(
                x: 42 + (CGFloat(placement.lane) + 0.5) * laneWidth,
                y: CGFloat((entry.startMinute + entry.endMinute) / 2) / 15 * slotHeight
            )
        }
    }

    private func localStyle(for event: PlannerEvent) -> (tint: Color, isCompleted: Bool) {
        let item = event.checklistItemID.flatMap { store.checklistItem(id: $0, on: daySelection.selectedDate) }
        let tint = item.flatMap { store.config.tdCategoryColor(for: $0.priority) } ?? themeManager.colors.accent
        return (tint, item?.isChecked == true)
    }

    private func googleTimelineCard(_ event: GoogleCalendarEvent) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 3) {
                Image(systemName: "lock.fill").font(.system(size: 8))
                Text(event.title)
                    .font(.system(size: 10, weight: .semibold))
                    .lineLimit(1)
            }
            Text("\(event.calendarName) · \(event.start.formatted(date: .omitted, time: .shortened))–\(event.end.formatted(date: .omitted, time: .shortened))")
                .font(.system(size: 8)).lineLimit(1)
        }
        .foregroundColor(themeManager.colors.textPrimary)
        .padding(.horizontal, 5).padding(.vertical, 3)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(themeManager.colors.accent.opacity(0.22))
        .overlay(RoundedRectangle(cornerRadius: 5).stroke(themeManager.colors.accent.opacity(0.7), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .help("\(event.title) · \(event.calendarName) · Google Calendar (read-only)")
    }

    private func eventPlacements(googleEvents: [GoogleCalendarEvent]) -> [PlannerEventPlacement] {
        var laneEnds: [Double] = []
        var result: [PlannerEventPlacement] = []
        var groupStart = 0
        var groupEnd: Double = 0
        var entries = store.plannerEvents.compactMap { PlannerTimelineEntry.localEntry($0, on: daySelection.selectedDate) }
        entries.append(contentsOf: googleEvents.compactMap {
            PlannerTimelineEntry.googleEntry($0, on: daySelection.selectedDate)
        })
        entries.sort {
            $0.startMinute == $1.startMinute ? $0.endMinute > $1.endMinute : $0.startMinute < $1.startMinute
        }
        for event in entries {
            if event.startMinute >= groupEnd {
                for index in groupStart..<result.count {
                    result[index].laneCount = laneEnds.count
                }
                groupStart = result.count
                laneEnds.removeAll(keepingCapacity: true)
            }
            let lane = laneEnds.firstIndex(where: { $0 <= event.startMinute }) ?? laneEnds.count
            if lane == laneEnds.count {
                laneEnds.append(event.endMinute)
            } else {
                laneEnds[lane] = event.endMinute
            }
            groupEnd = max(groupEnd, event.endMinute)
            result.append(PlannerEventPlacement(event: event, lane: lane, laneCount: 1))
        }
        for index in groupStart..<result.count {
            result[index].laneCount = laneEnds.count
        }
        return result
    }
    private func refreshDay() {
        guard daySelection.refresh() else { return }
        editingEvent = nil
        showingNewEvent = false
        targetedMinute = nil
    }


    private func shiftDate(_ days: Int) {
        daySelection.selectedDate = Calendar.current.date(byAdding: .day, value: days, to: daySelection.selectedDate) ?? daySelection.selectedDate
    }

}

struct PlannerCurrentTimeBar: View {
    @EnvironmentObject private var themeManager: ThemeManager
    let now: Date
    let selectedDate: Date
    let hourHeight: CGFloat

    var body: some View {
        if Calendar.current.isDate(now, inSameDayAs: selectedDate) {
            let components = Calendar.current.dateComponents([.hour, .minute], from: now)
            let minute = (components.hour ?? 0) * 60 + (components.minute ?? 0)
            HStack(spacing: 0) {
                Text(String(format: "%02d:%02d", components.hour ?? 0, components.minute ?? 0))
                    .font(.system(size: 8, weight: .bold, design: .monospaced))
                    .frame(width: 38, alignment: .leading)
                    .background(themeManager.colors.surface)
                Circle().frame(width: 8, height: 8)
                Rectangle().frame(height: 2)
            }
            .foregroundColor(.red)
            .frame(height: 14)
            .offset(y: CGFloat(minute) / 60 * hourHeight - 7)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Current time \(now.formatted(date: .omitted, time: .shortened))")
        }
    }
}

private struct PlannerEventPlacement: Identifiable {
    let event: PlannerTimelineEntry
    let lane: Int
    var laneCount: Int
    var id: String { event.id }
}

private struct PlannerTimelineDropDelegate: DropDelegate {
    let slotHeight: CGFloat
    @Binding var targetedMinute: Int?
    let onDrop: (String, Int) -> Void

    func dropEntered(info: DropInfo) {
        targetedMinute = minute(at: info.location)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        // AppKit can deliver a final update after a drop. Only an entry starts a preview.
        if let current = targetedMinute {
            let minute = minute(at: info.location)
            if minute != current { targetedMinute = minute }
        }
        return DropProposal(operation: .copy)
    }

    func dropExited(info: DropInfo) { targetedMinute = nil }

    func performDrop(info: DropInfo) -> Bool {
        targetedMinute = nil
        let minute = minute(at: info.location)
        guard let provider = info.itemProviders(for: [UTType.text]).first else { return false }
        _ = provider.loadObject(ofClass: NSString.self) { value, _ in
            guard let payload = value as? String else { return }
            DispatchQueue.main.async { onDrop(payload, minute) }
        }
        return true
    }

    private func minute(at point: CGPoint) -> Int {
        min(23 * 60 + 45, max(0, Int(point.y / slotHeight) * 15))
    }
}

private struct PlannerEventEditor: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.dismiss) private var dismiss
    let event: PlannerEvent?
    var initialMinute: Int = 540
    let isNew: Bool
    let onSave: (String, Int, Int) -> Void
    let onDelete: () -> Void
    @State private var title = ""
    @State private var minute = 540
    @State private var duration = 30
    @State private var durationText = ""

    private var isLinked: Bool { event?.checklistItemID != nil }

    private var saveDuration: Int? {
        guard isLinked else { return duration }
        guard let minutes = Int(durationText.trimmingCharacters(in: .whitespacesAndNewlines)),
              (1...1440).contains(minutes) || minutes == event?.durationMinutes else { return nil }
        return minutes
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(isNew ? "New Event" : "Edit Event").font(.headline).foregroundColor(themeManager.colors.textPrimary)
            TextField("Event title", text: $title).textFieldStyle(.roundedBorder)
            if let remote = event?.remoteEvent {
                Text("Source: \(remote.calendarName) · \(remote.isAllDay ? "All day" : "\(remote.start.formatted(date: .abbreviated, time: .shortened))–\(remote.end.formatted(date: .abbreviated, time: .shortened))")")
                    .font(.system(size: 10))
                    .foregroundColor(themeManager.colors.textSecondary)
                Text("Source timing is preserved unless you change the time controls; changing them creates a single-day plan.")
                    .font(.system(size: 10))
                    .foregroundColor(themeManager.colors.textSecondary)
            }
            HStack {
                Text("Start")
                Picker("Hour", selection: Binding(get: { minute / 60 }, set: { minute = $0 * 60 + minute % 60 })) {
                    ForEach(0..<24, id: \.self) { Text(String(format: "%02d", $0)).tag($0) }
                }.labelsHidden()
                if isLinked || event?.remoteEvent != nil {
                    Picker("Minute", selection: Binding(get: { minute % 60 }, set: { minute = minute / 60 * 60 + $0 })) {
                        ForEach(0..<60, id: \.self) { Text(String(format: "%02d", $0)).tag($0) }
                    }.labelsHidden()
                } else {
                    Picker("Minute", selection: Binding(get: { (minute % 60) / 15 }, set: { minute = minute / 60 * 60 + $0 * 15 })) {
                        ForEach(0..<4, id: \.self) { Text(String(format: "%02d", $0 * 15)).tag($0) }
                    }.labelsHidden()
                }
            }
            if isLinked {
                HStack {
                    Text("Duration")
                    TextField("Duration in minutes", text: $durationText)
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 62)
                    Text("min").foregroundColor(themeManager.colors.textSecondary)
                }
            } else {
                Stepper("Duration: \(duration) minutes", value: $duration, in: 15...1440, step: 15)
            }
            HStack {
                if !isNew { Button("Delete", role: .destructive) { onDelete(); dismiss() } }
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Save") {
                    guard let saveDuration else { return }
                    onSave(title.trimmingCharacters(in: .whitespacesAndNewlines), minute, saveDuration)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(saveDuration == nil || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20).frame(width: 340)
        .background(themeManager.colors.surface)
        .onAppear {
            if let event {
                title = event.title
                minute = event.startMinute
                duration = event.durationMinutes
                durationText = String(event.durationMinutes)
            } else {
                minute = initialMinute
            }
        }
    }
}
