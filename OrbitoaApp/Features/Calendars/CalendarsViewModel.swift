import Foundation
import Observation
import SwiftData

/// Draft payload used by `AddCalendarSheet` and `CalendarsViewModel.addCustomCalendar`.
public struct CustomCalendarDraft: Equatable, Sendable {
    public var title: String
    public var provider: CalendarProvider
    public var accountEmail: String
    public var colorHex: String
    public var isVisibleInTimeline: Bool

    public init(
        title: String = "",
        provider: CalendarProvider = .appleEventKit,
        accountEmail: String = "",
        colorHex: String = "#8B78FF",
        isVisibleInTimeline: Bool = true
    ) {
        self.title = title
        self.provider = provider
        self.accountEmail = accountEmail
        self.colorHex = colorHex
        self.isVisibleInTimeline = isVisibleInTimeline
    }
}

/// Observable coordinator for Apple EventKit, Google Calendar linking, and timeline event sync.
@Observable
@MainActor
public final class CalendarsViewModel {
    public private(set) var appleStatus: CalendarAuthorizationStatus
    public private(set) var discoveredAppleCalendars: [ExternalCalendarDescriptor] = []
    public private(set) var discoveredGoogleCalendars: [ExternalCalendarDescriptor] = []
    public var googleEmailInput: String = ""
    public private(set) var isBusy: Bool = false
    public var statusMessage: String?
    public var errorMessage: String?
    public private(set) var lastSyncSummary: CalendarSyncSummary?
    public var isShowingGoogleSheet: Bool = false
    public var isShowingAddCalendarSheet: Bool = false

    let appleClient: any AppleCalendarClientProtocol
    let googleClient: any GoogleCalendarClientProtocol
    let sharedDefaults: OrbitoaSharedDefaults
    let calendar: Calendar
    let now: @Sendable () -> Date

    public init(
        appleClient: any AppleCalendarClientProtocol = LiveAppleCalendarClient(),
        googleClient: any GoogleCalendarClientProtocol = LocalGoogleCalendarClient(),
        sharedDefaults: OrbitoaSharedDefaults = OrbitoaSharedDefaults(),
        calendar: Calendar = .current,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.appleClient = appleClient
        self.googleClient = googleClient
        self.sharedDefaults = sharedDefaults
        self.calendar = calendar
        self.now = now
        self.appleStatus = appleClient.authorizationStatus()
    }

    /// Refreshes the cached Apple EventKit authorization status.
    public func refreshAppleAuthorizationStatus() {
        appleStatus = appleClient.authorizationStatus()
    }

    /// Requests Apple Calendar full access, imports discovered feeds, and unlocks `calendarPro`.
    public func connectAppleCalendar(in context: ModelContext) async {
        errorMessage = nil
        statusMessage = nil
        isBusy = true
        defer { isBusy = false }

        do {
            let granted = try await appleClient.requestFullAccess()
            appleStatus = appleClient.authorizationStatus()
            guard granted else {
                errorMessage = "Apple Calendar access was not granted. Enable access in Settings to overlay events."
                return
            }

            let descriptors = try await appleClient.fetchCalendars()
            discoveredAppleCalendars = descriptors
            upsertConnections(from: descriptors, in: context)
            try context.save()

            if descriptors.isEmpty {
                statusMessage = "Apple Calendar access granted. No event calendars were found."
            } else {
                let noun = descriptors.count == 1 ? "calendar" : "calendars"
                statusMessage = "Connected \(descriptors.count) Apple \(noun)."
            }
        } catch let clientError as CalendarClientError {
            appleStatus = appleClient.authorizationStatus()
            errorMessage = clientError.localizedDescription
        } catch {
            appleStatus = appleClient.authorizationStatus()
            errorMessage = error.localizedDescription
        }
    }

    /// Validates `email`, connects Google Calendar feeds, and unlocks `calendarPro`.
    @discardableResult
    public func connectGoogleCalendar(email: String, in context: ModelContext) async -> Bool {
        errorMessage = nil
        statusMessage = nil

        let normalizedEmail: String
        switch AuthEmailValidator.validate(email) {
        case .success(let validEmail):
            normalizedEmail = validEmail
        case .failure(let validationError):
            errorMessage = validationError.message
            return false
        }

        isBusy = true
        defer { isBusy = false }

        do {
            let descriptors = try await googleClient.connectAccount(email: normalizedEmail)
            discoveredGoogleCalendars = descriptors
            upsertConnections(from: descriptors, in: context)
            try context.save()

            googleEmailInput = normalizedEmail
            isShowingGoogleSheet = false
            statusMessage = "Connected Google Calendar for \(normalizedEmail)."
            return true
        } catch let clientError as CalendarClientError {
            errorMessage = clientError.localizedDescription
            return false
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    /// Validates and persists a user-configured calendar feed from `AddCalendarSheet`.
    @discardableResult
    public func addCustomCalendar(draft: CustomCalendarDraft, in context: ModelContext) -> Bool {
        errorMessage = nil
        statusMessage = nil

        let trimmedTitle = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else {
            errorMessage = "Please enter a calendar name."
            return false
        }

        guard let resolvedEmail = validatedCustomAccountEmail(
            rawEmail: draft.accountEmail,
            provider: draft.provider
        ) else {
            return false
        }

        let identifier = buildCustomIdentifier(
            provider: draft.provider,
            title: trimmedTitle,
            email: resolvedEmail
        )
        let existing = (try? context.fetch(FetchDescriptor<CalendarConnection>())) ?? []
        if existing.contains(where: {
            $0.provider == draft.provider && $0.calendarIdentifier == identifier
        }) {
            errorMessage = "A calendar feed with that name and account already exists."
            return false
        }

        let normalizedHex = CalendarSyncEngine.normalizeColorHex(draft.colorHex)
        let connection = CalendarConnection(
            provider: draft.provider,
            accountEmail: resolvedEmail,
            calendarIdentifier: identifier,
            calendarTitle: trimmedTitle,
            colorHex: normalizedHex,
            isEnabled: true,
            isVisibleInTimeline: draft.isVisibleInTimeline,
            lastSyncedAt: nil
        )
        context.insert(connection)

        do {
            try context.save()
            isShowingAddCalendarSheet = false
            statusMessage = "Added \(trimmedTitle) to your calendars."
            return true
        } catch {
            errorMessage = "Couldn't save this calendar feed locally."
            return false
        }
    }

    /// Toggles whether sync is enabled for a connected calendar feed.
    public func toggleEnabled(_ connection: CalendarConnection, in context: ModelContext) {
        connection.isEnabled.toggle()
        context.orbitoaSave(operation: "CalendarsViewModel")
        statusMessage = connection.isEnabled
            ? "\(connection.calendarTitle) enabled."
            : "\(connection.calendarTitle) paused."
    }

    /// Toggles whether events from `connection` overlay the Today timeline.
    public func toggleTimelineVisibility(_ connection: CalendarConnection, in context: ModelContext) {
        connection.isVisibleInTimeline.toggle()
        context.orbitoaSave(operation: "CalendarsViewModel")
        statusMessage = connection.isVisibleInTimeline
            ? "\(connection.calendarTitle) shown on Today."
            : "\(connection.calendarTitle) hidden from Today."
    }

    /// Disconnects and deletes `connection` from SwiftData.
    public func removeConnection(_ connection: CalendarConnection, in context: ModelContext) {
        let title = connection.calendarTitle
        let provider = connection.provider
        let email = connection.accountEmail
        context.delete(connection)
        context.orbitoaSave(operation: "CalendarsViewModel")

        if provider == .googleCalendar {
            let remaining = (try? context.fetch(FetchDescriptor<CalendarConnection>())) ?? []
            let hasOtherFeedsForEmail = remaining.contains {
                $0.provider == .googleCalendar && $0.accountEmail == email
            }
            if !hasOtherFeedsForEmail {
                let client = googleClient
                Task {
                    await client.disconnectAccount(email: email)
                }
            }
        }
        statusMessage = "Removed \(title)."
    }

    /// Fetches and reconciles events for enabled, timeline-visible feeds on `day`.
    @discardableResult
    public func syncVisibleCalendars(
        for day: Date = Date(),
        in context: ModelContext
    ) async -> CalendarSyncSummary {
        errorMessage = nil
        isBusy = true
        defer { isBusy = false }

        let syncDate = now()
        let dayStart = calendar.startOfDay(for: day)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart)
            ?? dayStart.addingTimeInterval(86_400)

        let allConnections = (try? context.fetch(FetchDescriptor<CalendarConnection>())) ?? []
        let activeConnections = allConnections.filter { $0.isEnabled && $0.isVisibleInTimeline }
        guard !activeConnections.isEmpty else {
            let emptySummary = CalendarSyncSummary(syncedAt: syncDate)
            lastSyncSummary = emptySummary
            statusMessage = "No visible calendars enabled for sync."
            return emptySummary
        }

        let fetchBatch = await fetchEventsForConnections(
            activeConnections,
            from: dayStart,
            to: dayEnd
        )
        let summary = applyReconcileBatch(
            fetchBatch,
            activeConnections: activeConnections,
            dayStart: dayStart,
            syncDate: syncDate,
            in: context
        )
        lastSyncSummary = summary
        statusMessage = formatSyncStatus(summary)
        return summary
    }
}
