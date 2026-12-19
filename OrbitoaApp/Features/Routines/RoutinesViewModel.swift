import Foundation
import Observation
import SwiftData

/// Observable state and SwiftData actions for exploring, customizing, and running routines.
@Observable
@MainActor
public final class RoutinesViewModel {
    public var selectedSectionFilter: TimeOfDaySection?
    public var searchQuery: String
    public var showActiveOnly: Bool
    public var isShowingEditor: Bool
    public var editingRoutine: RoutineTemplate?
    public var statusMessage: String?
    public var errorMessage: String?

    public let calendar: Calendar
    private let sharedDefaults: OrbitoaSharedDefaults

    public init(
        selectedSectionFilter: TimeOfDaySection? = nil,
        searchQuery: String = "",
        showActiveOnly: Bool = false,
        calendar: Calendar = .current,
        sharedDefaults: OrbitoaSharedDefaults = OrbitoaSharedDefaults()
    ) {
        self.selectedSectionFilter = selectedSectionFilter
        self.searchQuery = searchQuery
        self.showActiveOnly = showActiveOnly
        self.isShowingEditor = false
        self.editingRoutine = nil
        self.statusMessage = nil
        self.errorMessage = nil
        self.calendar = calendar
        self.sharedDefaults = sharedDefaults
    }

    /// Returns persisted routines matching the current section, query, and active-only filters.
    public func filteredRoutines(from routines: [RoutineTemplate]) -> [RoutineTemplate] {
        RoutinesCatalogEngine.filterRoutines(
            routines,
            section: selectedSectionFilter,
            query: searchQuery,
            onlyActive: showActiveOnly
        )
    }

    /// Returns built-in catalog blueprints matching the current section and search filters.
    public func filteredBlueprints() -> [RoutineLibraryTemplate] {
        RoutinesCatalogEngine.filterBlueprints(
            section: selectedSectionFilter,
            query: searchQuery
        )
    }

    /// Returns `true` when a blueprint with the same title already exists in the user's library.
    public func isBlueprintAdopted(
        _ blueprint: RoutineLibraryTemplate,
        in routines: [RoutineTemplate]
    ) -> Bool {
        routines.contains {
            $0.title.localizedCaseInsensitiveCompare(blueprint.title) == .orderedSame
        }
    }

    /// Opens the routine editor sheet to build a new custom routine.
    public func beginCreateRoutine() {
        editingRoutine = nil
        errorMessage = nil
        isShowingEditor = true
    }

    /// Opens the routine editor sheet prefilled with an existing routine.
    public func beginEditRoutine(_ routine: RoutineTemplate) {
        editingRoutine = routine
        errorMessage = nil
        isShowingEditor = true
    }

    /// Toggles a routine's active cadence flag and persists the change.
    public func toggleActive(_ routine: RoutineTemplate, in context: ModelContext) {
        routine.isActive.toggle()
        context.orbitoaSave(operation: "RoutinesViewModel")
        errorMessage = nil
        statusMessage = routine.isActive
            ? "\(routine.title) is now active"
            : "\(routine.title) paused"
    }

    /// Creates a persisted `RoutineTemplate` and cascade `RoutineStep`s from a catalog blueprint.
    @discardableResult
    public func adoptBlueprint(
        _ blueprint: RoutineLibraryTemplate,
        in context: ModelContext
    ) -> RoutineTemplate {
        let existing = (try? context.fetch(FetchDescriptor<RoutineTemplate>())) ?? []
        let resolvedTitle = uniqueRoutineTitle(for: blueprint.title, existing: existing)
        let routine = RoutineTemplate(
            title: resolvedTitle,
            summary: blueprint.summary,
            emoji: blueprint.emoji,
            badgeColor: blueprint.badgeColor,
            section: blueprint.section,
            isBuiltIn: false,
            isActive: true,
            weekdays: RoutinesCatalogEngine.sanitizeWeekdays(blueprint.weekdays)
        )
        context.insert(routine)

        for (index, stepDraft) in blueprint.steps.enumerated() {
            let step = RoutineStep(
                title: stepDraft.title,
                emoji: stepDraft.emoji,
                durationMinutes: max(1, stepDraft.durationMinutes),
                sortOrder: index
            )
            context.insert(step)
            routine.steps.append(step)
        }

        context.orbitoaSave(operation: "RoutinesViewModel")
        errorMessage = nil
        statusMessage = "Added \(routine.title) to your routines"
        return routine
    }

    /// Validates and persists a new or updated `RoutineTemplate` along with its ordered `RoutineStep`s.
    @discardableResult
    public func saveRoutine(
        draft: RoutineEditorDraft,
        updating existing: RoutineTemplate?,
        in context: ModelContext
    ) -> RoutineTemplate? {
        let validation = RoutinesCatalogEngine.validateRoutineDraft(draft)
        guard validation.isValid else {
            errorMessage = validation.errorMessage
            return nil
        }

        errorMessage = nil
        let cleanTitle = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanSummary = draft.summary.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanEmoji = normalizedEmoji(draft.emoji)
        let cleanWeekdays = RoutinesCatalogEngine.sanitizeWeekdays(draft.weekdays)

        let target: RoutineTemplate
        if let existing {
            existing.title = cleanTitle
            existing.summary = cleanSummary
            existing.emoji = cleanEmoji
            existing.badgeColor = draft.badgeColor
            existing.section = draft.section
            existing.isActive = draft.isActive
            existing.weekdays = cleanWeekdays
            syncSteps(from: draft.steps, onto: existing, in: context)
            target = existing
            statusMessage = "Saved \(cleanTitle)"
        } else {
            let created = RoutineTemplate(
                title: cleanTitle,
                summary: cleanSummary,
                emoji: cleanEmoji,
                badgeColor: draft.badgeColor,
                section: draft.section,
                isBuiltIn: false,
                isActive: draft.isActive,
                weekdays: cleanWeekdays
            )
            context.insert(created)
            syncSteps(from: draft.steps, onto: created, in: context)
            target = created
            statusMessage = "Created \(cleanTitle)"
        }

        context.orbitoaSave(operation: "RoutinesViewModel")
        isShowingEditor = false
        editingRoutine = nil
        return target
    }

    /// Deletes a custom routine and its cascade steps cleanly from SwiftData.
    public func deleteRoutine(_ routine: RoutineTemplate, in context: ModelContext) {
        guard !routine.isBuiltIn else {
            errorMessage = "Built-in routines cannot be deleted. You can pause them instead."
            return
        }
        let deletedTitle = routine.title
        context.delete(routine)
        context.orbitoaSave(operation: "RoutinesViewModel")
        errorMessage = nil
        statusMessage = "Deleted \(deletedTitle)"
    }

    /// Materializes a routine onto `date` as a `OrbitoaTask` with `SubTask`s and syncs widget defaults.
    @discardableResult
    public func scheduleRoutineForDay(
        _ routine: RoutineTemplate,
        on date: Date = Date(),
        startingAt anchor: Date? = nil,
        in context: ModelContext
    ) -> Int {
        let scheduled = RoutinesCatalogEngine.scheduledSteps(
            for: routine,
            on: date,
            startingAt: anchor,
            calendar: calendar
        )
        let orderedSteps = RoutinesCatalogEngine.orderedSteps(from: routine)
        let dayStart = calendar.startOfDay(for: date)
        let startTime = resolvedStartTime(for: routine, scheduled: scheduled, anchor: anchor)
        let taskSection: TimeOfDaySection = if let startTime {
            TimeOfDaySection.section(forHour: calendar.component(.hour, from: startTime))
        } else {
            routine.section
        }

        let existingCount = (try? context.fetchCount(FetchDescriptor<OrbitoaTask>())) ?? 0
        let totalDuration = max(1, orderedSteps.isEmpty ? 15 : routine.totalDurationMinutes)
        let task = OrbitoaTask(
            title: routine.title,
            notes: routine.summary,
            emoji: routine.emoji,
            badgeColor: routine.badgeColor,
            section: taskSection,
            priority: .medium,
            scheduledDate: dayStart,
            startTime: startTime,
            durationMinutes: totalDuration,
            sortOrder: existingCount,
            categoryName: "Routine"
        )
        context.insert(task)

        for (index, step) in orderedSteps.enumerated() {
            let subtask = SubTask(
                title: step.title.trimmingCharacters(in: .whitespacesAndNewlines),
                isCompleted: false,
                sortOrder: index
            )
            context.insert(subtask)
            task.subtasks.append(subtask)
        }

        context.orbitoaSave(operation: "RoutinesViewModel")
        syncWidgetSnapshots(for: dayStart, in: context)
        errorMessage = nil
        statusMessage = orderedSteps.isEmpty
            ? "Added \(routine.title) to Today"
            : "Added \(routine.title) (\(orderedSteps.count) steps) to Today"
        return orderedSteps.count
    }

    /// Records completion feedback when a user finishes a routine run.
    public func completeRoutineRun(_ routine: RoutineTemplate, in context: ModelContext) {
        context.orbitoaSave(operation: "RoutinesViewModel")
        errorMessage = nil
        statusMessage = "Completed \(routine.title)!"
    }
}

private extension RoutinesViewModel {
    func syncSteps(
        from drafts: [RoutineStepDraft],
        onto routine: RoutineTemplate,
        in context: ModelContext
    ) {
        let existingByID = Dictionary(
            routine.steps.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let retainedIDs = Set(drafts.map(\.id))
        let removedSteps = routine.steps.filter { !retainedIDs.contains($0.id) }

        var updatedSteps: [RoutineStep] = []
        updatedSteps.reserveCapacity(drafts.count)

        for (index, draft) in drafts.enumerated() {
            let cleanStepTitle = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let cleanStepEmoji = normalizedEmoji(draft.emoji, fallback: "🔹")
            let safeDuration = max(1, draft.durationMinutes)

            if let existingStep = existingByID[draft.id] {
                existingStep.title = cleanStepTitle
                existingStep.emoji = cleanStepEmoji
                existingStep.durationMinutes = safeDuration
                existingStep.sortOrder = index
                updatedSteps.append(existingStep)
            } else {
                let newStep = RoutineStep(
                    id: draft.id,
                    title: cleanStepTitle,
                    emoji: cleanStepEmoji,
                    durationMinutes: safeDuration,
                    sortOrder: index
                )
                context.insert(newStep)
                updatedSteps.append(newStep)
            }
        }

        routine.steps = updatedSteps
        for oldStep in removedSteps {
            oldStep.routine = nil
            context.delete(oldStep)
        }
    }

    func uniqueRoutineTitle(
        for baseTitle: String,
        existing: [RoutineTemplate]
    ) -> String {
        let existingLower = Set(existing.map {
            $0.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        })
        if !existingLower.contains(baseTitle.lowercased()) {
            return baseTitle
        }
        let firstCopy = "\(baseTitle) Copy"
        if !existingLower.contains(firstCopy.lowercased()) {
            return firstCopy
        }
        var suffix = 2
        while existingLower.contains("\(baseTitle) Copy \(suffix)".lowercased()) {
            suffix += 1
        }
        return "\(baseTitle) Copy \(suffix)"
    }

    func resolvedStartTime(
        for routine: RoutineTemplate,
        scheduled: [RoutineScheduledStep],
        anchor: Date?
    ) -> Date? {
        if anchor != nil {
            return scheduled.first?.startTime
        }
        if routine.section == .anytime {
            return nil
        }
        return scheduled.first?.startTime
    }

    func syncWidgetSnapshots(for dayStart: Date, in context: ModelContext) {
        let allTasks = (try? context.fetch(FetchDescriptor<OrbitoaTask>())) ?? []
        let dayTasks = TodayReshuffleEngine.filterTasks(
            allTasks,
            forDay: dayStart,
            includeAnytime: true,
            calendar: calendar
        )
        let sorted = TodayReshuffleEngine.sortTasks(dayTasks, by: .chronological)
        sharedDefaults.saveWidgetTasks(sorted.map { WidgetTaskSnapshot(task: $0) })
    }

    func normalizedEmoji(_ raw: String, fallback: String = "✨") -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? fallback : trimmed
    }
}
