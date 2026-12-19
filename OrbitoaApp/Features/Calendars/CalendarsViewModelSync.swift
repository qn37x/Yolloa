import Foundation
import SwiftData

extension CalendarsViewModel {
    struct SyncFetchBatch {
        let events: [ExternalCalendarEvent]
        let syncedConnectionIDs: Set<UUID>
    }

    func upsertConnections(
        from descriptors: [ExternalCalendarDescriptor],
        in context: ModelContext
    ) {
        let existing = (try? context.fetch(FetchDescriptor<CalendarConnection>())) ?? []
        for descriptor in descriptors {
            let normalizedHex = CalendarSyncEngine.normalizeColorHex(descriptor.colorHex)
            if let match = existing.first(where: {
                $0.provider == descriptor.provider && $0.calendarIdentifier == descriptor.id
            }) {
                match.accountEmail = descriptor.accountEmail
                match.calendarTitle = descriptor.title
                match.colorHex = normalizedHex
            } else {
                let connection = CalendarConnection(
                    provider: descriptor.provider,
                    accountEmail: descriptor.accountEmail,
                    calendarIdentifier: descriptor.id,
                    calendarTitle: descriptor.title,
                    colorHex: normalizedHex,
                    isEnabled: true,
                    isVisibleInTimeline: true,
                    lastSyncedAt: nil
                )
                context.insert(connection)
            }
        }
    }

    func validatedCustomAccountEmail(rawEmail: String, provider: CalendarProvider) -> String? {
        let trimmed = rawEmail.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return provider == .appleEventKit ? "iCloud" : "personal@gmail.com"
        }
        switch AuthEmailValidator.validate(trimmed) {
        case .success(let normalized):
            return normalized
        case .failure(let validationError):
            errorMessage = validationError.message
            return nil
        }
    }

    func buildCustomIdentifier(
        provider: CalendarProvider,
        title: String,
        email: String
    ) -> String {
        "custom-\(provider.rawValue)-\(slugify(title))-\(slugify(email))"
    }

    func fetchEventsForConnections(
        _ connections: [CalendarConnection],
        from start: Date,
        to end: Date
    ) async -> SyncFetchBatch {
        var collected: [ExternalCalendarEvent] = []
        var syncedConnectionIDs: Set<UUID> = []

        let appleConnections = connections.filter { $0.provider == .appleEventKit }
        let appleIDs = appleConnections.map(\.calendarIdentifier)
        if !appleIDs.isEmpty {
            do {
                let events = try await appleClient.fetchEvents(calendarIDs: appleIDs, from: start, to: end)
                collected.append(contentsOf: events)
                syncedConnectionIDs.formUnion(appleConnections.map(\.id))
            } catch {
                errorMessage = error.localizedDescription
            }
        }

        let googleByEmail = Dictionary(
            grouping: connections.filter { $0.provider == .googleCalendar },
            by: \.accountEmail
        )
        for (email, group) in googleByEmail {
            let ids = group.map(\.calendarIdentifier)
            do {
                let events = try await googleClient.fetchEvents(
                    accountEmail: email,
                    calendarIDs: ids,
                    from: start,
                    to: end
                )
                collected.append(contentsOf: events)
                syncedConnectionIDs.formUnion(group.map(\.id))
            } catch {
                errorMessage = error.localizedDescription
            }
        }

        return SyncFetchBatch(events: collected, syncedConnectionIDs: syncedConnectionIDs)
    }

    func applyReconcileBatch(
        _ batch: SyncFetchBatch,
        activeConnections: [CalendarConnection],
        dayStart: Date,
        syncDate: Date,
        in context: ModelContext
    ) -> CalendarSyncSummary {
        let existingTasks = (try? context.fetch(FetchDescriptor<OrbitoaTask>())) ?? []
        let plan = CalendarSyncEngine.reconcileEvents(
            batch.events,
            connections: activeConnections,
            existingTasks: existingTasks,
            calendar: calendar
        )

        var nextSortOrder = (existingTasks.map(\.sortOrder).max() ?? -1) + 1
        for draft in plan.toInsert {
            let task = OrbitoaTask(
                title: draft.title,
                notes: draft.notes,
                emoji: draft.emoji,
                badgeColor: draft.badgeColor,
                section: draft.section,
                priority: .medium,
                scheduledDate: draft.scheduledDate,
                startTime: draft.startTime,
                durationMinutes: draft.durationMinutes,
                sortOrder: nextSortOrder,
                categoryName: draft.categoryName,
                calendarEventIdentifier: draft.calendarEventIdentifier,
                createdAt: syncDate
            )
            context.insert(task)
            nextSortOrder += 1
        }

        let taskByID = Dictionary(
            existingTasks.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        for update in plan.toUpdate {
            guard let target = taskByID[update.existingTaskID] else { continue }
            target.title = update.title
            target.notes = update.notes
            target.badgeColor = update.badgeColor
            target.section = update.section
            target.scheduledDate = update.scheduledDate
            target.startTime = update.startTime
            target.durationMinutes = update.durationMinutes
            target.categoryName = update.categoryName
        }

        for connection in activeConnections where batch.syncedConnectionIDs.contains(connection.id) {
            connection.lastSyncedAt = syncDate
        }

        syncSharedWidgetTasks(for: dayStart, in: context)
        context.orbitoaSave(operation: "CalendarsViewModelSync")

        return CalendarSyncSummary(
            importedCount: plan.toInsert.count,
            updatedCount: plan.toUpdate.count,
            skippedCount: plan.skippedCount,
            syncedAt: syncDate
        )
    }

    func syncSharedWidgetTasks(for dayStart: Date, in context: ModelContext) {
        let allTasks = (try? context.fetch(FetchDescriptor<OrbitoaTask>())) ?? []
        let dayTasks = allTasks.filter { task in
            if task.section == .anytime && task.scheduledDate == nil {
                return true
            }
            guard let scheduled = task.scheduledDate ?? task.startTime else {
                return false
            }
            return calendar.isDate(scheduled, inSameDayAs: dayStart)
        }
        let sorted = dayTasks.sorted { lhs, rhs in
            switch (lhs.startTime, rhs.startTime) {
            case (.some(let leftTime), .some(let rightTime)):
                return leftTime < rightTime
            case (.some, .none):
                return true
            case (.none, .some):
                return false
            case (.none, .none):
                return lhs.sortOrder < rhs.sortOrder
            }
        }
        sharedDefaults.saveWidgetTasks(sorted.map { WidgetTaskSnapshot(task: $0) })
    }

    func formatSyncStatus(_ summary: CalendarSyncSummary) -> String {
        if summary.importedCount == 0 && summary.updatedCount == 0 {
            return "Timeline is up to date (\(summary.skippedCount) unchanged)."
        }
        return "Synced \(summary.importedCount) new, \(summary.updatedCount) updated."
    }

    private func slugify(_ raw: String) -> String {
        let allowed = raw.lowercased().map { character -> Character in
            character.isLetter || character.isNumber ? character : "-"
        }
        return String(allowed)
    }
}
