import SwiftUI

struct CollegeAppsChatView: View {
    @EnvironmentObject private var store: DataStore
    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""
    @State private var showClearConfirmation = false
    let focusedSection: String

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            conversation
            composer
        }
        .frame(width: 700, height: 700)
        .background(themeManager.colors.background)
        .confirmationDialog("Clear this conversation? Your Current and Goal notes will not change.", isPresented: $showClearConfirmation) {
            Button("Clear Conversation", role: .destructive) { store.clearCollegeAppsChat() }
            Button("Cancel", role: .cancel) { }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("College Apps AI Chat", systemImage: "bubble.left.and.bubble.right")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(themeManager.colors.textPrimary)
                Spacer()
                Button("New Chat") { showClearConfirmation = true }
                    .disabled(store.collegeAppsChatMessages.isEmpty)
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            Text("Context: Current + Goal • Viewing \(focusedSection) • \(store.config.llmConfig.model)")
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(themeManager.colors.accent)
            Text("Sending shares both profiles and this conversation with DeepSeek using your saved API key. Other journal data is not included. Profile edits are picked up with each message.")
                .font(.system(size: 11))
                .foregroundColor(themeManager.colors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
    }

    private var conversation: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    if store.collegeAppsChatMessages.isEmpty {
                        emptyConversation
                    }
                    ForEach(store.collegeAppsChatMessages) { message in
                        messageBubble(message)
                    }
                    if store.isCollegeAppsChatResponding {
                        HStack(spacing: 10) {
                            ProgressView().controlSize(.small)
                            Text("DeepSeek is thinking…")
                                .font(.system(size: 12))
                                .foregroundColor(themeManager.colors.textSecondary)
                        }
                        .padding(.vertical, 8)
                    }
                    Color.clear.frame(height: 1).id("chatBottom")
                }
                .padding(20)
            }
            .onAppear { proxy.scrollTo("chatBottom", anchor: .bottom) }
            .onChange(of: store.collegeAppsChatMessages.count) { _ in
                withAnimation { proxy.scrollTo("chatBottom", anchor: .bottom) }
            }
            .onChange(of: store.isCollegeAppsChatResponding) { _ in
                proxy.scrollTo("chatBottom", anchor: .bottom)
            }
        }
    }

    private var emptyConversation: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Plan your next steps")
                .font(.system(size: 20, weight: .semibold))
                .foregroundColor(themeManager.colors.textPrimary)
            Text("Ask about your academics, extracurriculars, awards, or the gap between where you are and where you want to be.")
                .font(.system(size: 13))
                .foregroundColor(themeManager.colors.textSecondary)
            ForEach(["Compare my Current and Goal profiles.", "What should I focus on next?", "Help improve my extracurricular descriptions."], id: \.self) { suggestion in
                Button(suggestion) { draft = suggestion }
                    .buttonStyle(.plain)
                    .foregroundColor(themeManager.colors.accent)
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 8).fill(themeManager.colors.surface))
            }
        }
        .padding(.vertical, 16)
    }

    private func messageBubble(_ message: CollegeAppsChatMessage) -> some View {
        HStack(alignment: .top) {
            if message.role == .user { Spacer(minLength: 50) }
            VStack(alignment: .leading, spacing: 7) {
                Text(message.role == .user ? "YOU" : "DEEPSEEK")
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(1)
                    .foregroundColor(themeManager.colors.accent)
                Text(message.role == .assistant
                     ? (try? AttributedString(markdown: message.content, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(message.content)
                     : AttributedString(message.content))
                    .font(.system(size: 13))
                    .foregroundColor(themeManager.colors.textPrimary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 12).fill(message.role == .user ? themeManager.colors.accentDim : themeManager.colors.surface))
            if message.role == .assistant { Spacer(minLength: 20) }
        }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let error = store.collegeAppsChatError {
                Text(error)
                    .font(.system(size: 12))
                    .foregroundColor(.red)
                    .textSelection(.enabled)
            }
            if store.config.llmConfig.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text("Add your DeepSeek API key in Settings to chat. The Morning Briefing toggle does not need to be enabled.")
                    .font(.system(size: 12))
                    .foregroundColor(themeManager.colors.textSecondary)
            }
            TextField("Ask about your college application…", text: $draft, axis: .vertical)
                .lineLimit(2...5)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundColor(themeManager.colors.textPrimary)
                .accessibilityLabel("College Apps chat message")
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 10).fill(themeManager.colors.card))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(themeManager.colors.border, lineWidth: 1))
            HStack {
                Text("⌘Return to send • Return for a new line")
                    .font(.system(size: 10))
                    .foregroundColor(themeManager.colors.textSecondary)
                Spacer()
                if store.isCollegeAppsChatResponding {
                    Button("Stop") { store.cancelCollegeAppsChatReply() }
                } else {
                    Button("Send") {
                        if store.sendCollegeAppsMessage(draft, focusedSection: focusedSection) { draft = "" }
                    }
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .tint(themeManager.colors.accent)
                }
            }
        }
        .padding(20)
        .background(themeManager.colors.surface)
    }
}
