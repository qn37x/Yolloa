import SwiftData
import SwiftUI

private enum RootModalDestination: Identifiable {
    case appSheet(AppSheet)
    case widgetGuide

    var id: String {
        switch self {
        case .appSheet(let sheet):
            return "sheet-\(sheet.id)"
        case .widgetGuide:
            return "widgetGuide"
        }
    }
}

/// Root container connecting `OrbitoaRootCoordinator`, `OrbitoaTabShellView`, per-tab stacks, sheets, and onboarding.
public struct OrbitoaRootContainerView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Query private var profiles: [UserProfile]
    @Query(sort: \OrbitoaTask.sortOrder) private var tasks: [OrbitoaTask]

    @State private var fallbackCoordinator: OrbitoaRootCoordinator?
    @State private var dismissedInMemoryBanner = false
    private let injectedCoordinator: OrbitoaRootCoordinator?
    private let isUsingInMemoryFallback: Bool

    public init(
        coordinator: OrbitoaRootCoordinator? = nil,
        isUsingInMemoryFallback: Bool = false
    ) {
        self.injectedCoordinator = coordinator
        self.isUsingInMemoryFallback = isUsingInMemoryFallback
        _fallbackCoordinator = State(
            initialValue: coordinator == nil ? OrbitoaRootCoordinator() : nil
        )
    }

    private var activeCoordinator: OrbitoaRootCoordinator {
        if let injectedCoordinator {
            return injectedCoordinator
        }
        if let fallbackCoordinator {
            return fallbackCoordinator
        }
        return OrbitoaRootCoordinator()
    }

    private var activeProfile: UserProfile? {
        profiles.first
    }

    public var body: some View {
        let coordinator = activeCoordinator
        @Bindable var bindableRouter = coordinator.router

        tabShell(using: coordinator)
            .safeAreaInset(edge: .top, spacing: 0) {
                if isUsingInMemoryFallback && !dismissedInMemoryBanner {
                    inMemoryStorageWarningBanner
                }
            }
            .sheet(item: unifiedModalBinding(for: coordinator)) { destination in
                modalContent(for: destination, coordinator: coordinator)
            }
            .fullScreenCover(isPresented: $bindableRouter.isShowingOnboarding) {
                onboardingCover(for: coordinator)
            }
            .preferredColorScheme(coordinator.preferredColorScheme(for: activeProfile))
            .onOpenURL { url in
                coordinator.handleIncomingURL(url)
            }
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .active {
                    coordinator.reconcileWidgetMutations(in: modelContext)
                }
            }
            .task {
                coordinator.bootstrapIfNeeded(in: modelContext)
            }
    }
}

private extension OrbitoaRootContainerView {
    var inMemoryStorageWarningBanner: some View {
        HStack(spacing: OrbitoaSpacing.sm) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(OrbitoaColor.priorityMediumInk)
            Text("Temporary storage mode: local database couldn't be opened; changes won't be saved after closing.")
                .font(OrbitoaTypography.caption)
                .foregroundStyle(OrbitoaColor.primaryInk)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: OrbitoaSpacing.xs)
            Button {
                dismissedInMemoryBanner = true
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(OrbitoaColor.secondaryInk)
            }
            .accessibilityLabel("Dismiss storage warning")
        }
        .padding(.horizontal, OrbitoaSpacing.md)
        .padding(.vertical, OrbitoaSpacing.sm)
        .background(OrbitoaColor.elevatedSurface)
    }

    func unifiedModalBinding(for coordinator: OrbitoaRootCoordinator) -> Binding<RootModalDestination?> {
        Binding(
            get: {
                guard !coordinator.router.isShowingOnboarding else {
                    return nil
                }
                if let activeSheet = coordinator.router.activeSheet {
                    return .appSheet(activeSheet)
                }
                if coordinator.isShowingWidgetGuide {
                    return .widgetGuide
                }
                return nil
            },
            set: { newValue in
                switch newValue {
                case .none:
                    coordinator.router.dismissSheet()
                    coordinator.isShowingWidgetGuide = false
                case .appSheet(let sheet):
                    coordinator.presentSheet(sheet)
                case .widgetGuide:
                    coordinator.openWidgetGuide()
                }
            }
        )
    }

    @ViewBuilder
    func modalContent(
        for destination: RootModalDestination,
        coordinator: OrbitoaRootCoordinator
    ) -> some View {
        switch destination {
        case .appSheet(let sheet):
            OrbitoaSheetDestinationView(sheet: sheet, coordinator: coordinator)
        case .widgetGuide:
            widgetGuideSheet(for: coordinator)
        }
    }

    func pathBinding(for tab: AppTab, router: AppRouter) -> Binding<[AppRoute]> {
        Binding(
            get: { router.navigationPath(for: tab) },
            set: { router.setNavigationPath($0, for: tab) }
        )
    }

    func tabNavigationStack<Content: View>(
        for tab: AppTab,
        coordinator: OrbitoaRootCoordinator,
        @ViewBuilder content: () -> Content
    ) -> some View {
        NavigationStack(path: pathBinding(for: tab, router: coordinator.router)) {
            content()
                .navigationDestination(for: AppRoute.self) { route in
                    OrbitoaRouteDestinationView(route: route, coordinator: coordinator)
                }
        }
    }

    func tabShell(using coordinator: OrbitoaRootCoordinator) -> some View {
        OrbitoaTabShellView(
            router: coordinator.router,
            onTapAICompanion: {
                coordinator.router.isAICompanionSelected = true
            },
            todo: {
                tabNavigationStack(for: .todo, coordinator: coordinator) {
                    TodoInboxView(
                        onAddTask: {
                            coordinator.openTaskComposer()
                        },
                        onSelectTask: { _ in },
                        onStartFocus: { task in
                            coordinator.startFocus(for: task)
                        }
                    )
                }
            },
            today: {
                tabNavigationStack(for: .today, coordinator: coordinator) {
                    TodayPlannerView(
                        onAddTask: {
                            coordinator.openTaskComposer()
                        },
                        onSelectTask: { task in
                            coordinator.openTaskDetail(for: task)
                        },
                        onStartFocus: { task in
                            coordinator.startFocus(for: task)
                        },
                        onOpenSettings: {
                            coordinator.router.push(.appSettings, in: .today)
                        },
                        onExploreRoutines: {
                            coordinator.router.push(.routinesLibrary, in: .today)
                        },
                        onLogMood: {
                            coordinator.presentSheet(.moodCheckIn)
                        }
                    )
                }
            },
            focus: {
                tabNavigationStack(for: .focus, coordinator: coordinator) {
                    FocusTimerView(
                        initialTask: coordinator.focusedTask,
                        onSessionCompleted: { _ in
                            coordinator.syncWidgetTasks(from: tasks)
                        }
                    )
                }
            },
            progress: {
                tabNavigationStack(for: .progress, coordinator: coordinator) {
                    ProgressHubView(
                        onOpenSettings: {
                            coordinator.router.push(.appSettings, in: .progress)
                        }
                    )
                }
            },
            aiCompanion: {
                AICompanionView()
            }
        )
    }

    func widgetGuideSheet(for coordinator: OrbitoaRootCoordinator) -> some View {
        NavigationStack {
            WidgetGalleryGuideView(
                sharedDefaults: coordinator.sharedDefaults,
                liveActivityManager: coordinator.liveActivityManager
            ) {
                coordinator.isShowingWidgetGuide = false
            }
        }
    }

    func onboardingCover(for coordinator: OrbitoaRootCoordinator) -> some View {
        OnboardingFlowView(
            profile: activeProfile ?? UserProfile(hasCompletedOnboarding: false)
        ) {
            coordinator.router.isShowingOnboarding = false
        }
        .id(activeProfile?.id)
    }
}