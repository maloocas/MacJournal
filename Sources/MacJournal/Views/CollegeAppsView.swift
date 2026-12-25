import SwiftUI

struct CollegeAppsView: View {
    @EnvironmentObject private var store: DataStore
    @EnvironmentObject private var themeManager: ThemeManager
    @State private var selectedPlan: PlanSection = .current
    @State private var showChat = false

    private enum PlanSection: String, CaseIterable {
        case current = "Current"
        case goal = "Goal"
    }

    private var profile: Binding<CollegeApplicationProfile> {
        selectedPlan == .current ? $store.collegeApps.current : $store.collegeApps.goal
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionHeader(title: "College Apps")

            HStack(spacing: 16) {
                Picker("Application plan", selection: $selectedPlan) {
                    ForEach(PlanSection.allCases, id: \.self) { section in
                        Text(section.rawValue).tag(section)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 220)

                Text("Changes save automatically")
                    .font(.system(size: 11))
                    .foregroundColor(themeManager.colors.textSecondary)
                Spacer()
                Button {
                    showChat = true
                } label: {
                    Label("AI Chat", systemImage: "bubble.left.and.bubble.right")
                }
                .tint(themeManager.colors.accent)
            }
            .padding(.horizontal)

            Text(selectedPlan == .current
                 ? "Your academics, activities, and achievements today."
                 : "What you want your application to look like when you apply.")
                .font(.system(size: 13))
                .foregroundColor(themeManager.colors.textSecondary)
                .padding(.horizontal)

            GeometryReader { geometry in
                ScrollView {
                    HStack(alignment: .top, spacing: 18) {
                        VStack(spacing: 18) {
                            academics
                            notesSection(title: "Awards", subtitle: "5 honors and achievements", notes: profile.awards, label: "Award")
                        }
                        .frame(width: (geometry.size.width - 50) * 0.38)

                        notesSection(title: "Extracurriculars", subtitle: "10 activities and commitments", notes: profile.extracurriculars, label: "Extracurricular")
                            .frame(maxWidth: .infinity)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 20)
                }
            }
            // Reset field focus when switching plans, never carry an edit into the other plan.
            .id(selectedPlan)
        }
        .padding(.top, 16)
        .background(themeManager.colors.background)
        .onChange(of: store.collegeApps) { _ in
            // Force also persists a completely cleared plan and plans with no daily logs.
            store.save(force: true)
        }
        .sheet(isPresented: $showChat) {
            CollegeAppsChatView(focusedSection: selectedPlan.rawValue)
                .environmentObject(store)
                .environmentObject(themeManager)
        }
    }

    private var academics: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeading("Academics", subtitle: "Your academic profile")
            academicField("GPA", placeholder: "Weighted / unweighted", text: profile.gpa)
            academicField("Class rank", placeholder: "Rank / class size", text: profile.classRank)
            academicField("AP count", placeholder: "Taken, taking, or planned", text: profile.apCount)
            academicField("SAT Score", placeholder: "Total and section scores", text: profile.satScore)
            academicField("Other test scores", placeholder: "ACT, AP scores, or other tests", text: profile.otherTestScores)
        }
        .padding(18)
        .background(panelBackground)
    }

    private func academicField(_ label: String, placeholder: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(themeManager.colors.textSecondary)
            TextField(placeholder, text: text, axis: .vertical)
                .lineLimit(1...4)
                .accessibilityLabel("\(selectedPlan.rawValue) \(label)")
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundColor(themeManager.colors.textPrimary)
                .padding(10)
                .background(inputBackground)
        }
    }

    private func notesSection(title: String, subtitle: String, notes: Binding<[String]>, label: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeading(title, subtitle: subtitle)
            ForEach(notes.wrappedValue.indices, id: \.self) { index in
                HStack(alignment: .top, spacing: 10) {
                    Text(String(format: "%02d", index + 1))
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundColor(themeManager.colors.accent)
                        .frame(width: 24)
                        .padding(.top, 12)
                    TextField(label == "Award" ? "Award, level, year, and details…" : "Activity, role, impact, and plans…", text: notes[index], axis: .vertical)
                        .lineLimit(3...8)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .foregroundColor(themeManager.colors.textPrimary)
                        .accessibilityLabel("\(selectedPlan.rawValue) \(label) \(index + 1)")
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(inputBackground)
                }
            }
        }
        .padding(18)
        .background(panelBackground)
    }

    private func sectionHeading(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title.uppercased())
                .font(.system(size: 12, weight: .semibold))
                .tracking(1.5)
                .foregroundColor(themeManager.colors.textPrimary)
            Text(subtitle)
                .font(.system(size: 11))
                .foregroundColor(themeManager.colors.textSecondary)
        }
        .padding(.bottom, 2)
    }

    private var panelBackground: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(themeManager.colors.surface)
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(themeManager.colors.border, lineWidth: 1))
    }

    private var inputBackground: some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(themeManager.colors.card)
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(themeManager.colors.border, lineWidth: 1))
    }
}
