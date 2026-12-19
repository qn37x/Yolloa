import SwiftData
import SwiftUI

private enum TodayPlannerModal: Identifiable {
    case dailyBrief
    case remainingTasks
    case exploreRoutines
    case quickAdd(section: TimeOfDaySection, date: Date)
    case fullComposer(QuickAddDraftPayload)
    case scheduleTask(OrbitoaTask)
    case taskQuickAction(OrbitoaTask)
    case editTask(OrbitoaTask)

    var id: String {
        switch self {
        case .dailyBrief: return "dailyBrief"
        case .remainingTasks: return "remainingTasks"
        case .exploreRoutines: return "exploreRoutines"
        case let .quickAdd(section, _): return "quickAdd-\(section.rawValue)"
        case let .fullComposer(payload): return "fullComposer-\(payload.id.uuidString)"
        case let .scheduleTask(task): return "scheduleTask-\(task.id.uuidString)"
        case let .taskQuickAction(task): return "taskQuickAction-\(task.id.uuidString)"
        case let .editTask(task): return "editTask-\(task.id.uuidString)"
        }
    }
}

/// Primary visual Calendar planner supporting List and Timeline grouping modes on pure-black OLED.
@MainActor
public struct TodayPlannerView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \OrbitoaTask.sortOrder) private var allTasks: [OrbitoaTask]
    @Query(sort: \TaskList.sortOrder) private var taskLists: [TaskList]
    @Query private var profiles: [UserProfile]

    @State private var viewModel: TodayPlannerViewModel
    @State private var activeModal: TodayPlannerModal?
    @State private var pendingFullComposer: QuickAddDraftPayload?
    @State private var pendingEditTask: OrbitoaTask?
    @State private var pendingScheduleTask: OrbitoaTask?
    @State private var shouldOpenMoodAfterDismiss = false

    private let onAddTask: () -> Void
    private let onSelectTask: (OrbitoaTask) -> Void
    private let onStartFocus: (OrbitoaTask) -> Void
    private let onOpenSettings: () -> Void
    private let onExploreRoutines: () -> Void
    private let onLogMood: () -> Void

    public init(
        viewModel: TodayPlannerViewModel? = nil,
        onAddTask: @escaping () -> Void = {},
        onSelectTask: @escaping (OrbitoaTask) -> Void = { _ in },
        onStartFocus: @escaping (OrbitoaTask) -> Void = { _ in },
        onOpenSettings: @escaping () -> Void = {},
        onExploreRoutines: @escaping () -> Void = {},
        onLogMood: @escaping () -> Void = {}
    ) {
        _viewModel = State(initialValue: viewModel ?? TodayPlannerViewModel())
        self.onAddTask = onAddTask
        self.onSelectTask = onSelectTask
        self.onStartFocus = onStartFocus
        self.onOpenSettings = onOpenSettings
        self.onExploreRoutines = onExploreRoutines
        self.onLogMood = onLogMood
    }

    private var streakDays: Int { profiles.first?.currentStreakDays ?? 0 }
    private var completedCount: Int { allTasks.filter(\.isCompleted).count }
    private var use24Hour: Bool { profiles.first?.use24HourClock ?? false }
    private var calendarSections: [TodaySectionGroup] { viewModel.calendarSections(from: allTasks) }
    private var dayTasksForBrief: [OrbitoaTask] { calendarSections.flatMap(\.tasks) }
    private var incompleteDayTasks: [OrbitoaTask] { dayTasksForBrief.filter { !$0.isCompleted } }

    public var body: some View {
        VStack(spacing: OrbitoaSpacing.sm) {
            TodayPlannerHeaderView(
                dayTitle: viewModel.selectedDayTitle,
                monthYearTitle: viewModel.selectedShortMonthYearTitle,
                selectedDate: viewModel.selectedDate,
                weekDays: viewModel.weekDays(),
                onSelectDay: { viewModel.selectDate($0) },
                onPreviousWeek: { viewModel.goToPreviousWeek() },
                onNextWeek: { viewModel.goToNextWeek() }
            )
            .padding(.horizontal, OrbitoaSpacing.md)
            .padding(.top, OrbitoaSpacing.xxs)

            if let message = viewModel.statusMessage {
                statusBanner(message: message)
                    .padding(.horizontal, OrbitoaSpacing.md)
                    .orbitoaAutoDismiss(id: message, after: .seconds(3.5)) {
                        viewModel.statusMessage = nil
                    }
            }

            plannerList
        }
        .background(OrbitoaColor.canvas.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            TodayPlannerToolbarContent(
                streakDays: streakDays,
                completedCount: completedCount,
                sortOption: viewModel.sortOption,
                groupingMode: viewModel.groupingMode,
                showCompleted: viewModel.showCompleted,
                onJumpToToday: { jumpToToday() },
                onAddTask: { presentQuickAdd(for: .anytime) },
                onSelectSort: { viewModel.sortOption = $0 },
                onSelectGrouping: { viewModel.groupingMode = $0 },
                onDailyBrief: { activeModal = .dailyBrief },
                onReshuffle: { activeModal = .remainingTasks },
                onExploreRoutines: { activeModal = .exploreRoutines },
                onLogMood: onLogMood,
                onToggleShowCompleted: { viewModel.showCompleted.toggle() },
                onOpenSettings: onOpenSettings
            )
        }
        .onAppear { viewModel.syncWidgetSnapshots(from: allTasks) }
        .onChange(of: viewModel.selectedDate) { viewModel.syncWidgetSnapshots(from: allTasks) }
        .onChange(of: allTasks.map(\.id)) { viewModel.syncWidgetSnapshots(from: allTasks) }
        .sheet(item: $activeModal, onDismiss: handleModalDismissal) { modal in
            modalContent(for: modal)
        }
    }
}

private extension TodayPlannerView {
    @ViewBuilder
    func modalContent(for modal: TodayPlannerModal) -> some View {
        switch modal {
        case .dailyBrief:
            TodayDailyBriefSheet(
                dayTitle: viewModel.selectedDayTitle,
                monthYearTitle: viewModel.selectedShortMonthYearTitle,
                tasks: dayTasksForBrief,
                onStartFocus: onStartFocus,
                onLogMood: { shouldOpenMoodAfterDismiss = true }
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)

        case .remainingTasks:
            RemainingTasksSheetView(
                tasks: incompleteDayTasks,
                referenceDate: viewModel.selectedDate,
                calendar: viewModel.calendar
            ) { selectedTasks, targetDate, targetSection in
                viewModel.moveTasks(selectedTasks, toDate: targetDate, section: targetSection, in: modelContext)
                viewModel.syncWidgetSnapshots(from: allTasks)
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)

        case .exploreRoutines:
            ExploreRoutinesSheetView(
                selectedDate: viewModel.selectedDate,
                dayTitle: viewModel.selectedDayTitle
            ) {
                viewModel.syncWidgetSnapshots(from: allTasks)
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)

        case let .quickAdd(section, date):
            QuickAddTaskBarSheet(
                defaultSection: section,
                selectedDate: date,
                onTaskCreated: { _ in
                    viewModel.syncWidgetSnapshots(from: allTasks)
                },
                onPromoteToComposer: { payload in
                    pendingFullComposer = payload
                }
            )
            .presentationDetents([.height(152)])
            .presentationDragIndicator(.visible)

        case let .fullComposer(payload):
            TaskComposerView(
                defaultSection: payload.section,
                defaultDate: payload.date,
                defaultRepeatRule: payload.repeatRule,
                initialTitle: payload.title,
                mode: .calendar
            ) { _ in
                viewModel.syncWidgetSnapshots(from: allTasks)
            }

        case let .scheduleTask(task):
            scheduleTaskModal(for: task)

        case let .taskQuickAction(task):
            taskQuickActionModal(for: task)

        case let .editTask(task):
            TaskComposerView(editingTask: task, mode: .calendar) { _ in
                viewModel.syncWidgetSnapshots(from: allTasks)
            }
        }
    }

    func scheduleTaskModal(for task: OrbitoaTask) -> some View {
        TodayScheduleSheet(
            task: task,
            initialDate: viewModel.selectedDate,
            onSaveSchedule: { chosenDate, chosenStartTime in
                viewModel.scheduleTask(task, on: chosenDate, startTime: chosenStartTime, in: modelContext)
                viewModel.syncWidgetSnapshots(from: allTasks)
            },
            onMoveToAnytime: {
                viewModel.moveTask(task, toSection: .anytime, in: modelContext)
                viewModel.syncWidgetSnapshots(from: allTasks)
            }
        )
        .presentationDetents([.medium, .large])
    }

    func taskQuickActionModal(for task: OrbitoaTask) -> some View {
        TaskQuickActionSheet(
            task: task,
            lists: taskLists,
            onEdit: { pendingEditTask = task },
            onMoveToList: { targetListID in
                task.listID = targetListID
                try? modelContext.save()
            },
            onStartTask: { onStartFocus(task) },
            onSkipTask: {
                viewModel.moveToTomorrow(task, in: modelContext)
                viewModel.syncWidgetSnapshots(from: allTasks)
            },
            onSchedule: { pendingScheduleTask = task }
        )
    }

    func handleModalDismissal() {
        if let payload = pendingFullComposer {
            pendingFullComposer = nil
            activeModal = .fullComposer(payload)
            return
        }
        if let task = pendingEditTask {
            pendingEditTask = nil
            activeModal = .editTask(task)
            return
        }
        if let task = pendingScheduleTask {
            pendingScheduleTask = nil
            activeModal = .scheduleTask(task)
            return
        }
        if shouldOpenMoodAfterDismiss {
            shouldOpenMoodAfterDismiss = false
            onLogMood()
        }
    }

    var plannerList: some View {
        List {
            ForEach(calendarSections) { group in
                sectionBlock(for: group)
                if viewModel.groupingMode == .timeline {
                    timelineGap(after: group.section)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    @ViewBuilder
    func sectionBlock(for group: TodaySectionGroup) -> some View {
        let showHeaderPlus = !(group.section == .anytime && group.tasks.isEmpty)
        HStack {
            OrbitoaSectionPillHeader(
                title: group.section.calendarDisplayTitle,
                count: group.tasks.count,
                systemImage: group.section.systemImage,
                isExpanded: viewModel.isSectionExpanded(group.section),
                tintSurface: pillSurface(for: group.section),
                iconTint: OrbitoaColor.cosmicLatte
            ) {
                viewModel.toggleSection(group.section)
            }

            Spacer()

            if showHeaderPlus {
                warmCreamPlusButton(label: "Add task to \(group.section.calendarDisplayTitle)") {
                    presentQuickAdd(for: group.section)
                }
            }
        }
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 4, trailing: 12))

        if viewModel.isSectionExpanded(group.section) {
            if group.section == .anytime && group.tasks.isEmpty {
                emptyAnytimeRow
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 6, trailing: 16))
            } else {
                ForEach(group.tasks) { task in
                    taskRow(for: task)
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                }
            }
        }
    }

    var emptyAnytimeRow: some View {
        let isTimeline = viewModel.groupingMode == .timeline
        return Button { presentQuickAdd(for: .anytime) } label: {
            HStack(spacing: isTimeline ? 16 : 8) {
                if isTimeline {
                    Circle()
                        .fill(OrbitoaColor.tertiaryInk.opacity(0.65))
                        .frame(width: 7, height: 7)
                        .padding(.leading, 8)
                }
                Text(isTimeline ? "Add a task for anytime" : "Anytime today works")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(OrbitoaColor.secondaryInk)
                Spacer()
                Image(systemName: "plus")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(OrbitoaColor.cosmicLatteInk)
                    .frame(width: 28, height: 28)
                    .background(OrbitoaColor.cosmicLatte, in: Circle())
            }
            .padding(.horizontal, isTimeline ? 0 : OrbitoaSpacing.md)
            .padding(.vertical, isTimeline ? 8 : 0)
            .frame(minHeight: isTimeline ? 44 : 54)
            .overlay {
                if !isTimeline {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(OrbitoaColor.divider, style: StrokeStyle(lineWidth: 1.2, dash: [7, 6]))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isTimeline ? "Add a task for anytime" : "Anytime today works, add task")
    }

    @ViewBuilder
    func timelineGap(after section: TimeOfDaySection) -> some View {
        if section == .morning || section == .day {
            TodayTimelineGapRow(
                startLabel: section == .morning ? "12:00 AM" : "12:00 PM",
                endLabel: section == .morning ? "12:00 PM" : "6:00 PM",
                durationSummary: section == .morning ? "12h" : "6h",
                onAddTask: { presentQuickAdd(for: section) }
            )
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 12))
        }
    }

    func warmCreamPlusButton(label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "plus")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(OrbitoaColor.cosmicLatteInk)
                .frame(width: 28, height: 28)
                .background(OrbitoaColor.cosmicLatte, in: Circle())
        }
        .buttonStyle(.plain)
        .frame(width: 44, height: 44)
        .contentShape(Rectangle())
        .accessibilityLabel(label)
    }

    func pillSurface(for section: TimeOfDaySection) -> Color {
        switch section {
        case .anytime: return OrbitoaColor.anytimePillSurface
        case .morning: return OrbitoaColor.morningPillSurface
        case .day: return OrbitoaColor.afternoonPillSurface
        case .evening: return OrbitoaColor.eveningPillSurface
        }
    }

    func taskRow(for task: OrbitoaTask) -> some View {
        TodayTaskRowView(
            task: task,
            use24Hour: use24Hour,
            layoutMode: viewModel.groupingMode,
            onToggleComplete: {
                viewModel.toggleCompletion(for: task, in: modelContext)
                viewModel.syncWidgetSnapshots(from: allTasks)
            },
            onSelect: { activeModal = .taskQuickAction(task) },
            onStartFocus: { onStartFocus(task) },
            onMoveSection: { section in
                viewModel.moveTask(task, toSection: section, in: modelContext)
                viewModel.syncWidgetSnapshots(from: allTasks)
            },
            onMoveToTomorrow: {
                viewModel.moveToTomorrow(task, in: modelContext)
                viewModel.syncWidgetSnapshots(from: allTasks)
            },
            onReschedule: { activeModal = .scheduleTask(task) }
        )
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button {
                viewModel.toggleCompletion(for: task, in: modelContext)
                viewModel.syncWidgetSnapshots(from: allTasks)
            } label: {
                Label(
                    task.isCompleted ? "Undo" : "Complete",
                    systemImage: task.isCompleted ? "arrow.uturn.backward" : "checkmark"
                )
            }
            .tint(OrbitoaColor.success)

            Button { onStartFocus(task) } label: {
                Label("Focus", systemImage: "timer")
            }
            .tint(OrbitoaColor.cosmicLatte)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button { activeModal = .scheduleTask(task) } label: {
                Label("Schedule", systemImage: "calendar.badge.clock")
            }
            .tint(OrbitoaColor.cosmicLatte)

            Button {
                viewModel.moveToTomorrow(task, in: modelContext)
                viewModel.syncWidgetSnapshots(from: allTasks)
            } label: {
                Label("Tomorrow", systemImage: "arrow.right.to.line")
            }
            .tint(OrbitoaColor.secondaryInk)
        }
    }

    func statusBanner(message: String) -> some View {
        HStack(spacing: OrbitoaSpacing.xs) {
            Image(systemName: "sparkles")
                .font(.caption.weight(.bold))
                .foregroundStyle(OrbitoaColor.cosmicLatte)
                .accessibilityHidden(true)

            Text(message)
                .font(OrbitoaTypography.caption)
                .foregroundStyle(OrbitoaColor.primaryInk)

            Spacer()

            Button { viewModel.statusMessage = nil } label: {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(OrbitoaColor.secondaryInk)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss message")
        }
        .padding(.leading, OrbitoaSpacing.md)
        .padding(.trailing, OrbitoaSpacing.xxs)
        .background(OrbitoaColor.oledElevated, in: Capsule())
        .overlay(Capsule().strokeBorder(OrbitoaColor.divider, lineWidth: 1))
    }

    func presentQuickAdd(for section: TimeOfDaySection) {
        activeModal = .quickAdd(section: section, date: viewModel.selectedDate)
    }

    func jumpToToday() {
        if reduceMotion {
            viewModel.goToToday()
        } else {
            withAnimation(.snappy(duration: 0.22)) { viewModel.goToToday() }
        }
    }
}