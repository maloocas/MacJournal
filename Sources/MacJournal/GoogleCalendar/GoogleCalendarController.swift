import AppKit
import Combine
import CryptoKit
import Foundation

@MainActor
final class GoogleCalendarController: ObservableObject {
    @Published private(set) var clientID: String?
    @Published private(set) var isConnected = false
    @Published private(set) var isConnecting = false
    @Published private(set) var isRefreshing = false
    @Published private(set) var needsReconnect = false
    @Published private(set) var errorMessage: String?
    @Published private var cache = CacheFile()
    private static let syncDayCount = 8 // Today and the following seven calendar dates.

    var calendars: [GoogleCalendarSource] { snapshot(on: requestedDay)?.calendars ?? [] }
    var lastSyncedAt: Date? { snapshot(on: requestedDay)?.fetchedAt }

    private struct Snapshot: Codable {
        var credentialFingerprint: String
        let day: Date
        let rangeEnd: Date?
        let timeZoneIdentifier: String
        let fetchedAt: Date
        let events: [GoogleCalendarEvent]
        let calendars: [GoogleCalendarSource]?
        let accountID: String?

        func contains(_ date: Date, calendar: Calendar) -> Bool {
            guard timeZoneIdentifier == calendar.timeZone.identifier, date >= day else { return false }
            return rangeEnd.map { date < $0 } ?? calendar.isDate(date, inSameDayAs: day)
        }
    }

    private struct CacheFile: Codable {
        var week: Snapshot?
        var selected: Snapshot?

        private enum CodingKeys: String, CodingKey { case week, selected }

        init(week: Snapshot? = nil, selected: Snapshot? = nil) {
            self.week = week
            self.selected = selected
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            if container.contains(.week) || container.contains(.selected) {
                week = try container.decodeIfPresent(Snapshot.self, forKey: .week)
                selected = try container.decodeIfPresent(Snapshot.self, forKey: .selected)
            } else {
                // Older releases stored one day directly at the cache root.
                week = nil
                selected = try Snapshot(from: decoder)
            }
        }
    }

    private let credentialStore: GoogleCalendarCredentialStore
    private let oauth: GoogleCalendarOAuth
    private let api: GoogleCalendarAPI
    private let plannerMirror: GoogleCalendarPlannerMirror
    private let cacheURL: URL
    private let now: () -> Date
    private var credentials: GoogleCalendarCredentials?
    private var authTask: Task<GoogleOAuthTokens, Error>?
    private var syncTask: Task<Void, Never>?
    private var operationGeneration = UUID()
    private var subscriptions: Set<AnyCancellable> = []
    private var midnightTimer: Timer?
    private var started = false
    private var plannerEvents: [PlannerEvent] = []
    private var plannerRevision = 0
    private var syncedPlannerRevision = -1
    @Published private var requestedDay: Date
    private var activeAccountID: String?
    private weak var store: DataStore?
    private var applyingRemoteChanges = false

    init(credentialStore: GoogleCalendarCredentialStore = .init(), oauth: GoogleCalendarOAuth? = nil,
         api: GoogleCalendarAPI = .init(), directory: URL? = nil, now: @escaping () -> Date = { Date() }) {
        self.credentialStore = credentialStore
        self.oauth = oauth ?? GoogleCalendarOAuth()
        self.api = api
        self.now = now
        let directory = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MacJournal/GoogleCalendar", isDirectory: true)
        cacheURL = directory.appendingPathComponent("daily-events.json")
        plannerMirror = GoogleCalendarPlannerMirror(directory: directory)
        requestedDay = Calendar.current.startOfDay(for: now())
        loadSavedSignIn()
    }

    func start(store: DataStore) {
        guard !started else { return }
        started = true
        self.store = store
        store.$plannerEvents.removeDuplicates()
            .sink { [weak self] events in
                guard let self else { return }
                self.plannerEvents = events
                guard !self.applyingRemoteChanges else { return }
                self.plannerRevision += 1
                Task { await self.synchronize(force: true) }
            }
            .store(in: &subscriptions)
        let systemNotifications: [Notification.Name] = [
            .NSCalendarDayChanged, .NSSystemTimeZoneDidChange, NSApplication.didBecomeActiveNotification
        ]
        for name in systemNotifications {
            NotificationCenter.default.publisher(for: name)
                .sink { [weak self] _ in
                    Task { @MainActor in
                        self?.scheduleMidnight()
                        await self?.synchronize()
                    }
                }
                .store(in: &subscriptions)
        }
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .sink { [weak self] _ in
                Task { @MainActor in
                    self?.scheduleMidnight()
                    await self?.synchronize()
                }
            }
            .store(in: &subscriptions)
        scheduleMidnight()
        Task { await synchronize() }
    }

    func loadSavedSignIn() {
        do {
            let saved = try credentialStore.load()
            credentials = saved
            clientID = saved?.client.clientID
            isConnected = saved?.tokens != nil
            needsReconnect = saved?.tokens.map { !$0.canSyncMacJournal } ?? false
            errorMessage = needsReconnect ? GoogleCalendarOAuthError.insufficientScopes.localizedDescription : nil
            try plannerMirror.load()
            loadCache()
        } catch {
            errorMessage = "Could not load Google sign-in or planner sync state: \(error.localizedDescription)."
        }
    }

    func importClient(from url: URL) {
        do {
            let data = try Data(contentsOf: url)
            let client = try GoogleOAuthClient.fromDesktopJSON(data)
            let newCredentials = GoogleCalendarCredentials(client: client)
            cancelOperations()
            try credentialStore.save(newCredentials)
            credentials = newCredentials
            clientID = client.clientID
            isConnected = false
            needsReconnect = false
            errorMessage = nil
            try clearCache()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func connect() async {
        guard !isConnecting, let client = credentials?.client else { return }
        cancelOperations()
        let generation = operationGeneration
        isConnecting = true
        errorMessage = nil
        let task = Task { try await oauth.authorize(client: client) }
        authTask = task
        do {
            let tokens = try await task.value
            guard generation == operationGeneration, !Task.isCancelled else { return }
            let saved = GoogleCalendarCredentials(client: client, tokens: tokens)
            try credentialStore.save(saved)
            credentials = saved
            isConnected = true
            needsReconnect = false
            try clearCache()
        } catch {
            if generation == operationGeneration, !(error is CancellationError) {
                errorMessage = error.localizedDescription
            }
        }
        guard generation == operationGeneration else { return }
        authTask = nil
        isConnecting = false
        if isConnected { await synchronize(force: true) }
    }

    func cancelConnection() {
        cancelOperations()
    }

    func disconnect() {
        cancelOperations()
        do {
            try credentialStore.delete()
            credentials = nil
            clientID = nil
            isConnected = false
            needsReconnect = false
            errorMessage = nil
            try clearCache()
        } catch {
            errorMessage = "Could not finish disconnecting Google Calendar: \(error.localizedDescription)"
        }
    }

    // Shares an in-flight refresh. It never launches the authorization browser.
    func synchronize(force: Bool = false, on day: Date? = nil) async {
        let calendar = Calendar.current
        if let day, !calendar.isDate(requestedDay, inSameDayAs: day) { requestedDay = calendar.startOfDay(for: day) }
        guard started else { return }
        if let syncTask { await syncTask.value; return }
        guard !isConnecting, !needsReconnect, let saved = credentials, saved.tokens != nil else { return }
        let selectedDay = requestedDay
        let rangeStart = calendar.startOfDay(for: now())
        guard let rangeEnd = calendar.date(byAdding: .day, value: Self.syncDayCount, to: rangeStart) else { return }
        let revision = plannerRevision
        let weekIsCurrent = cache.week.map {
            $0.day == rangeStart && $0.rangeEnd == rangeEnd && $0.timeZoneIdentifier == calendar.timeZone.identifier
        } ?? false
        let weekNeeded = force || syncedPlannerRevision != revision || !weekIsCurrent
        let selectionIsInWeek = selectedDay >= rangeStart && selectedDay < rangeEnd
        let selectedIsCurrent = cache.selected?.contains(selectedDay, calendar: calendar) == true
        let selectedNeeded = !selectionIsInWeek && (force || !selectedIsCurrent)
        if !weekNeeded && !selectedNeeded { return }

        let generation = operationGeneration
        isRefreshing = true
        errorMessage = nil
        let task = Task<Void, Never> { [weak self] in
            guard let self else { return }
            await self.performSync(saved: saved, day: rangeStart, rangeEnd: rangeEnd, selectedDay: selectedDay,
                                   needsWeek: weekNeeded, needsSelected: selectedNeeded,
                                   calendar: calendar, generation: generation)
            guard generation == self.operationGeneration else { return }
            self.syncTask = nil
            self.isRefreshing = false
            let currentCalendar = Calendar.current
            if !self.needsReconnect, revision != self.plannerRevision || self.requestedDay != selectedDay
                || currentCalendar.startOfDay(for: self.now()) != rangeStart || currentCalendar.timeZone != calendar.timeZone {
                await self.synchronize()
            }
        }
        syncTask = task
        await task.value
    }

    func events(on day: Date) -> [GoogleCalendarEvent] {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: day)
        guard let nextDay = calendar.date(byAdding: .day, value: 1, to: start) else { return [] }
        guard let candidate = snapshot(on: start, calendar: calendar) else { return [] }
        return candidate.events.filter {
            $0.start < nextDay && $0.end > start
                && !plannerMirror.hides($0, accountID: candidate.accountID, localEvents: plannerEvents)
        }
    }

    private func snapshot(on day: Date, calendar: Calendar = .current) -> Snapshot? {
        if let week = cache.week, week.contains(day, calendar: calendar) { return week }
        if let selected = cache.selected, selected.contains(day, calendar: calendar) { return selected }
        return nil
    }

    private func performSync(saved: GoogleCalendarCredentials, day: Date, rangeEnd: Date, selectedDay: Date,
                             needsWeek: Bool, needsSelected: Bool,
                             calendar: Calendar, generation: UUID) async {
        guard var tokens = saved.tokens else { return }
        guard tokens.canSyncMacJournal else {
            needsReconnect = true
            errorMessage = GoogleCalendarOAuthError.insufficientScopes.localizedDescription
            return
        }
        let revision = plannerRevision
        let localEvents = plannerEvents
        do {
            if tokens.expiresAt <= now().addingTimeInterval(60) {
                tokens = try await oauth.refresh(tokens: tokens, client: saved.client)
                try Task.checkCancellation()
                guard generation == operationGeneration else { return }
                try persistTokens(tokens, client: saved.client)
            }
            do {
                try await fetchAndApply(tokens: tokens, weekDay: day, weekEnd: rangeEnd,
                                        selectedDay: selectedDay, needsWeek: needsWeek, needsSelected: needsSelected,
                                        localEvents: localEvents, calendar: calendar, revision: revision,
                                        generation: generation)
            } catch let error as GoogleCalendarAPIError where error.isUnauthorized {
                tokens = try await oauth.refresh(tokens: tokens, client: saved.client)
                try Task.checkCancellation()
                guard generation == operationGeneration else { return }
                try persistTokens(tokens, client: saved.client)
                try await fetchAndApply(tokens: tokens, weekDay: day, weekEnd: rangeEnd,
                                        selectedDay: selectedDay, needsWeek: needsWeek, needsSelected: needsSelected,
                                        localEvents: localEvents, calendar: calendar, revision: revision,
                                        generation: generation)
            }
        } catch {
            guard generation == operationGeneration, !(error is CancellationError) else { return }
            if let oauthError = error as? GoogleCalendarOAuthError, oauthError.requiresReconnect {
                needsReconnect = true
            }
            if let apiError = error as? GoogleCalendarAPIError, apiError.isUnauthorized || apiError.requiresReconnect {
                needsReconnect = true
            }
            errorMessage = error.localizedDescription
        }
    }

    private func fetchAndApply(tokens: GoogleOAuthTokens,
                               weekDay: Date, weekEnd: Date, selectedDay: Date,
                               needsWeek: Bool, needsSelected: Bool,
                               localEvents: [PlannerEvent], calendar: Calendar, revision: Int,
                               generation: UUID) async throws {
        if needsWeek {
            try await mirrorPlannerEvents(localEvents, accessToken: tokens.accessToken, generation: generation)
            let fetched = try await api.fetchDays(accessToken: tokens.accessToken, startingAt: weekDay,
                                                  count: Self.syncDayCount, calendar: calendar)
            try checkOperation(generation)
            let updated = Snapshot(credentialFingerprint: fingerprint(tokens), day: weekDay, rangeEnd: weekEnd,
                                   timeZoneIdentifier: calendar.timeZone.identifier, fetchedAt: now(),
                                   events: fetched.events, calendars: fetched.calendars, accountID: activeAccountID)
            try saveCache(CacheFile(week: updated, selected: cache.selected))
            syncedPlannerRevision = revision
        }
        if needsSelected {
            let fetched = try await api.fetchDay(accessToken: tokens.accessToken, day: selectedDay, calendar: calendar)
            try checkOperation(generation)
            let updated = Snapshot(credentialFingerprint: fingerprint(tokens), day: calendar.startOfDay(for: selectedDay),
                                   rangeEnd: nil, timeZoneIdentifier: calendar.timeZone.identifier,
                                   fetchedAt: now(), events: fetched.events, calendars: fetched.calendars,
                                   accountID: activeAccountID)
            try saveCache(CacheFile(week: cache.week, selected: updated))
        }
    }

    private func mirrorPlannerEvents(_ localEvents: [PlannerEvent], accessToken: String, generation: UUID) async throws {
        let primaryID = try await api.accountID(accessToken: accessToken)
        try checkOperation(generation)
        guard let clientID else { throw GoogleCalendarOAuthError.invalidClientConfiguration }
        let accountID = clientID + "\u{0}" + primaryID
        activeAccountID = accountID
        _ = try await plannerMirror.synchronize(events: localEvents, accountID: accountID,
                                                api: api, accessToken: accessToken,
                                                applyRemote: applyRemotePlannerEvent) {
            try self.checkOperation(generation)
        }
    }

    private func applyRemotePlannerEvent(_ expected: PlannerEvent, _ updated: PlannerEvent?) -> Bool {
        guard let store, let current = store.plannerEvents.first(where: { $0.id == expected.id }),
              current == expected else { return false }
        applyingRemoteChanges = true
        defer { applyingRemoteChanges = false }
        if let updated {
            if store.replacePlannerEvent(updated) { plannerRevision += 1 }
        } else {
            store.deletePlannerEvent(id: expected.id)
        }
        return true
    }

    private func checkOperation(_ generation: UUID) throws {
        try Task.checkCancellation()
        guard generation == operationGeneration else { throw CancellationError() }
    }

    private func persistTokens(_ tokens: GoogleOAuthTokens, client: GoogleOAuthClient) throws {
        let saved = GoogleCalendarCredentials(client: client, tokens: tokens)
        try credentialStore.save(saved)
        credentials = saved
        // A rotated token is still the same account; keep the existing offline snapshot usable.
        let tokenFingerprint = fingerprint(tokens)
        guard cache.week.map({ $0.credentialFingerprint != tokenFingerprint }) == true
                || cache.selected.map({ $0.credentialFingerprint != tokenFingerprint }) == true else { return }
        var updated = cache
        updated.week?.credentialFingerprint = tokenFingerprint
        updated.selected?.credentialFingerprint = tokenFingerprint
        try saveCache(updated)
    }

    private func fingerprint(_ tokens: GoogleOAuthTokens) -> String {
        SHA256.hash(data: Data(tokens.refreshToken.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private func loadCache() {
        cache = CacheFile()
        guard let tokens = credentials?.tokens else { return }
        do {
            guard FileManager.default.fileExists(atPath: cacheURL.path) else { return }
            var saved = try JSONDecoder().decode(CacheFile.self, from: Data(contentsOf: cacheURL))
            let tokenFingerprint = fingerprint(tokens)
            if saved.week?.credentialFingerprint != tokenFingerprint { saved.week = nil }
            if saved.selected?.credentialFingerprint != tokenFingerprint { saved.selected = nil }
            cache = saved
            activeAccountID = (saved.week ?? saved.selected)?.accountID
        } catch {
            errorMessage = "Could not read cached Google events: \(error.localizedDescription). Refresh to fetch them again."
        }
    }

    private func saveCache(_ updated: CacheFile) throws {
        try FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(updated).write(to: cacheURL, options: [.atomic])
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: cacheURL.path)
        cache = updated
    }

    private func clearCache() throws {
        cache = CacheFile()
        activeAccountID = nil
        syncedPlannerRevision = -1
        if FileManager.default.fileExists(atPath: cacheURL.path) {
            try FileManager.default.removeItem(at: cacheURL)
        }
    }

    private func cancelOperations() {
        operationGeneration = UUID()
        authTask?.cancel()
        authTask = nil
        oauth.cancel()
        syncTask?.cancel()
        syncTask = nil
        isConnecting = false
        isRefreshing = false
    }

    private func scheduleMidnight() {
        midnightTimer?.invalidate()
        let calendar = Calendar.current
        let current = now()
        guard let nextDay = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: current)) else { return }
        let fireDate = Date(timeIntervalSinceNow: nextDay.timeIntervalSince(current))
        let timer = Timer(fire: fireDate, interval: 0, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.scheduleMidnight()
                await self.synchronize(on: self.now())
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        midnightTimer = timer
    }
}
