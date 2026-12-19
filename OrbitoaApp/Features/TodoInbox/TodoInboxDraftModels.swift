import Foundation

/// Editable draft payload for updating a `TaskList`.
public struct TodoListDraft: Equatable, Sendable {
    public var name: String
    public var details: String
    public var emoji: String
    public var color: OrbitoaBadgeColor
    public var category: String
    public var isPinned: Bool

    public init(
        name: String,
        details: String = "",
        emoji: String = "📋",
        color: OrbitoaBadgeColor = .cream,
        category: String = "General",
        isPinned: Bool = false
    ) {
        self.name = name
        self.details = details
        self.emoji = emoji
        self.color = color
        self.category = category
        self.isPinned = isPinned
    }
}

/// Editable draft payload for updating core fields on a `OrbitoaTask`.
public struct TodoTaskDraft: Equatable, Sendable {
    public var title: String
    public var notes: String
    public var priority: TaskPriority
    public var durationMinutes: Int

    public init(
        title: String,
        notes: String = "",
        priority: TaskPriority = .medium,
        durationMinutes: Int = 30
    ) {
        self.title = title
        self.notes = notes
        self.priority = priority
        self.durationMinutes = durationMinutes
    }
}

/// Lightweight value snapshot of a deleted subtask used for undo restoration.
public struct TodoDeletedSubtaskSnapshot: Equatable, Sendable {
    public let title: String
    public let isCompleted: Bool
    public let sortOrder: Int

    public init(title: String, isCompleted: Bool, sortOrder: Int) {
        self.title = title
        self.isCompleted = isCompleted
        self.sortOrder = sortOrder
    }
}

/// Lightweight value snapshot of a deleted `OrbitoaTask` used for undo restoration.
public struct TodoDeletedTaskSnapshot: Equatable, Sendable {
    public let title: String
    public let notes: String
    public let emoji: String
    public let badgeColor: OrbitoaBadgeColor
    public let section: TimeOfDaySection
    public let priority: TaskPriority
    public let scheduledDate: Date?
    public let startTime: Date?
    public let durationMinutes: Int
    public let isCompleted: Bool
    public let completedAt: Date?
    public let sortOrder: Int
    public let listID: UUID?
    public let categoryName: String?
    public let calendarEventIdentifier: String?
    public let createdAt: Date
    public let subtasks: [TodoDeletedSubtaskSnapshot]

    public init(task: OrbitoaTask) {
        self.title = task.title
        self.notes = task.notes
        self.emoji = task.emoji
        self.badgeColor = task.badgeColor
        self.section = task.section
        self.priority = task.priority
        self.scheduledDate = task.scheduledDate
        self.startTime = task.startTime
        self.durationMinutes = task.durationMinutes
        self.isCompleted = task.isCompleted
        self.completedAt = task.completedAt
        self.sortOrder = task.sortOrder
        self.listID = task.listID
        self.categoryName = task.categoryName
        self.calendarEventIdentifier = task.calendarEventIdentifier
        self.createdAt = task.createdAt
        self.subtasks = task.subtasks
            .sorted { $0.sortOrder < $1.sortOrder }
            .map {
                TodoDeletedSubtaskSnapshot(
                    title: $0.title,
                    isCompleted: $0.isCompleted,
                    sortOrder: $0.sortOrder
                )
            }
    }
}
