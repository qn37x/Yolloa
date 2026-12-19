import Foundation
import Observation
#if canImport(os)
import os
#endif
import SwiftData

private enum TodoInboxLog {
    #if canImport(os)
    private static let logger = Logger(subsystem: "com.orbitoa.app", category: "TodoInboxViewModel")
    #endif
    static func error(_ message: String) {
        #if canImport(os)
        logger.error("\(message)")
        #endif
    }
}

/// ViewModel managing To-Do inbox filters, task lists, task editing, subtasks, and undoable deletion.
@Observable
@MainActor
public final class TodoInboxViewModel {
    public var criteria: TodoFilterCriteria
    public var recentlyDeletedTask: TodoDeletedTaskSnapshot?
    public var lastErrorMessage: String?

    public init(criteria: TodoFilterCriteria = TodoFilterCriteria()) {
        self.criteria = criteria
    }

    // MARK: - Filtering & Organization

    /// Returns tasks filtered and sorted according to the current `criteria`.
    public func filteredTasks(from tasks: [OrbitoaTask]) -> [OrbitoaTask] {
        TodoOrganizationEngine.filterAndSort(tasks, criteria: criteria)
    }

    /// Returns tasks filtered by `criteria` and sorted using Screen 05's `TodoSortOption`.
    public func filteredTasks(
        from tasks: [OrbitoaTask],
        todoSortOption: TodoSortOption
    ) -> [OrbitoaTask] {
        TodoOrganizationEngine.filterAndSort(tasks, criteria: criteria, todoSortOption: todoSortOption)
    }

    /// Returns unique sorted categories across all tasks and task lists.
    public func availableCategories(from tasks: [OrbitoaTask], lists: [TaskList]) -> [String] {
        TodoOrganizationEngine.extractCategories(from: tasks, lists: lists)
    }

    /// Returns task lists ordered with pinned lists first, then by sort order.
    public func sortedLists(from lists: [TaskList]) -> [TaskList] {
        TodoOrganizationEngine.sortLists(lists)
    }

    /// Selects or clears the active list filter.
    public func selectList(_ listID: UUID?) {
        criteria.selectedListID = listID
    }

    /// Toggles or sets the active category filter chip.
    public func selectCategory(_ category: String?) {
        let normalized = TodoOrganizationEngine.normalizedNonEmpty(category)
        if let normalized,
           let current = TodoOrganizationEngine.normalizedNonEmpty(criteria.selectedCategory),
           current.localizedCaseInsensitiveCompare(normalized) == .orderedSame {
            criteria.selectedCategory = nil
        } else {
            criteria.selectedCategory = normalized
        }
    }

    /// Resets active list, category, and search query filters.
    public func clearFilters() {
        criteria.selectedListID = nil
        criteria.selectedCategory = nil
        criteria.searchQuery = ""
    }

    // MARK: - Task List CRUD

    /// Creates and persists a new `TaskList` if the trimmed name is valid.
    @discardableResult
    public func createList(
        name: String,
        details: String = "",
        emoji: String = "📋",
        color: OrbitoaBadgeColor = .cream,
        category: String = "General",
        isPinned: Bool = false,
        in context: ModelContext
    ) -> TaskList? {
        guard let validName = TodoOrganizationEngine.validateListName(name) else {
            return nil
        }
        let normalizedEmoji = TodoOrganizationEngine.normalizedNonEmpty(emoji) ?? "📋"
        let normalizedCategory = TodoOrganizationEngine.normalizedNonEmpty(category) ?? "General"
        let normalizedDetails = details.trimmingCharacters(in: .whitespacesAndNewlines)
        var maxOrderDescriptor = FetchDescriptor<TaskList>(
            sortBy: [SortDescriptor(\.sortOrder, order: .reverse)]
        )
        maxOrderDescriptor.fetchLimit = 1
        let maxSortOrder: Int
        do {
            maxSortOrder = try context.fetch(maxOrderDescriptor).first?.sortOrder ?? -1
        } catch {
            TodoInboxLog.error("Failed fetching max list sortOrder: \(error.localizedDescription)")
            maxSortOrder = -1
        }
        let nextOrder = maxSortOrder + 1

        let list = TaskList(
            name: validName,
            details: normalizedDetails,
            emoji: normalizedEmoji,
            badgeColor: color,
            category: normalizedCategory,
            sortOrder: nextOrder,
            isPinned: isPinned
        )
        context.insert(list)
        guard saveContext(context) else {
            return nil
        }
        return list
    }

    /// Updates an existing `TaskList` and persists changes when the trimmed name is valid.
    @discardableResult
    public func updateList(
        _ list: TaskList,
        with draft: TodoListDraft,
        in context: ModelContext
    ) -> Bool {
        guard let validName = TodoOrganizationEngine.validateListName(draft.name) else {
            return false
        }
        list.name = validName
        list.details = draft.details.trimmingCharacters(in: .whitespacesAndNewlines)
        list.emoji = TodoOrganizationEngine.normalizedNonEmpty(draft.emoji) ?? "📋"
        list.badgeColor = draft.color
        list.category = TodoOrganizationEngine.normalizedNonEmpty(draft.category) ?? "General"
        list.isPinned = draft.isPinned
        return saveContext(context)
    }

    /// Persists a reordered sequence of `TaskList` items by updating each item's `sortOrder`.
    @discardableResult
    public func reorderLists(_ orderedLists: [TaskList], in context: ModelContext) -> Bool {
        for (index, list) in orderedLists.enumerated() {
            list.sortOrder = index
        }
        return saveContext(context)
    }

    /// Toggles the pinned state of a `TaskList`.
    public func togglePinList(_ list: TaskList, in context: ModelContext) {
        list.isPinned.toggle()
        _ = saveContext(context)
    }

    /// Deletes a `TaskList`, unassigning or reassigning tasks that belonged to it.
    public func deleteList(
        _ list: TaskList,
        in context: ModelContext,
        reassignTasksTo destinationListID: UUID? = nil
    ) {
        let resolvedDestination = destinationListID == list.id ? nil : destinationListID
        let targetListID: UUID? = list.id
        let matchingDescriptor = FetchDescriptor<OrbitoaTask>(
            predicate: #Predicate<OrbitoaTask> { $0.listID == targetListID }
        )
        do {
            let matchingTasks = try context.fetch(matchingDescriptor)
            for task in matchingTasks {
                task.listID = resolvedDestination
            }
        } catch {
            TodoInboxLog.error("Failed fetching tasks for deleted list: \(error.localizedDescription)")
        }

        if criteria.selectedListID == list.id {
            criteria.selectedListID = resolvedDestination
        }

        context.delete(list)
        _ = saveContext(context)
    }
}

public extension TodoInboxViewModel {
    // MARK: - Task Organization & Editing

    /// Reassigns a task's `listID` and persists the context.
    public func moveTask(
        _ task: OrbitoaTask,
        toListID listID: UUID?,
        in context: ModelContext
    ) {
        task.listID = listID
        _ = saveContext(context)
    }

    /// Assigns or clears a trimmed `categoryName` on the given task.
    public func assignCategory(
        _ categoryName: String?,
        to task: OrbitoaTask,
        in context: ModelContext
    ) {
        task.categoryName = TodoOrganizationEngine.normalizedNonEmpty(categoryName)
        _ = saveContext(context)
    }

    /// Updates core editable fields on a `OrbitoaTask`, rejecting blank titles.
    @discardableResult
    public func updateTask(
        _ task: OrbitoaTask,
        with draft: TodoTaskDraft,
        in context: ModelContext
    ) -> Bool {
        guard let validTitle = TodoOrganizationEngine.normalizedNonEmpty(draft.title) else {
            return false
        }
        task.title = validTitle
        task.notes = draft.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        task.priority = draft.priority
        task.durationMinutes = max(1, draft.durationMinutes)
        return saveContext(context)
    }

    /// Updates emoji and pastel badge color on a `OrbitoaTask`.
    public func updateTaskAppearance(
        _ task: OrbitoaTask,
        emoji: String,
        badgeColor: OrbitoaBadgeColor,
        in context: ModelContext
    ) {
        task.emoji = TodoOrganizationEngine.normalizedNonEmpty(emoji) ?? "✅"
        task.badgeColor = badgeColor
        _ = saveContext(context)
    }

    /// Toggles completion on a `OrbitoaTask` and persists the change.
    public func toggleTaskCompletion(_ task: OrbitoaTask, in context: ModelContext) {
        task.toggleCompleted()
        _ = saveContext(context)
    }

    // MARK: - Task Deletion & Undo

    /// Snapshots a task for undo, removes it from SwiftData, and saves.
    public func deleteTask(_ task: OrbitoaTask, in context: ModelContext) {
        recentlyDeletedTask = TodoDeletedTaskSnapshot(task: task)
        context.delete(task)
        _ = saveContext(context)
    }

    /// Restores the most recently deleted task and its subtasks back into SwiftData.
    @discardableResult
    public func restoreLastDeletedTask(in context: ModelContext) -> OrbitoaTask? {
        guard let snapshot = recentlyDeletedTask else {
            return nil
        }

        let restored = OrbitoaTask(
            title: snapshot.title,
            notes: snapshot.notes,
            emoji: snapshot.emoji,
            badgeColor: snapshot.badgeColor,
            section: snapshot.section,
            priority: snapshot.priority,
            scheduledDate: snapshot.scheduledDate,
            startTime: snapshot.startTime,
            durationMinutes: snapshot.durationMinutes,
            isCompleted: snapshot.isCompleted,
            completedAt: snapshot.completedAt,
            sortOrder: snapshot.sortOrder,
            listID: snapshot.listID,
            categoryName: snapshot.categoryName,
            calendarEventIdentifier: snapshot.calendarEventIdentifier,
            createdAt: snapshot.createdAt
        )
        context.insert(restored)

        for item in snapshot.subtasks {
            let subtask = SubTask(
                title: item.title,
                isCompleted: item.isCompleted,
                sortOrder: item.sortOrder
            )
            context.insert(subtask)
            restored.subtasks.append(subtask)
        }

        if saveContext(context) {
            recentlyDeletedTask = nil
            return restored
        }
        return nil
    }

    /// Clears the pending undo banner state.
    public func dismissUndoBanner() {
        recentlyDeletedTask = nil
    }

    // MARK: - Subtasks

    /// Adds a new subtask to an already-inserted parent `OrbitoaTask` following SwiftData insert order.
    @discardableResult
    public func addSubtask(
        title: String,
        to task: OrbitoaTask,
        in context: ModelContext
    ) -> SubTask? {
        guard let validTitle = TodoOrganizationEngine.normalizedNonEmpty(title) else {
            return nil
        }
        let nextOrder = (task.subtasks.map(\.sortOrder).max() ?? -1) + 1
        let subtask = SubTask(
            title: validTitle,
            isCompleted: false,
            sortOrder: nextOrder
        )
        context.insert(subtask)
        task.subtasks.append(subtask)
        guard saveContext(context) else {
            return nil
        }
        return subtask
    }

    /// Toggles completion on a subtask and persists the context.
    public func toggleSubtask(_ subtask: SubTask, in context: ModelContext) {
        subtask.isCompleted.toggle()
        _ = saveContext(context)
    }

    /// Deletes a subtask from its parent task and SwiftData context.
    public func deleteSubtask(
        _ subtask: SubTask,
        from task: OrbitoaTask,
        in context: ModelContext
    ) {
        task.subtasks.removeAll { $0.id == subtask.id }
        context.delete(subtask)
        _ = saveContext(context)
    }
}

private extension TodoInboxViewModel {
    func saveContext(_ context: ModelContext) -> Bool {
        do {
            try context.save()
            lastErrorMessage = nil
            return true
        } catch {
            TodoInboxLog.error("SwiftData save failed: \(error.localizedDescription)")
            lastErrorMessage = error.localizedDescription
            return false
        }
    }
}
