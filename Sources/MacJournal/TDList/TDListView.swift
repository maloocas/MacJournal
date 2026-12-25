import SwiftUI

// MARK: - Interactive TD List Tab

struct TDListView: View {
    @EnvironmentObject private var store: DataStore
    @EnvironmentObject private var themeManager: ThemeManager
    @State private var daySelection = PlannerDaySelection()

    var body: some View {
        HSplitView {
            VStack(spacing: 0) {
                ChecklistDayPane(date: daySelection.selectedDate, items: store.checklistItems(on: daySelection.selectedDate))
                    .id(daySelection.selectedDate)
            }
            .frame(minWidth: 360)

            DayPlannerView(daySelection: $daySelection)
                .padding(.vertical, 16)
                .padding(.horizontal, 12)
                .frame(minWidth: 340, idealWidth: 420)
        }
        .background(themeManager.colors.background)
    }
}

private struct ChecklistDayPane: View {
    @EnvironmentObject private var store: DataStore
    @EnvironmentObject private var themeManager: ThemeManager
    let date: Date
    let items: [ChecklistItem]

    @State private var newItemTexts: [ChecklistItem.Priority: String] = [:]
    @State private var newItemDurations: [ChecklistItem.Priority: Int] = [:]
    @State private var showClearAllConfirm = false
    @State private var categoryToRename: ChecklistItem.Priority?
    @State private var categoryName = ""
    @State private var showRenameCategory = false
    @State private var showAddCategory = false
    @State private var newCategoryName = ""
    @State private var categoryToRemove: ChecklistItem.Priority?
    @State private var showRemoveCategory = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                SectionHeader(title: "TD List · \(date.formatted(date: .abbreviated, time: .omitted))")

                progressOverviewCard

                NextGoalCard(goals: store.goals)

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        PopOutButton()

                        Button(action: {
                            newCategoryName = ""
                            showAddCategory = true
                        }) {
                            Label("Add Section", systemImage: "plus")
                                .font(.system(size: 11, weight: .medium))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .background(themeManager.colors.surface)
                                .foregroundColor(themeManager.colors.textSecondary)
                        }
                        .buttonStyle(.plain)
                        .help("Add section")

                        Spacer()
                    }

                    if !items.isEmpty {
                        HStack {
                            Text("\(items.count) items")
                                .font(.system(size: 11))
                                .foregroundColor(themeManager.colors.textMuted)

                            Spacer()

                            Button(action: { store.uncheckAllChecklistItems(on: date) }) {
                                HStack(spacing: 6) {
                                    Image(systemName: "xmark.circle")
                                        .font(.system(size: 11))
                                    Text("Uncheck All")
                                        .font(.system(size: 11, weight: .medium))
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .background(themeManager.colors.surface)
                                .foregroundColor(themeManager.colors.textSecondary)
                            }
                            .buttonStyle(.plain)
                            .disabled(!items.contains(where: \.isChecked))
                            .help("Uncheck all checked checklist items")

                            Button(action: { showClearAllConfirm = true }) {
                                HStack(spacing: 6) {
                                    Image(systemName: "trash")
                                        .font(.system(size: 11))
                                    Text("Clear All")
                                        .font(.system(size: 11, weight: .medium))
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .background(themeManager.colors.surface)
                                .foregroundColor(themeManager.colors.textSecondary)
                            }
                            .buttonStyle(.plain)
                            .help("Remove all checklist items except Daily")
                        }
                    }
                }
                .confirmationDialog("Clear all items except Daily?", isPresented: $showClearAllConfirm, titleVisibility: .visible) {
                    Button("Clear All", role: .destructive) {
                        store.clearChecklistItemsExceptDaily(on: date)
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("This removes non-Daily tasks for \(date.formatted(date: .abbreviated, time: .omitted)) only. This cannot be undone.")
                }

                prioritySections
            }
            .padding(.vertical, 16)
            .padding(.horizontal)
        }
        .background(themeManager.colors.background)
        .alert("Rename Category", isPresented: $showRenameCategory) {
            TextField("Category name", text: $categoryName)
            Button("Save") {
                if let categoryToRename {
                    store.renameChecklistCategory(categoryToRename, to: categoryName)
                }
            }
            .disabled(categoryName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Tasks stay in this category. Daily cannot be renamed.")
        }
        .alert("Add Section", isPresented: $showAddCategory) {
            TextField("Section name", text: $newCategoryName)
            Button("Add") {
                store.addChecklistCategory(named: newCategoryName)
            }
            .disabled(newCategoryName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("Cancel", role: .cancel) {}
        }
        .alert("Remove Section?", isPresented: $showRemoveCategory) {
            Button("Remove", role: .destructive) {
                if let categoryToRemove {
                    store.removeChecklistCategory(categoryToRemove)
                    newItemTexts.removeValue(forKey: categoryToRemove)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            if let categoryToRemove {
                Text("Remove “\(store.config.tdCategoryTitle(for: categoryToRemove))” and its tasks from every date? This cannot be undone.")
            }
        }

    }

    // MARK: - Priority Sections

    private var prioritySections: some View {
        VStack(spacing: 16) {
            ForEach(store.config.tdCategories, id: \.self) { priority in
                let items = self.items.filter { $0.priority == priority }
                SectionBox(
                    title: "\(store.config.tdCategoryTitle(for: priority)) (\(items.count))",
                    onRename: priority == .p4 ? nil : {
                        categoryToRename = priority
                        categoryName = store.config.tdCategoryTitle(for: priority)
                        showRenameCategory = true
                    },
                    onRemove: priority == .p4 ? nil : {
                        categoryToRemove = priority
                        showRemoveCategory = true
                    },
                    colorSelection: sectionColorSelection(for: priority)
                ) {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { _, item in
                            ChecklistItemRow(
                                item: item,
                                onToggle: { store.toggleChecklistItem(item, on: date) },
                                onDelete: { store.deleteChecklistItem(item, on: date) },
                                onEdit: { store.updateChecklistItemText(item, newText: $0, on: date) },
                                onDurationChange: { store.updateChecklistItemDuration(item, minutes: $0, on: date) }
                            )
                            if items.last?.id != item.id {
                                Divider().overlay(themeManager.colors.borderFaint)
                            }
                        }

                        if !items.isEmpty {
                            Divider().overlay(themeManager.colors.borderFaint)
                        }
                        addItemRow(priority: priority, text: newItemText(for: priority))
                    }
                }
                .checklistPriorityDropTarget(
                    priority,
                    store: store,
                    date: date,
                    accentColor: store.config.tdCategoryColor(for: priority) ?? themeManager.colors.accent
                )
            }
        }
    }


    // MARK: - Priority Progress Overview

    private var progressOverviewCard: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 90))], spacing: 12) {
            let counts = TDListCounts(items: items)
            let totalItems = counts.totalItems
            let completedItems = counts.completedItems

            VStack(spacing: 6) {
                ZStack {
                    Circle()
                        .stroke(themeManager.colors.borderFaint, lineWidth: 4)
                        .frame(width: 44, height: 44)

                    Circle()
                        .trim(from: 0, to: CGFloat(totalItems > 0 ? Double(completedItems) / Double(totalItems) : 0))
                        .stroke(themeManager.colors.accent, lineWidth: 4)
                        .frame(width: 44, height: 44)
                        .rotationEffect(.degrees(-90))

                    Text("\(completedItems)/\(totalItems)")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(themeManager.colors.textPrimary)
                }
                Text("Total")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundColor(themeManager.colors.textMuted)
                    .textCase(.uppercase)
                    .tracking(1)
            }
            .frame(maxWidth: .infinity)

            ForEach(store.config.tdCategories, id: \.self) { priority in
                let items = self.items.filter { $0.priority == priority }
                let done = items.filter(\.isChecked).count
                let total = items.count

                VStack(spacing: 6) {
                    ZStack {
                        Circle()
                            .stroke(themeManager.colors.borderFaint, lineWidth: 4)
                            .frame(width: 44, height: 44)

                        Circle()
                            .trim(from: 0, to: CGFloat(total > 0 ? Double(done) / Double(total) : 0))
                            .stroke(store.config.tdCategoryColor(for: priority) ?? themeManager.colors.accent, lineWidth: 4)
                            .frame(width: 44, height: 44)
                            .rotationEffect(.degrees(-90))

                        Text("\(done)/\(total)")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(themeManager.colors.textPrimary)
                    }
                    Text(store.config.tdCategoryTitle(for: priority))
                        .font(.system(size: 9, weight: .medium))
                        .foregroundColor(themeManager.colors.textMuted)
                        .textCase(.uppercase)
                        .tracking(1)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .background(themeManager.colors.surface)
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(themeManager.colors.border, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.horizontal)
    }

    private func sectionColorSelection(for priority: ChecklistItem.Priority) -> Binding<UInt32?> {
        Binding {
            store.config.tdCategoryColors[priority.rawValue]
        } set: { rgb in
            if let rgb { store.setChecklistCategoryColor(priority, rgb: rgb) }
        }
    }

    private func newItemText(for priority: ChecklistItem.Priority) -> Binding<String> {
        Binding(
            get: { newItemTexts[priority] ?? "" },
            set: { newItemTexts[priority] = $0 }
        )
    }

    private func addItemRow(priority: ChecklistItem.Priority, text: Binding<String>) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "plus.circle")
                .font(.system(size: 13))
                .foregroundColor(themeManager.colors.accent.opacity(0.6))

            TextField("Add task to \(store.config.tdCategoryTitle(for: priority))...", text: text)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundColor(themeManager.colors.textPrimary)
                .onSubmit { addItem(priority: priority, text: text) }

            TaskDurationField(minutes: Binding(
                get: { newItemDurations[priority] ?? 30 },
                set: { newItemDurations[priority] = $0 }
            ))
            .accessibilityLabel("Duration for new task in \(store.config.tdCategoryTitle(for: priority))")

            Button(action: { addItem(priority: priority, text: text) }) {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 16))
                    .foregroundColor(
                        text.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? themeManager.colors.textMuted
                            : themeManager.colors.accent
                    )
            }
            .buttonStyle(.plain)
            .disabled(text.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 4)
    }


    // MARK: - Pop-Out Button

    struct PopOutButton: View {
        @EnvironmentObject var themeManager: ThemeManager

        var body: some View {
            Button(action: { PopOutWindowManager.shared.toggle() }) {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.up.backward.and.arrow.down.forward")
                        .font(.system(size: 11))
                    Text("Pop Out")
                        .font(.system(size: 11, weight: .medium))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(themeManager.colors.surface)
                .foregroundColor(themeManager.colors.textSecondary)
            }
            .buttonStyle(.plain)
            .help("Open today’s TD List in a floating window")
        }
    }

    // MARK: - Actions

    private func addItem(priority: ChecklistItem.Priority, text: Binding<String>) {
        let title = text.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        store.addChecklistItem(priority: priority, text: title, durationMinutes: newItemDurations[priority] ?? 30, on: date)
        newItemDurations[priority] = nil
        text.wrappedValue = ""
    }
}

private struct NextGoalCard: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.calendar) private var calendar
    @State private var now = Date()
    let goals: [Goal]

    var body: some View {
        HStack(spacing: 12) {
            if let next = NextGoalDeadline(goals: goals, now: now, calendar: calendar) {
                VStack(alignment: .leading, spacing: 6) {
                    let title = next.goals.count == 1 ? "Next goal" : "Next goals"
                    Label("\(title) · Due \(next.dueDate.formatted(date: .abbreviated, time: .omitted))", systemImage: "target")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(themeManager.colors.accent)

                    ForEach(next.goals) { goal in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            if next.goals.count > 1 {
                                Text("•")
                                    .foregroundColor(themeManager.colors.textSecondary)
                                    .accessibilityHidden(true)
                            }
                            Text(goal.text)
                                .fixedSize(horizontal: false, vertical: true)
                                .foregroundColor(themeManager.colors.textPrimary)
                        }
                        .font(.system(size: 13, weight: .medium))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                GoalCountdownView(dueDate: next.dueDate)
            } else {
                Label("No upcoming goals", systemImage: "target")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(themeManager.colors.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(themeManager.colors.surface)
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(themeManager.colors.border, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onLocalDayRefresh { now = Date() }
    }
}

extension AppConfig {
    func tdCategoryColor(for priority: ChecklistItem.Priority) -> Color? {
        tdCategoryColors[priority.rawValue].map(Color.init(rgb:))
    }
}

// MARK: - Checklist Item Row (with edit + delete)

struct ChecklistItemRow: View {
    @EnvironmentObject var themeManager: ThemeManager
    let item: ChecklistItem
    let onToggle: () -> Void
    var onDelete: (() -> Void)?
    var onEdit: ((String) -> Void)?
    var onDurationChange: ((Int) -> Void)?

    @State private var isEditing = false
    @State private var editedText = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 11))
                .foregroundColor(themeManager.colors.textMuted)
                .help("Drag to schedule in the day planner or change section")

            Button(action: onToggle) {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 3)
                            .stroke(
                                item.isChecked ? color : themeManager.colors.textMuted,
                                lineWidth: 1.5
                            )
                            .frame(width: 18, height: 18)
                            .background(
                                item.isChecked ? color.opacity(0.15) : Color.clear
                            )

                        if item.isChecked {
                            Image(systemName: "checkmark")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(color)
                        }
                    }

                    if isEditing {
                        TextField("Item text", text: $editedText)
                            .textFieldStyle(.plain)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(themeManager.colors.textPrimary)
                            .focused($isFocused)
                            .onSubmit { commitEdit() }
                            .onAppear {
                                editedText = item.text
                                isFocused = true
                            }
                    } else {
                        Text(item.text)
                            .font(.system(size: 13, weight: item.isChecked ? .regular : .medium))
                            .foregroundColor(
                                item.isChecked ? themeManager.colors.textMuted : themeManager.colors.textPrimary
                            )
                            .strikethrough(item.isChecked, color: themeManager.colors.textMuted)
                    }

                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            TaskDurationField(minutes: Binding(
                get: { item.durationMinutes },
                set: { onDurationChange?($0) }
            ))
            .accessibilityLabel("Duration for \(item.text)")
            .disabled(onDurationChange == nil)

            if onEdit != nil {
                Button(action: {
                    if isEditing {
                        commitEdit()
                    } else {
                        editedText = item.text
                        isEditing = true
                        isFocused = true
                    }
                }) {
                    Image(systemName: isEditing ? "checkmark.circle" : "pencil")
                        .font(.system(size: 12))
                        .foregroundColor(isEditing ? color : themeManager.colors.textMuted)
                }
                .buttonStyle(.plain)
                .help(isEditing ? "Save" : "Edit")
            }

            if let onDelete {
                ChecklistDeleteButton(item: item, onDelete: onDelete)
                    .font(.system(size: 12))
                    .foregroundColor(themeManager.colors.textMuted.opacity(0.7))
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 4)
        .contentShape(Rectangle())
        .draggable(item.id.uuidString)
    }

    private var color: Color {
        themeManager.colors.accent
    }

    private func commitEdit() {
        let trimmed = editedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != item.text else {
            isEditing = false
            return
        }
        isEditing = false
        onEdit?(trimmed)
    }
}


struct ChecklistDeleteButton: View {
    let item: ChecklistItem
    let onDelete: () -> Void
    @State private var confirming = false

    var body: some View {
        Button {
            if item.priority == .p4 { confirming = true } else { onDelete() }
        } label: {
            Image(systemName: "trash")
        }
        .buttonStyle(.plain)
        .help(item.priority == .p4 ? "Remove Daily task from every checklist" : "Delete")
        .confirmationDialog("Remove “\(item.text)” from every day’s checklist?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Remove Daily Task", role: .destructive, action: onDelete)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Its checkmarks will be removed. Existing planner blocks will stay on their scheduled dates.")
        }
    }
}

private struct ChecklistPriorityDropTarget: ViewModifier {
    let priority: ChecklistItem.Priority
    let store: DataStore
    let date: Date
    let accentColor: Color

    @State private var isTargeted = false

    func body(content: Content) -> some View {
        content
            .dropDestination(for: String.self) { identifiers, _ in
                guard let id = identifiers.compactMap({ UUID(uuidString: $0) }).first else { return false }
                return store.moveChecklistItem(id: id, to: priority, on: date)
            } isTargeted: { isTargeted = $0 }
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(isTargeted ? accentColor : .clear, lineWidth: isTargeted ? 2 : 0)
                    .allowsHitTesting(false)
            }
    }
}

extension View {
    func checklistPriorityDropTarget(
        _ priority: ChecklistItem.Priority,
        store: DataStore,
        date: Date = Date(),
        accentColor: Color
    ) -> some View {
        modifier(ChecklistPriorityDropTarget(priority: priority, store: store, date: date, accentColor: accentColor))
    }
}

// MARK: - Daily Goal Row (with edit + delete)

struct DailyGoalRow: View {
    @EnvironmentObject var themeManager: ThemeManager
    let goal: DailyGoal
    let onToggle: () -> Void
    var onDelete: (() -> Void)?
    var onEdit: ((String) -> Void)?

    @State private var isEditing = false
    @State private var editedText = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onToggle) {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 3)
                            .stroke(
                                goal.isChecked ? color : themeManager.colors.textMuted,
                                lineWidth: 1.5
                            )
                            .frame(width: 18, height: 18)
                            .background(
                                goal.isChecked ? color.opacity(0.15) : Color.clear
                            )

                        if goal.isChecked {
                            Image(systemName: "checkmark")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(color)
                        }
                    }

                    if isEditing {
                        TextField("Goal text", text: $editedText)
                            .textFieldStyle(.plain)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(themeManager.colors.textPrimary)
                            .focused($isFocused)
                            .onSubmit { commitEdit() }
                            .onAppear {
                                editedText = goal.text
                                isFocused = true
                            }
                    } else {
                        Text(goal.text)
                            .font(.system(size: 13, weight: goal.isChecked ? .regular : .medium))
                            .foregroundColor(
                                goal.isChecked ? themeManager.colors.textMuted : themeManager.colors.textPrimary
                            )
                            .strikethrough(goal.isChecked, color: themeManager.colors.textMuted)
                    }

                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if onEdit != nil {
                Button(action: {
                    if isEditing {
                        commitEdit()
                    } else {
                        editedText = goal.text
                        isEditing = true
                        isFocused = true
                    }
                }) {
                    Image(systemName: isEditing ? "checkmark.circle" : "pencil")
                        .font(.system(size: 12))
                        .foregroundColor(isEditing ? color : themeManager.colors.textMuted)
                }
                .buttonStyle(.plain)
                .help(isEditing ? "Save" : "Edit")
            }

            if onDelete != nil {
                Button(action: { onDelete?() }) {
                    Image(systemName: "trash")
                        .font(.system(size: 12))
                        .foregroundColor(themeManager.colors.textMuted.opacity(0.7))
                }
                .buttonStyle(.plain)
                .help("Delete")
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 4)
    }

    private var color: Color {
        themeManager.colors.accent
    }

    private func commitEdit() {
        let trimmed = editedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != goal.text else {
            isEditing = false
            return
        }
        isEditing = false
        onEdit?(trimmed)
    }
}
