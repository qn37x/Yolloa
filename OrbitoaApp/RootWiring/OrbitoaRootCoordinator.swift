import Foundation
import Observation
import SwiftData
import SwiftUI

/// Extended deep-link targets resolved by `OrbitoaRootDeepLinkResolver`.
public enum OrbitoaRootDeepLinkAction: Equatable, Sendable {
    case core(OrbitoaDeepLink)
    case widgetGuide
    case onboarding
}

/// Parses both core `OrbitoaDeepLink` URLs and extended root-level `orbitoa://` routes.
public enum OrbitoaRootDeepLinkResolver: Sendable {
    /// Resolves a `orbitoa://` URL into a root navigation action, or `nil` if unsupported.
    public static func resolve(_ url: URL) -> OrbitoaRootDeepLinkAction? {
        if let coreLink = OrbitoaDeepLink.parse(url) {
            return .core(coreLink)
        }

        guard url.scheme?.lowercased() == "orbitoa" else {
            return nil
        }

        let host = url.host?.lowercased() ?? ""
        switch host {
        case "routines":
            return .core(.route(.routinesLibrary))
        case "widgets":
            return .widgetGuide
        case "desktop":
            return .core(.route(.desktopCompanion))
        case "legal":
            return .core(.route(.legalPrivacy))
        case "account":
            return .core(.route(.accountManagement))
        case "onboarding":
            return .onboarding
        case "routine":
            guard let routineID = extractUUID(from: url) else {
                return nil
            }
            return .core(.route(.routineDetail(routineID)))
        default:
            return nil
        }
    }

    private static func extractUUID(from url: URL) -> UUID? {
        guard let idString = url.pathComponents.first(where: { $0 != "/" }) else {
            return nil
        }
        return UUID(uuidString: idString)
    }
}

/// Application-wide coordinator bridging SwiftData state, `AppRouter`, widgets, and Live Activities.
@Observable
@MainActor
public final class OrbitoaRootCoordinator {
    public var router: AppRouter
    public var focusedTask: OrbitoaTask?
    public var isShowingWidgetGuide: Bool
    public private(set) var hasBootstrapped: Bool
    public private(set) var bootstrapErrorMessage: String?
    public let sharedDefaults: OrbitoaSharedDefaults
    public let liveActivityManager: OrbitoaLiveActivityManager
    public let todoViewModel: TodoInboxViewModel
    public let todayViewModel: TodayPlannerViewModel
    public let focusViewModel: FocusTimerViewModel

    public init(
        router: AppRouter? = nil,
        focusedTask: OrbitoaTask? = nil,
        isShowingWidgetGuide: Bool = false,
        sharedDefaults: OrbitoaSharedDefaults = OrbitoaSharedDefaults(),
        liveActivityManager: OrbitoaLiveActivityManager? = nil,
        todoViewModel: TodoInboxViewModel? = nil,
        todayViewModel: TodayPlannerViewModel? = nil,
        focusViewModel: FocusTimerViewModel? = nil
    ) {
        self.router = router ?? AppRouter()
        self.focusedTask = focusedTask
        self.isShowingWidgetGuide = isShowingWidgetGuide
        self.hasBootstrapped = false
        self.bootstrapErrorMessage = nil
        self.sharedDefaults = sharedDefaults
        self.liveActivityManager = liveActivityManager
            ?? OrbitoaLiveActivityManager(sharedDefaults: sharedDefaults)
        self.todoViewModel = todoViewModel ?? TodoInboxViewModel()
        self.todayViewModel = todayViewModel ?? TodayPlannerViewModel()
        self.focusViewModel = focusViewModel ?? FocusTimerViewModel(initialTask: focusedTask)
    }

    /// Idempotently seeds demo data, guarantees a `UserProfile`, configures onboarding, and syncs widgets.
    public func bootstrapIfNeeded(in context: ModelContext, referenceDate: Date = Date()) {
        guard !hasBootstrapped else {
            return
        }

        do {
            try OrbitoaSeedStore.seedIfNeeded(in: context, referenceDate: referenceDate)

            let existingProfiles = try context.fetch(FetchDescriptor<UserProfile>())
            let profile: UserProfile
            if let existing = existingProfiles.first {
                profile = existing
            } else {
                let created = UserProfile(createdAt: referenceDate)
                context.insert(created)
                try context.save()
                profile = created
            }

            router.isShowingOnboarding = !profile.hasCompletedOnboarding

            let tasks = try context.fetch(
                FetchDescriptor<OrbitoaTask>(sortBy: [SortDescriptor(\.sortOrder)])
            )
            syncWidgetTasks(from: tasks, referenceDate: referenceDate)

            hasBootstrapped = true
            bootstrapErrorMessage = nil
        } catch {
            bootstrapErrorMessage = error.localizedDescription
        }
    }

    /// Transitions directly into the Focus tab preconfigured for `task`.
    public func startFocus(for task: OrbitoaTask) {
        focusedTask = task
        router.selectedTab = .focus
        router.popToRoot()
        router.dismissSheet()
        isShowingWidgetGuide = false
        router.isShowingOnboarding = false
    }

    /// Pushes the detail screen for `task`.
    public func openTaskDetail(for task: OrbitoaTask) {
        router.push(.taskDetail(task.id))
    }

    /// Presents a modal `AppSheet` while clearing any conflicting sheets or onboarding covers.
    public func presentSheet(_ sheet: AppSheet) {
        isShowingWidgetGuide = false
        router.isShowingOnboarding = false
        router.present(sheet)
    }

    /// Presents the task composer modal for creating or editing a task.
    public func openTaskComposer(editing taskID: UUID? = nil) {
        presentSheet(.taskComposer(editingTaskID: taskID))
    }

    /// Opens the interactive Widget Gallery guide while dismissing conflicting modals.
    public func openWidgetGuide() {
        router.dismissSheet()
        router.isShowingOnboarding = false
        isShowingWidgetGuide = true
    }

    /// Replays onboarding full-screen cover while dismissing all active modal sheets.
    public func replayOnboarding() {
        router.dismissSheet()
        isShowingWidgetGuide = false
        router.isShowingOnboarding = true
    }

    /// Routes both core and extended `orbitoa://` deep links, returning `true` when handled.
    @discardableResult
    public func handleIncomingURL(_ url: URL) -> Bool {
        guard let action = OrbitoaRootDeepLinkResolver.resolve(url) else {
            return false
        }

        switch action {
        case .core(let deepLink):
            applyCoreDeepLink(deepLink)
        case .widgetGuide:
            openWidgetGuide()
        case .onboarding:
            replayOnboarding()
        }
        return true
    }

    /// Resolves the preferred `ColorScheme` from the active `UserProfile`.
    public func preferredColorScheme(for profile: UserProfile?) -> ColorScheme? {
        AppAppearancePreference(rawPreference: profile?.preferredAppearanceRaw ?? "system").colorScheme
    }

    /// Records a mood reflection and persists the context.
    public func recordMoodCheckIn(
        mood: MoodKind,
        energyLevel: Int,
        note: String,
        in context: ModelContext
    ) {
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let reflection = MoodReflection(
            mood: mood,
            energyLevel: energyLevel,
            note: trimmedNote
        )
        context.insert(reflection)

        do {
            try context.save()
        } catch {
            bootstrapErrorMessage = error.localizedDescription
        }
    }

    /// Resets navigation state, recreates a fresh local profile, and launches onboarding after account deletion.
    public func handleAccountDeleted(in context: ModelContext) {
        router.popToRoot()
        router.dismissSheet()
        isShowingWidgetGuide = false
        focusedTask = nil

        let existingProfiles = (try? context.fetch(FetchDescriptor<UserProfile>())) ?? []
        for existing in existingProfiles {
            context.delete(existing)
        }

        let freshProfile = UserProfile(hasCompletedOnboarding: false)
        context.insert(freshProfile)
        do {
            try context.save()
        } catch {
            bootstrapErrorMessage = error.localizedDescription
        }

        sharedDefaults.saveWidgetTasks([])
        liveActivityManager.reloadWidgets()
        router.isShowingOnboarding = true
    }

    /// Fetches tasks on demand from `context` and syncs widget snapshots without requiring a root `@Query`.
    public func syncWidgetTasks(in context: ModelContext, referenceDate: Date = Date()) {
        do {
            let tasks = try context.fetch(
                FetchDescriptor<OrbitoaTask>(sortBy: [SortDescriptor(\.sortOrder)])
            )
            syncWidgetTasks(from: tasks, referenceDate: referenceDate)
        } catch {
            bootstrapErrorMessage = error.localizedDescription
        }
    }

    /// Filters today's tasks, writes snapshots to App Group defaults, and triggers a WidgetKit reload.
    public func syncWidgetTasks(from tasks: [OrbitoaTask], referenceDate: Date = Date()) {
        let filtered = TodayReshuffleEngine.filterTasks(
            tasks,
            forDay: referenceDate,
            includeAnytime: true,
            calendar: .current
        )
        let sorted = TodayReshuffleEngine.sortTasks(filtered, by: .chronological)
        let snapshots = sorted.map { WidgetTaskSnapshot(task: $0) }
        sharedDefaults.saveWidgetTasks(snapshots)
        liveActivityManager.reloadWidgets(at: referenceDate)
    }

    private func applyCoreDeepLink(_ deepLink: OrbitoaDeepLink) {
        isShowingWidgetGuide = false
        router.isShowingOnboarding = false

        switch deepLink {
        case .tab(let tab):
            router.selectedTab = tab
            router.popToRoot()
            router.dismissSheet()
        case .aiCompanion:
            presentSheet(.aiCompanion)
        case .task(let taskID):
            router.selectedTab = .today
            router.navigationPath = [.taskDetail(taskID)]
            router.dismissSheet()
        case .route(let route):
            router.push(route)
            router.dismissSheet()
        }
    }
}
