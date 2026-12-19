#if canImport(AppIntents)
import AppIntents
#endif
import Foundation
#if canImport(WidgetKit)
import WidgetKit
#endif

/// Result returned by `OrbitoaWidgetIntentEngine.completeNextTask(in:)`.
public struct OrbitoaCompleteTaskResult: Equatable, Sendable {
    public let completedTask: WidgetTaskSnapshot?
    public let remainingIncompleteCount: Int
    public let totalCount: Int
    public let dialogMessage: String

    public init(
        completedTask: WidgetTaskSnapshot?,
        remainingIncompleteCount: Int,
        totalCount: Int,
        dialogMessage: String
    ) {
        self.completedTask = completedTask
        self.remainingIncompleteCount = max(0, remainingIncompleteCount)
        self.totalCount = max(0, totalCount)
        self.dialogMessage = dialogMessage
    }
}

/// Deterministic App Group mutation engine backing Siri, Shortcuts, and interactive widgets.
public enum OrbitoaWidgetIntentEngine: Sendable {
    public static let minFocusMinutes = 1
    public static let maxFocusMinutes = 180

    /// Marks the first incomplete task snapshot as completed, queues SwiftData reconciliation, and persists.
    @discardableResult
    public static func completeNextTask(
        in defaults: OrbitoaSharedDefaults = OrbitoaSharedDefaults()
    ) -> OrbitoaCompleteTaskResult {
        var tasks = defaults.loadWidgetTasks()
        guard let index = tasks.firstIndex(where: { !$0.isCompleted }) else {
            let message = tasks.isEmpty
                ? "No tasks queued yet. Add one in Orbitoa."
                : "All tasks are already completed."
            return OrbitoaCompleteTaskResult(
                completedTask: nil,
                remainingIncompleteCount: 0,
                totalCount: tasks.count,
                dialogMessage: message
            )
        }

        let source = tasks[index]
        let updated = WidgetTaskSnapshot(
            id: source.id,
            title: source.title,
            emoji: source.emoji,
            badgeColorHex: source.badgeColorHex,
            section: source.section,
            startTime: source.startTime,
            durationMinutes: source.durationMinutes,
            isCompleted: true
        )
        tasks[index] = updated
        defaults.saveWidgetTasks(tasks)
        defaults.recordPendingTaskCompletion(taskID: updated.id, isCompleted: true)

        let remaining = tasks.filter { !$0.isCompleted }.count
        let summary = remaining == 0
            ? "Completed \(updated.emoji) \(updated.title). All done for now!"
            : "Completed \(updated.emoji) \(updated.title). \(remaining) remaining."
        return OrbitoaCompleteTaskResult(
            completedTask: updated,
            remainingIncompleteCount: remaining,
            totalCount: tasks.count,
            dialogMessage: summary
        )
    }

    /// Toggles the completion flag for a specific task identifier and queues SwiftData reconciliation.
    @discardableResult
    public static func toggleTask(
        id: UUID,
        in defaults: OrbitoaSharedDefaults = OrbitoaSharedDefaults()
    ) -> WidgetTaskSnapshot? {
        var tasks = defaults.loadWidgetTasks()
        guard let index = tasks.firstIndex(where: { $0.id == id }) else {
            return nil
        }
        let source = tasks[index]
        let updated = WidgetTaskSnapshot(
            id: source.id,
            title: source.title,
            emoji: source.emoji,
            badgeColorHex: source.badgeColorHex,
            section: source.section,
            startTime: source.startTime,
            durationMinutes: source.durationMinutes,
            isCompleted: !source.isCompleted
        )
        tasks[index] = updated
        defaults.saveWidgetTasks(tasks)
        defaults.recordPendingTaskCompletion(taskID: updated.id, isCompleted: updated.isCompleted)
        return updated
    }

    /// Starts and persists a clamped quick focus session snapshot in App Group defaults.
    @discardableResult
    public static func startQuickFocus(
        minutes: Int,
        title: String = "Quick Focus",
        soundscape: SoundscapeKind = .lofiBeats,
        in defaults: OrbitoaSharedDefaults = OrbitoaSharedDefaults(),
        referenceDate: Date = Date()
    ) -> FocusActivitySnapshot {
        let clampedMinutes = min(max(minutes, minFocusMinutes), maxFocusMinutes)
        let totalSeconds = clampedMinutes * 60
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedTitle = trimmedTitle.isEmpty ? "Quick Focus" : trimmedTitle

        let snapshot = FocusActivitySnapshot(
            taskID: nil,
            taskTitle: resolvedTitle,
            taskEmoji: "🎯",
            totalSeconds: totalSeconds,
            remainingSeconds: totalSeconds,
            isRunning: true,
            soundscape: soundscape,
            updatedAt: referenceDate
        )
        defaults.saveFocusSnapshot(snapshot)
        return snapshot
    }

    /// Enqueues a pending `orbitoa://today` route so the app navigates directly to Today on launch/activation.
    public static func enqueueOpenTodayDeepLink(
        in defaults: OrbitoaSharedDefaults = OrbitoaSharedDefaults()
    ) {
        defaults.setPendingDeepLink("orbitoa://today")
    }
}

#if canImport(AppIntents)
/// AppIntent that checks off the next incomplete task from Siri, Spotlight, or Shortcuts.
public struct OrbitoaCompleteNextTaskIntent: AppIntent {
    public static let title: LocalizedStringResource = "Complete Next Task"
    public static let description = IntentDescription(
        "Marks your next incomplete Orbitoa task as complete."
    )
    public static let openAppWhenRun: Bool = false

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult & ProvidesDialog {
        let result = OrbitoaWidgetIntentEngine.completeNextTask()
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
        return .result(dialog: IntentDialog(stringLiteral: result.dialogMessage))
    }
}

/// AppIntent that starts a parameterized quick focus timer session.
public struct OrbitoaStartQuickFocusIntent: AppIntent {
    public static let title: LocalizedStringResource = "Start Quick Focus"
    public static let description = IntentDescription(
        "Starts a calm Orbitoa focus session for the chosen number of minutes."
    )
    public static let openAppWhenRun: Bool = false

    @Parameter(title: "Minutes", default: 25)
    public var minutes: Int

    @Parameter(title: "Focus Title", default: "Quick Focus")
    public var focusTitle: String

    public init() {}

    public init(minutes: Int, focusTitle: String = "Quick Focus") {
        self.minutes = minutes
        self.focusTitle = focusTitle
    }

    @MainActor
    public func perform() async throws -> some IntentResult & ProvidesDialog {
        let snapshot = OrbitoaWidgetIntentEngine.startQuickFocus(
            minutes: minutes,
            title: focusTitle
        )
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
        let sessionMinutes = snapshot.totalSeconds / 60
        let message = "Started \(sessionMinutes)-minute \(snapshot.taskTitle) session."
        return .result(dialog: IntentDialog(stringLiteral: message))
    }
}

/// AppIntent that opens the Today timeline directly in Orbitoa.
public struct OrbitoaOpenTodayIntent: AppIntent {
    public static let title: LocalizedStringResource = "Open Today Timeline"
    public static let description = IntentDescription(
        "Opens your visual Today timeline in Orbitoa."
    )
    public static let openAppWhenRun: Bool = true

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult {
        OrbitoaWidgetIntentEngine.enqueueOpenTodayDeepLink()
        return .result()
    }
}

/// Exposes Orbitoa's core Siri and Spotlight App Shortcuts.
public struct OrbitoaAppShortcuts: AppShortcutsProvider {
    public static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: OrbitoaCompleteNextTaskIntent(),
            phrases: [
                "Complete next task in \(.applicationName)",
                "Finish next task in \(.applicationName)"
            ],
            shortTitle: "Complete Next Task",
            systemImageName: "checkmark.circle"
        )
        AppShortcut(
            intent: OrbitoaStartQuickFocusIntent(),
            phrases: [
                "Start focus in \(.applicationName)",
                "Start quick focus with \(.applicationName)"
            ],
            shortTitle: "Start Focus",
            systemImageName: "timer"
        )
        AppShortcut(
            intent: OrbitoaOpenTodayIntent(),
            phrases: [
                "Open today in \(.applicationName)",
                "Show my timeline in \(.applicationName)"
            ],
            shortTitle: "Open Today",
            systemImageName: "calendar"
        )
    }
}
#endif
