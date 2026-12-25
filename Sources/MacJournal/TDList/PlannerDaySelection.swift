import AppKit
import SwiftUI

struct PlannerDaySelection {
    var selectedDate: Date
    private var observedDay: Date

    init(now: Date = Date(), calendar: Calendar = .current) {
        let day = calendar.startOfDay(for: now)
        selectedDate = day
        observedDay = day
    }

    // Navigation stays put within a day; midnight or resuming on another day resets to today.
    @discardableResult
    mutating func refresh(now: Date = Date(), calendar: Calendar = .current) -> Bool {
        let day = calendar.startOfDay(for: now)
        guard day != observedDay else { return false }
        observedDay = day
        selectedDate = day
        return true
    }
}

extension View {
    func onLocalDayRefresh(perform action: @escaping () -> Void) -> some View {
        onAppear(perform: action)
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in action() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in action() }
            .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)) { _ in action() }
            .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in action() }
    }
}
