import SwiftUI

struct TaskDurationField: View {
    @EnvironmentObject var themeManager: ThemeManager
    @Binding var minutes: Int
    @State private var text = ""
    @FocusState private var isFocused: Bool

    private var trimmedText: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isValid: Bool {
        Int(trimmedText).map { $0 > 0 } ?? false
    }

    var body: some View {
        HStack(spacing: 4) {
            TextField("30", text: $text)
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .frame(width: 54)
                .focused($isFocused)
                .accessibilityLabel("Duration in minutes")
                .onChange(of: text) { _ in
                    guard let value = Int(trimmedText), value > 0 else { return }
                    if minutes != value { minutes = value }
                }
                .onSubmit {
                    text = String(minutes)
                    isFocused = false
                }
                .onChange(of: isFocused) { focused in
                    if !focused { text = String(minutes) }
                }

            Text("min")
                .foregroundColor(themeManager.colors.textMuted)
        }
        .font(.system(size: 12))
        .foregroundColor(isValid ? themeManager.colors.textPrimary : .red)
        .fixedSize(horizontal: true, vertical: false)
        .help("Duration in whole minutes (greater than zero). Tasks default to 30 minutes.")
        .onAppear { text = String(minutes) }
        .onChange(of: minutes) { value in
            if !isFocused || Int(trimmedText) != value {
                text = String(value)
            }
        }
    }
}
