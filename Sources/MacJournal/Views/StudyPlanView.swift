import SwiftUI

struct StudyPlanView: View {
    @EnvironmentObject private var store: DataStore
    @EnvironmentObject private var themeManager: ThemeManager

    @State private var studyDate = Date()
    @State private var englishGoal = 0
    @State private var englishCompleted = 0
    @State private var mathGoal = 0
    @State private var mathCompleted = 0

    @State private var testDate = Date()
    @State private var testName = ""
    @State private var targetScore = 0.0
    @State private var actualScore = 0.0
    @State private var editingTestID: UUID?

    private let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter
    }()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                SectionHeader(title: "Study Plan")
                completedProblemSummary
                dailyEntryForm
                dailyTimeline
                practiceTestForm
                practiceTestTimeline
            }
            .padding(.vertical, 16)
        }
        .background(themeManager.colors.background)
        .onAppear(perform: loadStudyDay)
        .onChange(of: studyDate) { _ in loadStudyDay() }
    }

    private var dailyEntryForm: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("DAILY PROBLEM GOALS")
                    .font(.system(size: 12, weight: .semibold))
                    .tracking(1.5)
                    .foregroundColor(themeManager.colors.textSecondary)
                Spacer()
                DatePicker("", selection: $studyDate, displayedComponents: .date)
                    .datePickerStyle(.field)
                    .labelsHidden()
            }

            problemFields(subject: "English", goal: $englishGoal, completed: $englishCompleted)
            problemFields(subject: "Math", goal: $mathGoal, completed: $mathCompleted)

            HStack {
                Spacer()
                Button("Save Day") { saveStudyDay() }
                    .buttonStyle(AccentActionButtonStyle(colors: themeManager.colors))
            }
        }
        .padding(18)
        .background(themeManager.colors.surface)
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(themeManager.colors.border, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.horizontal)
    }

    private var dailyTimeline: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("Daily Timeline")
            if store.studyDays.isEmpty {
                emptyState("Daily study goals and completed problems will appear here.")
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(store.studyDays) { day in
                        studyDayCard(day)
                    }
                }
            }
        }
        .padding(.horizontal)
    }

    private var practiceTestForm: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(editingTestID == nil ? "LOG A PRACTICE TEST" : "EDIT PRACTICE TEST")
                    .font(.system(size: 12, weight: .semibold))
                    .tracking(1.5)
                    .foregroundColor(themeManager.colors.textSecondary)
                Spacer()
                DatePicker("", selection: $testDate, displayedComponents: .date)
                    .datePickerStyle(.field)
                    .labelsHidden()
            }

            inputField(label: "Test name", placeholder: "e.g. Practice Test 1", text: $testName)
            HStack(spacing: 12) {
                inputField(label: "Target score", value: $targetScore)
                inputField(label: "Actual score", value: $actualScore)
            }

            HStack {
                if editingTestID != nil {
                    Button("Cancel") { resetTestForm() }
                        .buttonStyle(SubtleActionButtonStyle(colors: themeManager.colors))
                }
                Spacer()
                Button(editingTestID == nil ? "Save Test" : "Update Test") { savePracticeTest() }
                    .buttonStyle(AccentActionButtonStyle(colors: themeManager.colors))
                    .disabled(testName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(18)
        .background(themeManager.colors.surface)
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(themeManager.colors.border, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.horizontal)
    }

    private var practiceTestTimeline: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("Practice Tests")
            if store.practiceTests.isEmpty {
                emptyState("Practice test scores will appear here when logged.")
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(store.practiceTests) { test in
                        practiceTestCard(test)
                    }
                }
            }
        }
        .padding(.horizontal)
    }

    private var completedProblemSummary: some View {
        let totals = store.studyDays.reduce(into: (english: 0, math: 0)) { result, day in
            result.english += day.englishCompleted
            result.math += day.mathCompleted
        }
        return HStack(spacing: 10) {
            totalCard(label: "TOTAL COMPLETED", value: totals.english + totals.math)
            totalCard(label: "ENGLISH", value: totals.english)
            totalCard(label: "MATH", value: totals.math)
        }
        .padding(.horizontal)
    }

    private func totalCard(label: String, value: Int) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(label)
                .font(.system(size: 9, weight: .medium))
                .tracking(1)
                .foregroundColor(themeManager.colors.textMuted)
            Text(value.formatted())
                .font(.system(size: 20, weight: .semibold, design: .rounded))
                .foregroundColor(themeManager.colors.textPrimary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(themeManager.colors.surface)
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(themeManager.colors.border, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func problemFields(subject: String, goal: Binding<Int>, completed: Binding<Int>) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(subject)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(themeManager.colors.textPrimary)
            HStack(spacing: 12) {
                inputField(label: "Problem goal", value: goal)
                inputField(label: "Completed", value: completed)
            }
        }
    }

    private func inputField(label: String, value: Binding<Int>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(themeManager.colors.textMuted)
            TextField("0", value: value, format: .number)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundColor(themeManager.colors.textPrimary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(themeManager.colors.card)
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(themeManager.colors.border, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private func inputField(label: String, placeholder: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(themeManager.colors.textMuted)
            TextField(placeholder, text: text)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundColor(themeManager.colors.textPrimary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(themeManager.colors.card)
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(themeManager.colors.border, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private func inputField(label: String, value: Binding<Double>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(themeManager.colors.textMuted)
            TextField("0", value: value, format: .number)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundColor(themeManager.colors.textPrimary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(themeManager.colors.card)
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(themeManager.colors.border, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private func studyDayCard(_ day: StudyDayRecord) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(dateFormatter.string(from: day.date))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(themeManager.colors.textPrimary)
                    Text("DAILY STUDY")
                        .font(.system(size: 9, weight: .medium))
                        .tracking(1.2)
                        .foregroundColor(themeManager.colors.textMuted)
                }
                Spacer()
                Button("Edit") { selectStudyDay(day) }
                    .buttonStyle(SubtleActionButtonStyle(colors: themeManager.colors))
                Button {
                    store.deleteStudyDay(id: day.id)
                    if Calendar.current.isDate(studyDate, inSameDayAs: day.date) {
                        resetStudyForm()
                    }
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11))
                        .foregroundColor(themeManager.colors.textMuted)
                        .padding(8)
                }
                .buttonStyle(.plain)
                .help("Delete daily record")
            }
            progressRow(title: "English", completed: day.englishCompleted, goal: day.englishGoal)
            progressRow(title: "Math", completed: day.mathCompleted, goal: day.mathGoal)
        }
        .padding(16)
        .background(themeManager.colors.surface)
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(themeManager.colors.border, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func progressRow(title: String, completed: Int, goal: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(themeManager.colors.textSecondary)
                Spacer()
                Text("\(completed) / \(goal) problems")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundColor(themeManager.colors.textPrimary)
            }
            ProgressView(value: goal > 0 ? min(Double(completed) / Double(goal), 1) : 0)
                .tint(themeManager.colors.accent)
        }
    }

    private func practiceTestCard(_ test: PracticeTestRecord) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(test.name)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(themeManager.colors.textPrimary)
                    Text(dateFormatter.string(from: test.date))
                        .font(.system(size: 11))
                        .foregroundColor(themeManager.colors.textMuted)
                }
                Spacer()
                Button("Edit") { editPracticeTest(test) }
                    .buttonStyle(SubtleActionButtonStyle(colors: themeManager.colors))
                Button {
                    store.deletePracticeTest(id: test.id)
                    if editingTestID == test.id { resetTestForm() }
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11))
                        .foregroundColor(themeManager.colors.textMuted)
                        .padding(8)
                }
                .buttonStyle(.plain)
                .help("Delete practice test")
            }
            HStack(spacing: 12) {
                scoreValue(label: "TARGET", value: test.targetScore)
                scoreValue(label: "ACTUAL", value: test.actualScore)
            }
        }
        .padding(16)
        .background(themeManager.colors.surface)
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(themeManager.colors.border, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func scoreValue(label: String, value: Double) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 9, weight: .medium))
                .tracking(1)
                .foregroundColor(themeManager.colors.textMuted)
            Text(value.formatted(.number))
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .foregroundColor(themeManager.colors.textPrimary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(themeManager.colors.card)
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: 12, weight: .semibold))
            .tracking(1.5)
            .foregroundColor(themeManager.colors.textSecondary)
            .padding(.horizontal, 2)
    }

    private func emptyState(_ message: String) -> some View {
        Text(message)
            .font(.system(size: 12))
            .foregroundColor(themeManager.colors.textMuted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .background(themeManager.colors.surface)
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(themeManager.colors.border, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func loadStudyDay() {
        guard let day = store.studyDay(for: studyDate) else {
            resetStudyForm()
            return
        }
        englishGoal = day.englishGoal
        englishCompleted = day.englishCompleted
        mathGoal = day.mathGoal
        mathCompleted = day.mathCompleted
    }

    private func saveStudyDay() {
        let existing = store.studyDay(for: studyDate)
        store.saveStudyDay(StudyDayRecord(
            id: existing?.id ?? UUID(),
            date: studyDate,
            englishGoal: max(0, englishGoal),
            englishCompleted: max(0, englishCompleted),
            mathGoal: max(0, mathGoal),
            mathCompleted: max(0, mathCompleted)
        ))
    }

    private func selectStudyDay(_ day: StudyDayRecord) {
        studyDate = day.date
        englishGoal = day.englishGoal
        englishCompleted = day.englishCompleted
        mathGoal = day.mathGoal
        mathCompleted = day.mathCompleted
    }

    private func resetStudyForm() {
        englishGoal = 0
        englishCompleted = 0
        mathGoal = 0
        mathCompleted = 0
    }

    private func savePracticeTest() {
        let trimmedName = testName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return }
        store.savePracticeTest(PracticeTestRecord(
            id: editingTestID ?? UUID(),
            date: testDate,
            name: trimmedName,
            targetScore: max(0, targetScore),
            actualScore: max(0, actualScore)
        ))
        resetTestForm()
    }

    private func editPracticeTest(_ test: PracticeTestRecord) {
        editingTestID = test.id
        testDate = test.date
        testName = test.name
        targetScore = test.targetScore
        actualScore = test.actualScore
    }

    private func resetTestForm() {
        editingTestID = nil
        testDate = Date()
        testName = ""
        targetScore = 0
        actualScore = 0
    }
}

private struct AccentActionButtonStyle: ButtonStyle {
    let colors: ThemeColors

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .semibold))
            .textCase(.uppercase)
            .tracking(1)
            .foregroundColor(colors.background)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(colors.accent.opacity(configuration.isPressed ? 0.75 : 1))
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

private struct SubtleActionButtonStyle: ButtonStyle {
    let colors: ThemeColors

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 10, weight: .medium))
            .foregroundColor(colors.accent.opacity(configuration.isPressed ? 0.65 : 1))
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
    }
}
