import Foundation
import SwiftData

/// Shared App Group identifiers and UserDefaults keys used across app and widget targets.
public enum OrbitoaAppGroup {
    public static let identifier = "group.com.orbitoa.shared"
    public static let snapshotKey = "orbitoa.widget.tasks.snapshot"
    public static let focusStateKey = "orbitoa.widget.focus.snapshot"
    public static let pendingTaskCompletionsKey = "orbitoa.widget.tasks.pendingCompletions"
    public static let pendingDeepLinkKey = "orbitoa.widget.pendingDeepLink"
}

/// Lightweight Codable projection of a `OrbitoaTask` shared with widgets via App Group defaults.
public struct WidgetTaskSnapshot: Codable, Hashable, Sendable, Identifiable {
    public let id: UUID
    public let title: String
    public let emoji: String
    public let badgeColorHex: String
    public let section: TimeOfDaySection
    public let startTime: Date?
    public let durationMinutes: Int
    public let isCompleted: Bool

    public init(
        id: UUID,
        title: String,
        emoji: String,
        badgeColorHex: String,
        section: TimeOfDaySection,
        startTime: Date?,
        durationMinutes: Int,
        isCompleted: Bool
    ) {
        self.id = id
        self.title = title
        self.emoji = emoji
        self.badgeColorHex = badgeColorHex
        self.section = section
        self.startTime = startTime
        self.durationMinutes = max(1, durationMinutes)
        self.isCompleted = isCompleted
    }

    public init(task: OrbitoaTask) {
        self.id = task.id
        self.title = task.title
        self.emoji = task.emoji
        self.badgeColorHex = task.badgeColor.hexValue
        self.section = task.section
        self.startTime = task.startTime
        self.durationMinutes = max(1, task.durationMinutes)
        self.isCompleted = task.isCompleted
    }
}

/// Lightweight Codable snapshot of the active focus timer shared with widgets and Live Activities.
public struct FocusActivitySnapshot: Codable, Hashable, Sendable {
    public let taskID: UUID?
    public let taskTitle: String
    public let taskEmoji: String
    public let totalSeconds: Int
    public let remainingSeconds: Int
    public let isRunning: Bool
    public let soundscape: SoundscapeKind
    public let updatedAt: Date

    public init(
        taskID: UUID?,
        taskTitle: String,
        taskEmoji: String,
        totalSeconds: Int,
        remainingSeconds: Int,
        isRunning: Bool,
        soundscape: SoundscapeKind,
        updatedAt: Date = Date()
    ) {
        self.taskID = taskID
        self.taskTitle = taskTitle
        self.taskEmoji = taskEmoji
        self.totalSeconds = max(1, totalSeconds)
        self.remainingSeconds = max(0, remainingSeconds)
        self.isRunning = isRunning
        self.soundscape = soundscape
        self.updatedAt = updatedAt
    }
}

/// Thread-safe App Group defaults store that resolves `UserDefaults` lazily per call.
public final class OrbitoaSharedDefaults: Sendable {
    public let suiteName: String?
    private let appGroupContainerURLProvider: @Sendable (String) -> URL?

    public init(
        suiteName: String? = OrbitoaAppGroup.identifier,
        appGroupContainerURLProvider: @escaping @Sendable (String) -> URL? = {
            FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0)
        }
    ) {
        self.suiteName = suiteName
        self.appGroupContainerURLProvider = appGroupContainerURLProvider
    }

    func resolveDefaults() -> UserDefaults {
        guard let suiteName, !suiteName.isEmpty else {
            return .standard
        }
        if suiteName == OrbitoaAppGroup.identifier,
           appGroupContainerURLProvider(suiteName) == nil {
            return .standard
        }
        return UserDefaults(suiteName: suiteName) ?? .standard
    }

    /// Persists an ordered list of widget task snapshots.
    public func saveWidgetTasks(_ tasks: [WidgetTaskSnapshot]) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(tasks) else { return }
        resolveDefaults().set(data, forKey: OrbitoaAppGroup.snapshotKey)
    }

    /// Loads previously persisted widget task snapshots, returning an empty array when absent.
    public func loadWidgetTasks() -> [WidgetTaskSnapshot] {
        guard let data = resolveDefaults().data(forKey: OrbitoaAppGroup.snapshotKey) else {
            return []
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([WidgetTaskSnapshot].self, from: data)) ?? []
    }

    /// Persists or clears the active focus session snapshot.
    public func saveFocusSnapshot(_ snapshot: FocusActivitySnapshot?) {
        let defaults = resolveDefaults()
        guard let snapshot else {
            defaults.removeObject(forKey: OrbitoaAppGroup.focusStateKey)
            return
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(snapshot) else { return }
        defaults.set(data, forKey: OrbitoaAppGroup.focusStateKey)
    }

    /// Loads the active focus session snapshot, returning `nil` if absent or unreadable.
    public func loadFocusSnapshot() -> FocusActivitySnapshot? {
        guard let data = resolveDefaults().data(forKey: OrbitoaAppGroup.focusStateKey) else {
            return nil
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(FocusActivitySnapshot.self, from: data)
    }

    /// Clears all Orbitoa snapshot and pending-mutation keys from the configured suite.
    public func clearAll() {
        let defaults = resolveDefaults()
        defaults.removeObject(forKey: OrbitoaAppGroup.snapshotKey)
        defaults.removeObject(forKey: OrbitoaAppGroup.focusStateKey)
        defaults.removeObject(forKey: OrbitoaAppGroup.pendingTaskCompletionsKey)
        defaults.removeObject(forKey: OrbitoaAppGroup.pendingDeepLinkKey)
    }
}

/// Idempotent initial dataset builder and full-reset utility for the SwiftData store.
public enum OrbitoaSeedStore {
    /// Populates realistic Orbitoa demo entities when the store is empty.
    @MainActor
    public static func seedIfNeeded(in context: ModelContext, referenceDate: Date = Date()) throws {
        let lists = try seedListsIfNeeded(in: context, referenceDate: referenceDate)
        try seedTasksIfNeeded(in: context, referenceDate: referenceDate, lists: lists)
        try seedRoutinesIfNeeded(in: context)
        try seedCalendarsIfNeeded(in: context, referenceDate: referenceDate)
        try seedProfileIfNeeded(in: context, referenceDate: referenceDate)
        try context.save()
    }

    /// Removes all persisted domain records from the given `ModelContext`.
    @MainActor
    public static func resetAllData(in context: ModelContext) throws {
        try context.delete(model: SubTask.self)
        try context.delete(model: OrbitoaTask.self)
        try context.delete(model: TaskList.self)
        try context.delete(model: RoutineStep.self)
        try context.delete(model: RoutineTemplate.self)
        try context.delete(model: FocusSessionRecord.self)
        try context.delete(model: MoodReflection.self)
        try context.delete(model: CalendarConnection.self)
        try context.delete(model: UserProfile.self)
        try context.delete(model: OrbitoaChatMessage.self)
        try context.delete(model: OrbitoaChatSession.self)
        try context.save()
    }
}

private extension OrbitoaSeedStore {
    struct DemoListSpec {
        let name: String
        let emoji: String
        let badgeColor: OrbitoaBadgeColor
        let category: String
        let sortOrder: Int
        let isPinned: Bool
    }

    struct DemoRoutineStepSpec {
        let title: String
        let emoji: String
        let durationMinutes: Int
    }

    struct DemoRoutineSpec {
        let title: String
        let summary: String
        let emoji: String
        let color: OrbitoaBadgeColor
        let section: TimeOfDaySection
        let isActive: Bool
        let weekdays: [Int]
        let steps: [DemoRoutineStepSpec]
    }

    struct DemoTaskSpec {
        let title: String
        let notes: String
        let emoji: String
        let color: OrbitoaBadgeColor
        let section: TimeOfDaySection
        let priority: TaskPriority
        let hourMinute: (Int, Int)?
        let duration: Int
        let listName: String
        let category: String
        let subtasks: [(String, Bool)]
    }

    static var demoListSpecs: [DemoListSpec] {
        [
            DemoListSpec(
                name: "Personal", emoji: "🏡", badgeColor: .lavender,
                category: "Life", sortOrder: 0, isPinned: true
            ),
            DemoListSpec(
                name: "Work & Focus", emoji: "💻", badgeColor: .sky,
                category: "Work", sortOrder: 1, isPinned: true
            ),
            DemoListSpec(
                name: "Errands & Home", emoji: "🧺", badgeColor: .butter,
                category: "Home", sortOrder: 2, isPinned: false
            )
        ]
    }

    static var demoTaskSpecs: [DemoTaskSpec] {
        [
            DemoTaskSpec(
                title: "Pay my bills", notes: "Review monthly statements and confirm autopay.",
                emoji: "💳", color: .butter, section: .anytime, priority: .medium,
                hourMinute: nil, duration: 20, listName: "Personal", category: "Life",
                subtasks: [("Check electricity bill", false), ("Verify rent transfer", false)]
            ),
            DemoTaskSpec(
                title: "Morning routine", notes: "Hydrate, stretch gently, and review the day.",
                emoji: "☀️", color: .peach, section: .morning, priority: .medium,
                hourMinute: (7, 30), duration: 30, listName: "Personal", category: "Ritual",
                subtasks: [("Drink a glass of water", true), ("5-minute stretch", false)]
            ),
            DemoTaskSpec(
                title: "Bike to work", notes: "Scenic canal path with helmet and rain shell.",
                emoji: "🚲", color: .mint, section: .morning, priority: .low,
                hourMinute: (8, 30), duration: 25, listName: "Personal", category: "Commute",
                subtasks: []
            ),
            DemoTaskSpec(
                title: "Deep work", notes: "Protected focus block with notifications muted.",
                emoji: "🧠", color: .lavender, section: .morning, priority: .high,
                hourMinute: (10, 0), duration: 90, listName: "Work & Focus", category: "Focus",
                subtasks: [("Outline sprint deliverables", false), ("Complete focused draft", false)]
            ),
            DemoTaskSpec(
                title: "Lunch", notes: "Step away from screens and recharge.",
                emoji: "🥗", color: .sage, section: .day, priority: .low,
                hourMinute: (12, 30), duration: 45, listName: "Personal", category: "Break",
                subtasks: []
            ),
            DemoTaskSpec(
                title: "Do laundry", notes: "Wash towels and fold clothes before bed.",
                emoji: "🧺", color: .sky, section: .evening, priority: .medium,
                hourMinute: (18, 30), duration: 40, listName: "Errands & Home", category: "Home",
                subtasks: []
            )
        ]
    }

    static var demoRoutineSpecs: [DemoRoutineSpec] {
        [
            DemoRoutineSpec(
                title: "Morning Launch", summary: "Gentle sequence to begin the morning grounded.",
                emoji: "🌅", color: .peach, section: .morning, isActive: true, weekdays: [2, 3, 4, 5, 6],
                steps: [
                    DemoRoutineStepSpec(title: "Hydrate & breathe", emoji: "💧", durationMinutes: 5),
                    DemoRoutineStepSpec(title: "Light movement", emoji: "🧘", durationMinutes: 10),
                    DemoRoutineStepSpec(title: "Pick top 3 intentions", emoji: "📝", durationMinutes: 10)
                ]
            ),
            DemoRoutineSpec(
                title: "Deep Focus Reset", summary: "Transition cleanly into focused studio time.",
                emoji: "🎧", color: .lavender, section: .day, isActive: true, weekdays: [2, 3, 4, 5, 6],
                steps: [
                    DemoRoutineStepSpec(title: "Clear desk surface", emoji: "🧹", durationMinutes: 5),
                    DemoRoutineStepSpec(title: "Set soundscape", emoji: "🎵", durationMinutes: 5),
                    DemoRoutineStepSpec(title: "Single-task sprint", emoji: "⏱️", durationMinutes: 25)
                ]
            ),
            DemoRoutineSpec(
                title: "Evening Wind-Down", summary: "Close the day peacefully and prep for tomorrow.",
                emoji: "🌙", color: .sky, section: .evening, isActive: false, weekdays: [1, 2, 3, 4, 5, 6, 7],
                steps: [
                    DemoRoutineStepSpec(title: "Tidy living space", emoji: "🪴", durationMinutes: 10),
                    DemoRoutineStepSpec(title: "Preview tomorrow", emoji: "📅", durationMinutes: 10),
                    DemoRoutineStepSpec(title: "Screen-free reading", emoji: "📖", durationMinutes: 20)
                ]
            )
        ]
    }

    @MainActor
    static func seedListsIfNeeded(in context: ModelContext, referenceDate: Date) throws -> [TaskList] {
        let existing = try context.fetch(FetchDescriptor<TaskList>())
        if !existing.isEmpty {
            return existing
        }
        let lists = demoListSpecs.map {
            TaskList(
                name: $0.name, emoji: $0.emoji, badgeColor: $0.badgeColor,
                category: $0.category, sortOrder: $0.sortOrder, isPinned: $0.isPinned,
                createdAt: referenceDate
            )
        }
        lists.forEach { context.insert($0) }
        return lists
    }

    @MainActor
    static func seedTasksIfNeeded(
        in context: ModelContext,
        referenceDate: Date,
        lists: [TaskList]
    ) throws {
        guard try context.fetchCount(FetchDescriptor<OrbitoaTask>()) == 0 else {
            return
        }
        let calendar = Calendar.current
        let dayStart = calendar.startOfDay(for: referenceDate)
        let listByName = Dictionary(lists.map { ($0.name, $0.id) }, uniquingKeysWith: { first, _ in first })

        for (index, spec) in demoTaskSpecs.enumerated() {
            let startTime = spec.hourMinute.map {
                time(hour: $0.0, minute: $0.1, on: dayStart, calendar: calendar)
            }
            let task = OrbitoaTask(
                title: spec.title, notes: spec.notes, emoji: spec.emoji,
                badgeColor: spec.color, section: spec.section, priority: spec.priority,
                scheduledDate: spec.hourMinute == nil ? nil : dayStart, startTime: startTime,
                durationMinutes: spec.duration, sortOrder: index,
                listID: listByName[spec.listName], categoryName: spec.category,
                createdAt: referenceDate
            )
            context.insert(task)
            for (idx, item) in spec.subtasks.enumerated() {
                let subtask = SubTask(title: item.0, isCompleted: item.1, sortOrder: idx)
                context.insert(subtask)
                task.subtasks.append(subtask)
            }
        }
    }

    @MainActor
    static func seedRoutinesIfNeeded(in context: ModelContext) throws {
        guard try context.fetchCount(FetchDescriptor<RoutineTemplate>()) == 0 else {
            return
        }
        for spec in demoRoutineSpecs {
            let routine = RoutineTemplate(
                title: spec.title, summary: spec.summary, emoji: spec.emoji,
                badgeColor: spec.color, section: spec.section,
                isBuiltIn: true, isActive: spec.isActive, weekdays: spec.weekdays
            )
            context.insert(routine)
            for (idx, stepSpec) in spec.steps.enumerated() {
                let step = RoutineStep(
                    title: stepSpec.title, emoji: stepSpec.emoji,
                    durationMinutes: stepSpec.durationMinutes, sortOrder: idx
                )
                context.insert(step)
                routine.steps.append(step)
            }
        }
    }

    @MainActor
    static func seedCalendarsIfNeeded(in context: ModelContext, referenceDate: Date) throws {
        guard try context.fetchCount(FetchDescriptor<CalendarConnection>()) == 0 else {
            return
        }
        let connections = [
            CalendarConnection(
                provider: .appleEventKit,
                accountEmail: "alex@icloud.com",
                calendarIdentifier: "apple-personal",
                calendarTitle: "Personal",
                colorHex: "#8B78FF",
                lastSyncedAt: referenceDate
            ),
            CalendarConnection(
                provider: .googleCalendar,
                accountEmail: "alex@gmail.com",
                calendarIdentifier: "google-work",
                calendarTitle: "Work Studio",
                colorHex: "#47C983",
                lastSyncedAt: referenceDate
            )
        ]
        connections.forEach { context.insert($0) }
    }

    @MainActor
    static func seedProfileIfNeeded(in context: ModelContext, referenceDate: Date) throws {
        guard try context.fetchCount(FetchDescriptor<UserProfile>()) == 0 else {
            return
        }
        let profile = UserProfile(
            displayName: "Alex",
            email: "alex@orbitoa.demo",
            hasCompletedOnboarding: true,
            planningStyle: .hybridVisual,
            currentStreakDays: 4,
            longestStreakDays: 4,
            preferredSoundscape: .lofiBeats,
            createdAt: referenceDate
        )
        context.insert(profile)
    }

    static func time(hour: Int, minute: Int, on dayStart: Date, calendar: Calendar) -> Date {
        calendar.date(bySettingHour: hour, minute: minute, second: 0, of: dayStart) ?? dayStart
    }
}