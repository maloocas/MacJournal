import SwiftUI

// MARK: - Daily Log Tab

struct DailyLogView: View {
    @EnvironmentObject var store: DataStore
    @EnvironmentObject var themeManager: ThemeManager

    let isVisible: Bool

    @State private var logDate = Date()
    @State private var sleepHours: Double = 7.0
    @State private var totalItems: Int = 0
    @State private var completedItems: Int = 0

    @State private var readingPages: Int = 0

    @State private var journalText: String = ""

    @State private var showAlert = false
    @State private var alertMessage = ""
    @State private var showForm = false
    @State private var showRecent = false
    @State private var editingID: UUID?
    @State private var moveTarget: Entry?
    @State private var moveDate = Date()
    @State private var moveError: String?
    @State private var saveFailed = false

    private var editingExisting: Bool { editingID != nil }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                SectionHeader(title: "Daily Metric Log")

                // ── Entry Form ──
                VStack(alignment: .leading, spacing: 24) {
                    HStack(spacing: 18) {
                        FormField(label: "Date") {
                            HStack(spacing: 6) {
                                Button { shiftDate(-1) } label: { Image(systemName: "chevron.left") }
                                    .accessibilityLabel("Previous day")
                                    .help("Previous day")
                                DatePicker("", selection: Binding(get: { logDate }, set: selectDate), displayedComponents: .date)
                                    .datePickerStyle(.field)
                                    .labelsHidden()
                                Button { shiftDate(1) } label: { Image(systemName: "chevron.right") }
                                    .accessibilityLabel("Next day")
                                    .help("Next day")
                            }
                            .foregroundColor(themeManager.colors.textPrimary)
                        }
                        FormField(label: "Sleep (hrs)") {
                            HStack(spacing: 8) {
                                Slider(value: $sleepHours, in: 0...12, step: 0.5)
                                    .tint(themeManager.colors.accent)
                                Text(String(format: "%.1f", sleepHours))
                                    .foregroundColor(themeManager.colors.textPrimary)
                                    .font(.system(size: 14, weight: .medium))
                                    .frame(width: 40)
                            }
                        }
                    }

                    if editingExisting {
                        HStack {
                            Text("Editing \(formattedDate(logDate)) · \(logDate.formatted(date: .omitted, time: .shortened))")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(themeManager.colors.textSecondary)
                            Spacer()
                            Button("Discard") { resetForm() }
                                .font(.system(size: 10, weight: .medium))
                                .textCase(.uppercase)
                                .tracking(1)
                                .foregroundColor(themeManager.colors.accent)
                                .buttonStyle(.plain)
                        }
                    }

                    HStack(spacing: 12) {
                        let isVacation = store.vacationDays.contains(VacationDay(logDate))
                        Button {
                            do {
                                try store.toggleVacation(on: logDate)
                            } catch {
                                reportFailure(error)
                            }
                        } label: {
                            Label("Vacation", systemImage: isVacation ? "checkmark.circle.fill" : "sun.max")
                                .foregroundColor(isVacation ? themeManager.colors.accent : themeManager.colors.textPrimary)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityValue(isVacation ? "On" : "Off")
                        Text(isVacation
                             ? "Vacation saved for \(formattedDate(logDate)). Stats will show a gap. Click again to undo."
                             : "Leave a gap in Stats for this date without deleting any logs.")
                            .font(.system(size: 11))
                            .foregroundColor(themeManager.colors.textSecondary)
                    }

                    SectionBox(title: "Tasks") {
                        VStack(spacing: 10) {
                            HStack(spacing: 18) {
                                FormField(label: "Total Items") {
                                    TextField("0", value: $totalItems, format: .number)
                                        .textFieldStyle(.plain)
                                        .foregroundColor(themeManager.colors.textPrimary)
                                }
                                FormField(label: "Completed") {
                                    TextField("0", value: $completedItems, format: .number)
                                        .textFieldStyle(.plain)
                                        .foregroundColor(themeManager.colors.textPrimary)
                                }
                            }
                            Text("Synced from TD List; edit these counts if needed.")
                                .font(.system(size: 10))
                                .foregroundColor(themeManager.colors.textMuted)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }

                    // Reading
                    FormField(label: "Reading Volume (Target: \(store.config.readingTarget)p)") {
                        TextField("0", value: $readingPages, format: .number)
                            .textFieldStyle(.plain)
                            .foregroundColor(.white)
                            .font(.system(size: 14))
                    }

                    // Journal Reflection
                    SectionBox(title: "Journal Reflection") {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Write a 100-200 word reflection on your day. It will appear on the Journal tab.")
                                .font(.system(size: 10, weight: .regular))
                                .foregroundColor(themeManager.colors.textMuted)
                            ZStack(alignment: .topLeading) {
                                if journalText.isEmpty {
                                    Text("What happened today? What are you thinking about?")
                                        .font(.system(size: 12))
                                        .foregroundColor(themeManager.colors.textMuted.opacity(0.6))
                                        .padding(10)
                                }
                                TextEditor(text: $journalText)
                                    .font(.system(size: 12, weight: .regular))
                                    .foregroundColor(themeManager.colors.textPrimary)
                                    .scrollContentBackground(.hidden)
                                    .background(Color.clear)
                                    .frame(minHeight: 100, maxHeight: 200)
                                    .padding(2)
                            }
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(themeManager.colors.border, lineWidth: 1))
                            .background(themeManager.colors.surface)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                            HStack {
                                let count = journalText
                                    .components(separatedBy: .whitespacesAndNewlines)
                                    .filter { !$0.isEmpty }
                                    .count
                                Text("\(count)/200 words")
                                    .font(.system(size: 10, weight: .regular))
                                    .foregroundColor(count > 200 ? .red : themeManager.colors.textMuted)
                                Spacer()
                                if store.journalEntry(for: logDate) != nil {
                                    Text("Has entry for this date")
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundColor(themeManager.colors.accentDim)
                                }
                            }
                        }
                    }

                    // Submit
                    Button(action: submitEntry) {
                        Text(editingExisting ? "Update Entry" : "Commit Log")
                            .font(.system(size: 13, weight: .bold))
                            .textCase(.uppercase)
                            .tracking(3)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(themeManager.colors.accent)
                            .foregroundColor(themeManager.colors.background)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(themeManager.colors.accent, lineWidth: editingExisting ? 2 : 1))
                }
                .padding(18)
                .background(themeManager.colors.surface)
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(themeManager.colors.border, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .padding(.horizontal)
                .opacity(showForm ? 1 : 0)
                .offset(y: showForm ? 0 : 10)
                .onAppear {
                    withAnimation(.easeOut(duration: 0.3)) { showForm = true }
                }

                // ── Recent Entries ──
                if !store.entries.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        Button(action: { withAnimation(.easeInOut(duration: 0.2)) { showRecent.toggle() } }) {
                            HStack {
                                Text("Recent Entries (\(store.entries.count))")
                                    .font(.system(size: 13, weight: .semibold))
                                    .textCase(.uppercase)
                                    .tracking(2)
                                Spacer()
                                Image(systemName: showRecent ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 10))
                                    .foregroundColor(themeManager.colors.textSecondary)
                            }
                            .padding(.horizontal)
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if showRecent {
                            Divider().overlay(themeManager.colors.border)

                            LazyVStack(spacing: 0) {
                                ForEach(store.entries) { entry in
                                    recentRow(entry)
                                }
                            }
                        }
                    }
                    .background(themeManager.colors.surface)
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(themeManager.colors.border, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .padding(.horizontal)
                }
            }
            .padding(.vertical, 16)
        }
        .background(themeManager.colors.background)
        .onAppear {
            loadEntryForDate()
        }
        .onChange(of: isVisible) { visible in
            if visible { loadEntryForDate() }
        }
        .onChange(of: currentTDListCounts) { _ in
            loadTaskCounts()
        }
        .alert(saveFailed ? "Daily Log Not Saved" : (editingExisting ? "Entry Updated" : "Data Log Committed"), isPresented: $showAlert) {
            Button("OK") { if !saveFailed { resetForm() } }
        } message: {
            Text(alertMessage)
        }
        .sheet(item: $moveTarget) { entry in
            moveSheet(entry)
        }
    }

    private func recentRow(_ entry: Entry) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(entry.dateString) · \(entry.date.formatted(date: .omitted, time: .shortened))")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(themeManager.colors.textPrimary)
                Text("Eff: \(entry.kpis?.efficiency ?? 0) · TDI: \(entry.kpis?.tdi ?? 0)% · \(entry.readingPages) pages · \(entry.completedItems)/\(entry.totalItems) tasks")
                    .font(.system(size: 10))
                    .foregroundColor(themeManager.colors.textSecondary)
            }
            Spacer()
            if store.vacationDays.contains(VacationDay(entry.date)) {
                Label("Vacation", systemImage: "sun.max")
                    .font(.system(size: 11))
                    .foregroundColor(themeManager.colors.accent)
            }
            Button("Edit") { loadEntryIntoForm(entry) }
            Button("Move date…") {
                moveDate = entry.date
                moveError = nil
                moveTarget = entry
            }
            Button("Delete", role: .destructive) {
                do {
                    try store.deleteEntry(id: entry.id)
                    if editingID == entry.id { resetForm() }
                } catch {
                    reportFailure(error)
                }
            }
        }
        .controlSize(.small)
        .padding(.horizontal)
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) {
            themeManager.colors.borderFaint.frame(height: 1)
        }
    }

    private func moveSheet(_ entry: Entry) -> some View {
            VStack(alignment: .leading, spacing: 16) {
                Text("Move saved log").font(.headline)
                Text("\(entry.dateString) · \(entry.date.formatted(date: .omitted, time: .shortened)) · \(entry.readingPages) pages · \(entry.completedItems)/\(entry.totalItems) tasks")
                Text("Choose an empty date. The saved metrics and any matching reflection will move together.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                DatePicker("New date", selection: $moveDate, displayedComponents: .date)
                if let moveError {
                    Text(moveError).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                }
                HStack {
                    Spacer()
                    Button("Cancel") { moveTarget = nil }.keyboardShortcut(.cancelAction)
                    Button("Move") {
                        do {
                            try store.moveLog(id: entry.id, to: moveDate)
                            if editingID == entry.id {
                                logDate = moveDate
                            } else if Calendar.current.isDate(logDate, inSameDayAs: moveDate) {
                                loadEntryForDate()
                            }
                            moveTarget = nil
                        } catch {
                            moveError = error.localizedDescription
                        }
                    }
                    .disabled(Calendar.current.isDate(entry.date, inSameDayAs: moveDate))
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(24)
            .frame(width: 400)
    }

    private var currentTDListCounts: TDListCounts {
        TDListCounts(items: store.checklistItems(on: logDate))
    }

    private func loadTaskCounts() {
        if let editingID, let entry = store.entries.first(where: { $0.id == editingID }) {
            totalItems = entry.totalItems
            completedItems = entry.completedItems
        } else {
            let counts = currentTDListCounts
            totalItems = counts.totalItems
            completedItems = counts.completedItems
        }
    }

    // MARK: - Date helpers

    private func shiftDate(_ days: Int) {
        guard let date = Calendar.current.date(byAdding: .day, value: days, to: logDate) else { return }
        selectDate(date)
    }

    private func selectDate(_ date: Date) {
        logDate = date
        loadEntryForDate()
    }

    private func formattedDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    // MARK: - Load existing entry for the selected date

    private func loadEntryForDate() {
        if let existing = store.entries.first(where: { Calendar.current.isDate($0.date, inSameDayAs: logDate) }) {
            loadEntryIntoForm(existing)
            return
        }
        editingID = nil
        sleepHours = 7
        readingPages = 0
        loadTaskCounts()
        journalText = store.journalEntry(for: logDate)?.text ?? ""
    }

    private func loadEntryIntoForm(_ entry: Entry) {
        logDate = entry.date
        sleepHours = entry.sleepHours
        readingPages = entry.readingPages
        totalItems = entry.totalItems
        completedItems = entry.completedItems
        editingID = entry.id
        // Load journal text
        if let journal = store.journalEntry(for: entry.date) {
            journalText = journal.text
        } else {
            journalText = ""
        }
    }

    // MARK: - Submit

    private func submitEntry() {
        var entry = Entry(
            id: editingID ?? UUID(),
            date: logDate,
            sleepHours: sleepHours,
            totalItems: totalItems,
            completedItems: completedItems,
            readingPages: readingPages
        )
        do {
            try store.addOrUpdate(entry: &entry, reflection: journalText)
        } catch {
            reportFailure(error)
            return
        }
        saveFailed = false
        if let kpis = entry.kpis {
            alertMessage = "\(entry.dateString) · Efficiency: \(kpis.efficiency)/100 | TDI: \(kpis.tdi)%"
        } else {
            alertMessage = "Entry saved for \(entry.dateString)."
        }
        showAlert = true
    }

    private func reportFailure(_ error: Error) {
        saveFailed = true
        alertMessage = error.localizedDescription
        showAlert = true
    }

    private func resetForm() {
        selectDate(Date())
    }
}

// MARK: - Reusable Form Components

struct FormField<Content: View>: View {
    @EnvironmentObject var themeManager: ThemeManager
    let label: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(themeManager.colors.textSecondary)
                .textCase(.uppercase)
                .tracking(1.5)
            content
                .padding(10)
                .background(themeManager.colors.surface)
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(themeManager.colors.border, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }
}

struct SectionLabel: View {
    @EnvironmentObject var themeManager: ThemeManager
    let text: String
    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .foregroundColor(themeManager.colors.textSecondary)
            .textCase(.uppercase)
            .tracking(1.5)
            .padding(.bottom, 4)
    }
}

struct SectionBox<Content: View>: View {
    @EnvironmentObject var themeManager: ThemeManager
    let title: String
    var onRename: (() -> Void)? = nil
    var onRemove: (() -> Void)? = nil
    var colorSelection: Binding<UInt32?>? = nil
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionLabel(title)
                if let onRename {
                    Button(action: onRename) {
                        Image(systemName: "pencil")
                            .font(.system(size: 12))
                            .foregroundColor(themeManager.colors.textMuted)
                    }
                    .buttonStyle(.plain)
                    .help("Rename category")
                    .accessibilityLabel("Rename \(title)")
                }
                if colorSelection != nil || onRemove != nil { Spacer() }
                if let colorSelection {
                    SectionColorPicker(title: title, selection: colorSelection)
                }
                if let onRemove {
                    Button(action: onRemove) {
                        Image(systemName: "minus")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(themeManager.colors.textMuted)
                    }
                    .buttonStyle(.plain)
                    .help("Remove section")
                    .accessibilityLabel("Remove \(title)")
                }
            }
            content
        }
        .padding(18)
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(themeManager.colors.surface)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(sectionBorder, lineWidth: 1)
                .allowsHitTesting(false)
        }
    }

    private var sectionBorder: Color {
        guard let colorSelection else { return themeManager.colors.border }
        return (colorSelection.wrappedValue.map(Color.init(rgb:)) ?? themeManager.colors.accent).opacity(0.55)
    }
}

