import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct GoogleCalendarSettingsView: View {
    @EnvironmentObject private var calendar: GoogleCalendarController
    @EnvironmentObject private var themeManager: ThemeManager
    @State private var confirmDisconnect = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("All calendars · MacJournal calendar", systemImage: "calendar.badge.plus")
                .font(.system(size: 12, weight: .semibold))
            Text("Read events from every accessible Google calendar; imported events stay locked. MacJournal creates its own secondary calendar and syncs your local planner events there, including checklist drops. Refresh pulls Google-side edits, moves, and deletions of those events back into your planner. Local plans remain saved offline. Existing Google calendars are never adopted or changed.")
                .font(.system(size: 11))
                .foregroundColor(themeManager.colors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            if let clientID = calendar.clientID {
                Text("OAuth client: \(clientID)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(themeManager.colors.textMuted)
                    .lineLimit(2)
                    .textSelection(.enabled)
            }

            HStack {
                Button(calendar.clientID == nil ? "Import OAuth JSON…" : "Replace OAuth JSON…", action: importClient)
                    .disabled(calendar.isConnecting || calendar.isRefreshing)
                if calendar.isConnecting {
                    ProgressView().controlSize(.small)
                    Button("Cancel") { calendar.cancelConnection() }
                } else if calendar.clientID != nil, !calendar.isConnected || calendar.needsReconnect {
                    Button(calendar.needsReconnect ? "Reconnect Google" : "Connect Google Calendar") {
                        Task { await calendar.connect() }
                    }
                    .disabled(calendar.isRefreshing)
                }
            }
            .font(.system(size: 11))

            if calendar.isConnected {
                HStack {
                    Label(calendar.needsReconnect ? "Reconnect required" : "Connected", systemImage: calendar.needsReconnect ? "exclamationmark.triangle" : "checkmark.circle")
                        .foregroundColor(calendar.needsReconnect ? .orange : .green)
                    Spacer()
                    if calendar.isRefreshing { ProgressView().controlSize(.small) }
                    Button("Refresh") { Task { await calendar.synchronize(force: true) } }
                        .disabled(calendar.isRefreshing || calendar.isConnecting || calendar.needsReconnect)
                    Button("Disconnect…") { confirmDisconnect = true }
                }
                .font(.system(size: 11))
            }
            if let lastSync = calendar.lastSyncedAt {
                Text("Last synced: \(lastSync.formatted(date: .abbreviated, time: .shortened))")
                    .font(.system(size: 10))
                    .foregroundColor(themeManager.colors.textSecondary)
                Text("Syncs today and the next seven days · \(calendar.calendars.count) calendars")
                    .font(.system(size: 10))
                    .foregroundColor(themeManager.colors.textSecondary)
            }
            if !calendar.calendars.isEmpty {
                DisclosureGroup("Imported calendars (\(calendar.calendars.count))") {
                    ForEach(calendar.calendars) { source in
                        Text(source.name)
                            .font(.system(size: 11))
                            .textSelection(.enabled)
                    }
                }
                .font(.system(size: 11))
            }
            if let error = calendar.errorMessage {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundColor(.orange)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                if calendar.clientID == nil {
                    Button("Retry saved sign-in") {
                        calendar.loadSavedSignIn()
                        Task { await calendar.synchronize() }
                    }
                    .font(.system(size: 11))
                }
            }

            DisclosureGroup("One-time Google setup") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("1. Enable Google Calendar API in your Google Cloud project.\n2. Under Google Auth Platform → Data Access, add https://www.googleapis.com/auth/calendar.events.readonly, https://www.googleapis.com/auth/calendar.calendarlist.readonly, and https://www.googleapis.com/auth/calendar.app.created. The first two allow reading all accessible calendars; calendar.app.created allows MacJournal to create its dedicated secondary calendar and manage events only on calendars it creates. No broad write scope is requested.\n3. Use a Desktop app OAuth client and import its JSON here.\n4. Connect (or Reconnect Google once for an existing setup), approving all three permissions. No new JSON is needed when upgrading an existing connection.")
                    Text("MacJournal creates a dedicated secondary calendar; it never adopts an existing calendar just because it has the same name. All local planner events, including checklist drops, sync both ways: Refresh pulls Google-side changes to those events, including moves to another date and deletions. Pending local edits win edit conflicts; remote deletion wins over a stale local edit. Non-app imported events are locked, even inside the MacJournal calendar.")
                    Text("For sign-in to persist long-term, publish the OAuth consent app to In production. External apps left in Testing generally get refresh tokens that expire after 7 days. Revoked grants or Google security changes can still require reconnection.")
                    Link("Enable Calendar API", destination: URL(string: "https://console.cloud.google.com/apis/library/calendar-json.googleapis.com")!)
                    Link("Google Auth Platform", destination: URL(string: "https://console.cloud.google.com/auth/overview")!)
                }
                .font(.system(size: 11))
                .foregroundColor(themeManager.colors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 5)
            }
            .font(.system(size: 11))
        }
        .foregroundColor(themeManager.colors.textPrimary)
        .confirmationDialog("Disconnect Google Calendar?", isPresented: $confirmDisconnect, titleVisibility: .visible) {
            Button("Disconnect and Remove Setup", role: .destructive) { calendar.disconnect() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Removes this app’s saved sign-in, OAuth configuration, and cached Google events. Your Google calendar and local planner events are unchanged.")
        }
    }

    private func importClient() {
        let panel = NSOpenPanel()
        panel.title = "Import Google Desktop OAuth Client JSON"
        panel.allowedContentTypes = [.json]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        calendar.importClient(from: url)
    }
}
