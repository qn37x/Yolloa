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
    @Query private var profiles: [UserProfile]

    @State private var fallbackCoordinator: OrbitoaRootCoordinator?
    private let injectedCoordinator: OrbitoaRootCoordinator?

    public init(coordinator: OrbitoaRootCoordinator? = nil) {
        self.injectedCoordinator = coordinator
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
            .task {
                coordinator.bootstrapIfNeeded(in: modelContext)
            }
    }
}

private extension OrbitoaRootContainerView {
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
                        viewModel: coordinator.todoViewModel,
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
                        viewModel: coordinator.todayViewModel,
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
                        viewModel: coordinator.focusViewModel,
                        initialTask: coordinator.focusedTask,
                        onSessionCompleted: { _ in
                            coordinator.syncWidgetTasks(in: modelContext)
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
