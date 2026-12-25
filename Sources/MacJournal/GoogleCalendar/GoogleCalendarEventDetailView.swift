import SwiftUI

struct GoogleCalendarEventDetailView: View {
    @EnvironmentObject private var themeManager: ThemeManager
    let event: GoogleCalendarEvent

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Google Calendar · imported event (locked)", systemImage: "lock.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(themeManager.colors.textSecondary)
            Text(event.title).font(.headline).textSelection(.enabled)
            Label(event.calendarName, systemImage: "calendar")
                .font(.system(size: 11))
                .foregroundColor(themeManager.colors.textSecondary)
            if event.isAllDay {
                Text("All-day event")
                Text("\(event.start.formatted(date: .abbreviated, time: .omitted)) – \(event.end.addingTimeInterval(-1).formatted(date: .abbreviated, time: .omitted))")
            } else {
                Text("\(event.start.formatted(date: .abbreviated, time: .shortened)) – \(event.end.formatted(date: .abbreviated, time: .shortened))")
            }
            if let location = event.location, !location.isEmpty {
                Label(location, systemImage: "mappin")
                    .textSelection(.enabled)
            }
            if let details = event.details, !details.isEmpty {
                ScrollView { Text(details).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                    .frame(maxHeight: 160)
            }
            if let link = event.htmlLink, link.scheme == "https", let host = link.host,
               host == "calendar.google.com" || host == "www.google.com" {
                Link("Open in Google Calendar", destination: link)
            }
            Text("Imported events remain locked, including events in MacJournal’s calendar. Changes made in Google Calendar appear after Refresh.")
                .font(.caption)
                .foregroundColor(themeManager.colors.textSecondary)
        }
        .font(.system(size: 12))
        .foregroundColor(themeManager.colors.textPrimary)
        .padding(18)
        .frame(width: 330)
        .fixedSize(horizontal: false, vertical: true)
        .background(themeManager.colors.surface)
    }
}
