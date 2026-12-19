import Foundation
import SwiftData
import SwiftUI
import XCTest

@testable import OrbitoaApp

private final class IntegrationWidgetReloader: OrbitoaWidgetReloading, @unchecked Sendable {
    private let lock = NSLock()
    var reloadAllCount = 0

    func reloadAllTimelines() {
        lock.lock()
        reloadAllCount += 1
        lock.unlock()
    }

    func reloadTimelines(ofKind kind: String) {
        lock.lock()
        reloadAllCount += 1
        lock.unlock()
    }
}

private final class IntegrationLiveActivityController: OrbitoaLiveActivityControlling, @unchecked Sendable {
    var areActivitiesEnabled: Bool { true }
    var activeActivityCount: Int { 0 }

    func startActivity(
        attributes: OrbitoaFocusActivityAttributes,
        state: OrbitoaFocusActivityAttributes.ContentState
    ) throws -> String? {
        nil
    }

    func updateActiveActivities(state: OrbitoaFocusActivityAttributes.ContentState) async {}

    func endActiveActivities(finalState: OrbitoaFocusActivityAttributes.ContentState?) async {}
}

private struct CoordinatorHarness {
    let coordinator: OrbitoaRootCoordinator
    let defaults: OrbitoaSharedDefaults
    let reloader: IntegrationWidgetReloader
}

final class OrbitoaRootCoordinatorTests: XCTestCase {
    private var suiteName: String = ""

    override func setUp() {
        super.setUp()
        suiteName = "group.com.orbitoa.integration.\(UUID().uuidString)"
    }

    override func tearDown() {
        if !suiteName.isEmpty {
            UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        }
        suiteName = ""
        super.tearDown()
    }

    @MainActor
    private func makeCoordinator() -> CoordinatorHarness {
        let defaults = OrbitoaSharedDefaults(suiteName: suiteName)
        let reloader = IntegrationWidgetReloader()
        let manager = OrbitoaLiveActivityManager(
            sharedDefaults: defaults,
            activityController: IntegrationLiveActivityController(),
            widgetReloader: reloader
        )
        let coordinator = OrbitoaRootCoordinator(
            sharedDefaults: defaults,
            liveActivityManager: manager
        )
        return CoordinatorHarness(coordinator: coordinator, defaults: defaults, reloader: reloader)
    }

    @MainActor
    func testBootstrapIfNeededSeedsIdempotentlyAndSyncsWidgets() throws {
        let container = try OrbitoaModelContainerFactory.makeContainer(inMemory: true)
        let harness = makeCoordinator()
        let anchor = Date(timeIntervalSince1970: 1_700_000_000)

        harness.coordinator.bootstrapIfNeeded(in: container.mainContext, referenceDate: anchor, seedDemoData: true)

        XCTAssertTrue(harness.coordinator.hasBootstrapped)
        XCTAssertNil(harness.coordinator.bootstrapErrorMessage)
        XCTAssertFalse(harness.coordinator.router.isShowingOnboarding)
        XCTAssertEqual(harness.reloader.reloadAllCount, 1)

        let seededTasks = try container.mainContext.fetch(FetchDescriptor<OrbitoaTask>())
        let seededProfiles = try container.mainContext.fetch(FetchDescriptor<UserProfile>())
        XCTAssertFalse(seededTasks.isEmpty)
        XCTAssertEqual(seededProfiles.count, 1)
        XCTAssertFalse(harness.defaults.loadWidgetTasks().isEmpty)

        harness.coordinator.bootstrapIfNeeded(in: container.mainContext, referenceDate: anchor, seedDemoData: true)
        XCTAssertEqual(harness.reloader.reloadAllCount, 1)
        let tasksAfterSecondCall = try container.mainContext.fetch(FetchDescriptor<OrbitoaTask>())
        XCTAssertEqual(tasksAfterSecondCall.count, seededTasks.count)
    }

    @MainActor
    func testBootstrapShowsOnboardingWhenProfileIsIncomplete() throws {
        let container = try OrbitoaModelContainerFactory.makeContainer(inMemory: true)
        let profile = UserProfile(displayName: "New User", hasCompletedOnboarding: false)
        container.mainContext.insert(profile)
        try container.mainContext.save()

        let harness = makeCoordinator()
        harness.coordinator.bootstrapIfNeeded(in: container.mainContext, referenceDate: Date())

        XCTAssertTrue(harness.coordinator.hasBootstrapped)
        XCTAssertTrue(harness.coordinator.router.isShowingOnboarding)
    }

    @MainActor
    func testStartFocusOpenTaskDetailAndOpenTaskComposer() throws {
        let coordinator = makeCoordinator().coordinator
        let task = OrbitoaTask(title: "Write architecture notes", emoji: "📝", durationMinutes: 45)

        coordinator.openTaskComposer()
        XCTAssertEqual(coordinator.router.activeSheet, .taskComposer(editingTaskID: nil))

        coordinator.openTaskComposer(editing: task.id)
        XCTAssertEqual(coordinator.router.activeSheet, .taskComposer(editingTaskID: task.id))

        coordinator.openTaskDetail(for: task)
        XCTAssertEqual(coordinator.router.navigationPath, [.taskDetail(task.id)])

        coordinator.isShowingWidgetGuide = true
        coordinator.startFocus(for: task)

        XCTAssertEqual(coordinator.focusedTask?.id, task.id)
        XCTAssertEqual(coordinator.router.selectedTab, .focus)
        XCTAssertTrue(coordinator.router.navigationPath.isEmpty)
        XCTAssertNil(coordinator.router.activeSheet)
        XCTAssertFalse(coordinator.isShowingWidgetGuide)
    }

    @MainActor
    func testPreferredColorSchemeResolution() {
        let coordinator = makeCoordinator().coordinator

        XCTAssertNil(coordinator.preferredColorScheme(for: nil))

        let lightProfile = UserProfile(preferredAppearanceRaw: "light")
        XCTAssertEqual(coordinator.preferredColorScheme(for: lightProfile), .light)

        let darkProfile = UserProfile(preferredAppearanceRaw: "dark")
        XCTAssertEqual(coordinator.preferredColorScheme(for: darkProfile), .dark)

        let systemProfile = UserProfile(preferredAppearanceRaw: "system")
        XCTAssertNil(coordinator.preferredColorScheme(for: systemProfile))
    }

    @MainActor
    func testRecordMoodCheckInPersistsReflection() throws {
        let container = try OrbitoaModelContainerFactory.makeContainer(inMemory: true)
        let coordinator = makeCoordinator().coordinator
        coordinator.recordMoodCheckIn(mood: .calm, energyLevel: 4, note: "  Steady focus today  ", in: container.mainContext)

        let reflections = try container.mainContext.fetch(FetchDescriptor<MoodReflection>())
        XCTAssertEqual(reflections.count, 1)
        XCTAssertEqual(reflections.first?.mood, .calm)
        XCTAssertEqual(reflections.first?.energyLevel, 4)
        XCTAssertEqual(reflections.first?.note, "Steady focus today")
    }

    @MainActor
    func testHandleAccountDeletedResetsStateAndTriggersOnboarding() throws {
        let container = try OrbitoaModelContainerFactory.makeContainer(inMemory: true)
        let harness = makeCoordinator()
        let coordinator = harness.coordinator
        coordinator.bootstrapIfNeeded(in: container.mainContext)

        let task = OrbitoaTask(title: "Focus block")
        container.mainContext.insert(task)
        coordinator.focusedTask = task
        coordinator.router.push(.appSettings)
        coordinator.router.present(.moodCheckIn)
        coordinator.isShowingWidgetGuide = true

        coordinator.handleAccountDeleted(in: container.mainContext)

        XCTAssertTrue(coordinator.router.navigationPath.isEmpty)
        XCTAssertNil(coordinator.router.activeSheet)
        XCTAssertNil(coordinator.focusedTask)
        XCTAssertFalse(coordinator.isShowingWidgetGuide)
        XCTAssertTrue(coordinator.router.isShowingOnboarding)
        XCTAssertTrue(harness.defaults.loadWidgetTasks().isEmpty)
        XCTAssertGreaterThanOrEqual(harness.reloader.reloadAllCount, 2)

        let profiles = try container.mainContext.fetch(FetchDescriptor<UserProfile>())
        XCTAssertEqual(profiles.count, 1)
        XCTAssertFalse(try XCTUnwrap(profiles.first).hasCompletedOnboarding)
    }

    @MainActor
    func testSyncWidgetTasksFiltersTodayAndAnytimeTasks() {
        let harness = makeCoordinator()
        let calendar = Calendar(identifier: .gregorian)
        let today = Date(timeIntervalSince1970: 1_700_000_000)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today

        let anytimeTask = OrbitoaTask(title: "Anytime", section: .anytime)
        let todayTask = OrbitoaTask(title: "Morning", section: .morning, scheduledDate: today, startTime: today)
        let yesterdayTask = OrbitoaTask(title: "Past", section: .day, scheduledDate: yesterday, startTime: yesterday)

        harness.coordinator.syncWidgetTasks(from: [anytimeTask, todayTask, yesterdayTask], referenceDate: today)

        let saved = harness.defaults.loadWidgetTasks()
        XCTAssertEqual(saved.map(\.id), [todayTask.id, anytimeTask.id])
        XCTAssertEqual(harness.reloader.reloadAllCount, 1)
    }

    @MainActor
    func testModalPresentationMutualExclusionAndDeepLinkClearsOnboarding() throws {
        let coordinator = makeCoordinator().coordinator

        coordinator.replayOnboarding()
        XCTAssertTrue(coordinator.router.isShowingOnboarding)
        XCTAssertNil(coordinator.router.activeSheet)
        XCTAssertFalse(coordinator.isShowingWidgetGuide)

        coordinator.presentSheet(.moodCheckIn)
        XCTAssertEqual(coordinator.router.activeSheet, .moodCheckIn)
        XCTAssertFalse(coordinator.router.isShowingOnboarding)
        XCTAssertFalse(coordinator.isShowingWidgetGuide)

        coordinator.openWidgetGuide()
        XCTAssertTrue(coordinator.isShowingWidgetGuide)
        XCTAssertNil(coordinator.router.activeSheet)
        XCTAssertFalse(coordinator.router.isShowingOnboarding)

        coordinator.openTaskComposer()
        XCTAssertEqual(coordinator.router.activeSheet, .taskComposer(editingTaskID: nil))
        XCTAssertFalse(coordinator.isShowingWidgetGuide)
        XCTAssertFalse(coordinator.router.isShowingOnboarding)

        coordinator.replayOnboarding()
        XCTAssertTrue(coordinator.handleIncomingURL(try XCTUnwrap(URL(string: "orbitoa://today"))))
        XCTAssertFalse(coordinator.router.isShowingOnboarding)

        coordinator.replayOnboarding()
        XCTAssertTrue(coordinator.handleIncomingURL(try XCTUnwrap(URL(string: "orbitoa://widgets"))))
        XCTAssertFalse(coordinator.router.isShowingOnboarding)
        XCTAssertTrue(coordinator.isShowingWidgetGuide)
    }

    @MainActor
    func testBootstrapCleanFirstLaunchShowsOnboardingWithoutDemoData() throws {
        let container = try OrbitoaModelContainerFactory.makeContainer(inMemory: true)
        let harness = makeCoordinator()
        let anchor = Date(timeIntervalSince1970: 1_700_000_000)

        harness.coordinator.bootstrapIfNeeded(in: container.mainContext, referenceDate: anchor)

        XCTAssertTrue(harness.coordinator.hasBootstrapped)
        XCTAssertNil(harness.coordinator.bootstrapErrorMessage)
        XCTAssertTrue(harness.coordinator.router.isShowingOnboarding)
        XCTAssertEqual(try container.mainContext.fetchCount(FetchDescriptor<OrbitoaTask>()), 0)
        XCTAssertEqual(try container.mainContext.fetchCount(FetchDescriptor<CalendarConnection>()), 0)
        XCTAssertEqual(try container.mainContext.fetchCount(FetchDescriptor<UserProfile>()), 1)
    }

    @MainActor
    func testReconcileWidgetMutationsAppliesPendingCompletionsAndDeepLink() throws {
        let container = try OrbitoaModelContainerFactory.makeContainer(inMemory: true)
        let harness = makeCoordinator()
        let anchor = Date(timeIntervalSince1970: 1_700_000_000)

        let task = OrbitoaTask(
            title: "Hydrate",
            emoji: "💧",
            section: .morning,
            scheduledDate: anchor,
            startTime: anchor,
            isCompleted: false
        )
        container.mainContext.insert(task)
        try container.mainContext.save()

        harness.coordinator.syncWidgetTasks(from: [task], referenceDate: anchor)
        let intentResult = OrbitoaWidgetIntentEngine.completeNextTask(in: harness.defaults)
        XCTAssertEqual(intentResult.completedTask?.id, task.id)
        OrbitoaWidgetIntentEngine.enqueueOpenTodayDeepLink(in: harness.defaults)
        harness.coordinator.router.selectedTab = .focus

        let applied = harness.coordinator.reconcileWidgetMutations(
            in: container.mainContext,
            referenceDate: anchor
        )

        XCTAssertEqual(applied, 1)
        XCTAssertTrue(task.isCompleted)
        XCTAssertEqual(task.completedAt, anchor)
        XCTAssertTrue(harness.defaults.loadPendingTaskCompletions().isEmpty)
        XCTAssertEqual(harness.defaults.loadWidgetTasks().first?.isCompleted, true)
        XCTAssertEqual(harness.coordinator.router.selectedTab, .today)
    }
}
