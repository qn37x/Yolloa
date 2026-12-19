import SwiftData
import SwiftUI

/// Refactored To-Do screen matching Screens 01–06 with multi-list switcher, overflow options, and Edit lists flow.
public struct TodoInboxView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(sort: \OrbitoaTask.sortOrder) private var tasks: [OrbitoaTask]
    @Query(sort: \TaskList.sortOrder) private var lists: [TaskList]
    @Query private var profiles: [UserProfile]

    @State private var viewModel: TodoInboxViewModel
    @State private var isShowingNewListSheet = false
    @State private var isShowingEditLists = false
    @State private var editingList: TaskList?
    @State private var quickActionTask: OrbitoaTask?
    @State private var editingTask: OrbitoaTask?
    @State private var schedulingTask: OrbitoaTask?
    @State private var listPendingDeletion: TaskList?
    @State private var categoryTargetTask: OrbitoaTask?
    @State private var customCategoryDraft = ""
    @State private var groupOption: TodoGroupingOption = .none
    @State private var todoSortOption: TodoSortOption = .manual
    @State private var showSuggestedTasks = true
    @State private var showTaskDuration = true
    @State private var collapsedSectionKeys: Set<String> = []
    @State private var isTodoBucketExpanded = true
    @State private var isDoneBucketExpanded = false
    @State private var suggestionSeed = 0
    @State private var isShowingInlineQuickAdd = false
    @State private var quickAddTitle = ""
    @State private var quickAddDuration = 15
    @State private var quickAddListID: UUID?
    @State private var quickAddPriority: TaskPriority = .medium
    @State private var isShowingFullComposerSheet = false
    @State private var isQuickAddListening = false
    @State private var quickAddVoiceTask: Task<Void, Never>?

    private let onAddTask: () -> Void
    private let onSelectTask: (OrbitoaTask) -> Void
    private let onStartFocus: (OrbitoaTask) -> Void

    public init(
        viewModel: TodoInboxViewModel? = nil,
        onAddTask: @escaping () -> Void = {},
        onSelectTask: @escaping (OrbitoaTask) -> Void = { _ in },
        onStartFocus: @escaping (OrbitoaTask) -> Void = { _ in }
    ) {
        _viewModel = State(initialValue: viewModel ?? TodoInboxViewModel())
        self.onAddTask = onAddTask
        self.onSelectTask = onSelectTask
        self.onStartFocus = onStartFocus
    }

    public var body: some View {
        let sortedLists = viewModel.sortedLists(from: lists)
        let categories = viewModel.availableCategories(from: tasks, lists: sortedLists)
        let visibleTasks = viewModel.filteredTasks(from: tasks, todoSortOption: todoSortOption)

        mainScrollContent(sortedLists: sortedLists, categories: categories, visibleTasks: visibleTasks)
            .background(OrbitoaColor.canvas.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                TodoInboxToolbarContent(
                    streakDays: profiles.first?.currentStreakDays ?? 0,
                    completedCount: tasks.filter(\.isCompleted).count,
                    groupOption: $groupOption,
                    sortOption: $todoSortOption,
                    includeCompleted: $viewModel.criteria.includeCompleted,
                    showSuggestedTasks: $showSuggestedTasks,
                    showTaskDuration: $showTaskDuration,
                    onEditLists: { isShowingEditLists = true },
                    onNewList: { isShowingNewListSheet = true },
                    onAddTask: { openInlineQuickAdd(priority: .medium) }
                )
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { inlineQuickAddBar(sortedLists: sortedLists) }
            .overlay(alignment: .bottom) { undoOverlay }
            .sheet(isPresented: $isShowingNewListSheet) {
                TodoListEditorSheet(
                    viewModel: viewModel,
                    availableCategories: categories,
                    onSaved: { created in
                        if let created { animateChange { viewModel.selectList(created.id) } }
                    }
                )
            }
            .fullScreenCover(isPresented: $isShowingEditLists) {
                TodoEditListsView(
                    lists: sortedLists,
                    onAddList: {
                        isShowingEditLists = false
                        isShowingNewListSheet = true
                    },
                    onEditList: { list in
                        isShowingEditLists = false
                        editingList = list
                    },
                    onDeleteList: { listPendingDeletion = $0 },
                    onReorderLists: { reordered in
                        _ = viewModel.reorderLists(reordered, in: modelContext)
                    }
                )
            }
            .sheet(item: $editingList) { list in
                TodoListEditorSheet(
                    viewModel: viewModel,
                    editingList: list,
                    availableCategories: categories,
                    onDeleted: { editingList = nil }
                )
            }
            .sheet(isPresented: $isShowingFullComposerSheet) {
                TaskComposerView(
                    defaultSection: .anytime,
                    defaultListID: quickAddListID ?? viewModel.criteria.selectedListID,
                    defaultDurationMinutes: quickAddDuration,
                    defaultPriority: quickAddPriority,
                    initialTitle: quickAddTitle
                ) { _ in quickAddTitle = "" }
            }
            .sheet(item: $quickActionTask) { task in
                quickActionSheet(for: task, sortedLists: sortedLists)
            }
            .sheet(item: $editingTask) { task in
                detailSheet(for: task, sortedLists: sortedLists, categories: categories)
            }
            .sheet(item: $schedulingTask) { task in
                scheduleSheet(for: task)
            }
            .alert("Set Category", isPresented: isShowingCategoryAlert) {
                categoryAlertActions
            } message: {
                Text("Assign a category tag to organize and filter this to-do.")
            }
            .confirmationDialog(
                "Delete \"\(listPendingDeletion?.name ?? "List")\"?",
                isPresented: isShowingListDeleteConfirmation,
                titleVisibility: .visible
            ) {
                listDeleteDialogActions
            } message: {
                Text("Tasks inside this list will stay in your inbox without a list.")
            }
            .onDisappear { stopQuickAddVoice() }
    }
}

private extension TodoInboxView {
    @ViewBuilder
    func inlineQuickAddBar(sortedLists: [TaskList]) -> some View {
        if isShowingInlineQuickAdd {
            TodoInlineQuickAddBar(
                title: $quickAddTitle,
                selectedListID: $quickAddListID,
                durationMinutes: $quickAddDuration,
                lists: sortedLists,
                isListeningVoice: isQuickAddListening,
                onOpenFullComposer: {
                    stopQuickAddVoice()
                    isShowingInlineQuickAdd = false
                    isShowingFullComposerSheet = true
                },
                onToggleVoice: toggleQuickAddVoice,
                onSave: commitInlineQuickAdd,
                onDismiss: dismissInlineQuickAdd
            )
        }
    }

    func mainScrollContent(
        sortedLists: [TaskList],
        categories: [String],
        visibleTasks: [OrbitoaTask]
    ) -> some View {
        let listNamesByID = Dictionary(uniqueKeysWithValues: sortedLists.map { ($0.id, $0.name) })
        let activeListName = viewModel.criteria.selectedListID.flatMap { listNamesByID[$0] }

        return ScrollView {
            VStack(alignment: .leading, spacing: OrbitoaSpacing.md) {
                TodoListsHeaderBar(
                    lists: sortedLists,
                    selectedListID: viewModel.criteria.selectedListID,
                    onSelectList: { listID in animateChange { viewModel.selectList(listID) } },
                    onAddList: { isShowingNewListSheet = true },
                    onEditList: { editingList = $0 },
                    onDeleteList: { listPendingDeletion = $0 }
                )

                TodoActiveFiltersBar(
                    selectedListName: activeListName,
                    selectedCategory: TodoOrganizationEngine.normalizedNonEmpty(viewModel.criteria.selectedCategory),
                    onClearList: { animateChange { viewModel.selectList(nil) } },
                    onClearCategory: { animateChange { viewModel.selectCategory(nil) } }
                )

                TodoInboxTaskSectionsView(
                    groupOption: groupOption,
                    visibleTasks: visibleTasks,
                    sortedLists: sortedLists,
                    categories: categories,
                    listNamesByID: listNamesByID,
                    activeListLabel: activeListName ?? "TO-DO",
                    showTaskDuration: showTaskDuration,
                    collapsedSectionKeys: collapsedSectionKeys,
                    isTodoBucketExpanded: isTodoBucketExpanded,
                    isDoneBucketExpanded: isDoneBucketExpanded,
                    onToggleSection: toggleSectionKey,
                    onToggleTodoBucket: { animateChange { isTodoBucketExpanded.toggle() } },
                    onToggleDoneBucket: { animateChange { isDoneBucketExpanded.toggle() } },
                    onQuickAdd: openInlineQuickAdd,
                    onToggleComplete: { viewModel.toggleTaskCompletion($0, in: modelContext) },
                    onEdit: { task in
                        onSelectTask(task)
                        quickActionTask = task
                    },
                    onMoveToList: { task, targetListID in
                        animateChange { viewModel.moveTask(task, toListID: targetListID, in: modelContext) }
                    },
                    onAssignCategory: { task, category in
                        animateChange { viewModel.assignCategory(category, to: task, in: modelContext) }
                    },
                    onRequestCustomCategory: { task in
                        customCategoryDraft = task.categoryName ?? ""
                        categoryTargetTask = task
                    },
                    onStartFocus: onStartFocus,
                    onDelete: { task in animateChange { viewModel.deleteTask(task, in: modelContext) } }
                )

                if showSuggestedTasks {
                    TodoSuggestedTasksSection(
                        suggestions: displayedSuggestions,
                        showDuration: showTaskDuration,
                        onRefresh: { animateChange { suggestionSeed += 1 } },
                        onAddSuggestion: { addSuggestedTask($0) }
                    )
                }
            }
            .padding(.horizontal, OrbitoaSpacing.md)
            .padding(.vertical, OrbitoaSpacing.sm)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    var displayedSuggestions: [TodoSuggestedTask] {
        let existingTitles = Set(tasks.map { $0.title.lowercased() })
        let available = TodoSuggestedTask.catalog.filter { !existingTitles.contains($0.title.lowercased()) }
        let pool = available.isEmpty ? TodoSuggestedTask.catalog : available
        guard !pool.isEmpty else { return [] }
        let offset = suggestionSeed % pool.count
        let rotated = Array(pool[offset...]) + Array(pool[..<offset])
        return Array(rotated.prefix(4))
    }

    func openInlineQuickAdd(priority: TaskPriority) {
        quickAddPriority = priority
        quickAddListID = viewModel.criteria.selectedListID
        quickAddDuration = 15
        animateChange { isShowingInlineQuickAdd = true }
    }

    func dismissInlineQuickAdd() {
        stopQuickAddVoice()
        animateChange { isShowingInlineQuickAdd = false }
    }

    func commitInlineQuickAdd() {
        stopQuickAddVoice()
        let trimmed = quickAddTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            dismissInlineQuickAdd()
            return
        }
        let style = TaskBreakdownEngine.inferVisualStyle(forTitle: trimmed)
        let task = OrbitoaTask(
            title: trimmed,
            emoji: style.emoji,
            badgeColor: style.color,
            section: .anytime,
            priority: quickAddPriority,
            durationMinutes: quickAddDuration,
            listID: quickAddListID,
            categoryName: viewModel.criteria.selectedCategory
        )
        modelContext.insert(task)
        try? modelContext.save()
        quickAddTitle = ""
        animateChange { isShowingInlineQuickAdd = false }
    }

    func toggleQuickAddVoice() {
        if isQuickAddListening {
            stopQuickAddVoice()
            return
        }
        isQuickAddListening = true
        let client = LiveTaskVoiceCaptureClient()
        quickAddVoiceTask = Task { @MainActor in
            let authorized = await client.requestAuthorization()
            guard authorized, !Task.isCancelled else {
                isQuickAddListening = false
                return
            }
            _ = try? await client.streamLiveTranscript(localeIdentifier: nil) { partial in
                Task { @MainActor in
                    guard isQuickAddListening else { return }
                    quickAddTitle = partial
                }
            }
            isQuickAddListening = false
        }
    }

    func stopQuickAddVoice() {
        quickAddVoiceTask?.cancel()
        quickAddVoiceTask = nil
        isQuickAddListening = false
    }

    func addSuggestedTask(_ suggestion: TodoSuggestedTask) {
        let task = OrbitoaTask(
            title: suggestion.title,
            emoji: suggestion.emoji,
            badgeColor: suggestion.badgeColor,
            section: .anytime,
            priority: suggestion.priority,
            durationMinutes: suggestion.durationMinutes,
            listID: viewModel.criteria.selectedListID,
            categoryName: viewModel.criteria.selectedCategory
        )
        modelContext.insert(task)
        try? modelContext.save()
    }

    func toggleSectionKey(_ key: String) {
        animateChange {
            if collapsedSectionKeys.contains(key) {
                collapsedSectionKeys.remove(key)
            } else {
                collapsedSectionKeys.insert(key)
            }
        }
    }

    @ViewBuilder
    var undoOverlay: some View {
        if let deleted = viewModel.recentlyDeletedTask, !isShowingInlineQuickAdd {
            TodoUndoDeletionBanner(
                deletedTitle: deleted.title,
                onUndo: { animateChange { _ = viewModel.restoreLastDeletedTask(in: modelContext) } },
                onDismiss: { animateChange { viewModel.dismissUndoBanner() } }
            )
            .orbitoaAutoDismiss(id: deleted.title, after: .seconds(5.0)) {
                viewModel.dismissUndoBanner()
            }
        }
    }

    func quickActionSheet(for task: OrbitoaTask, sortedLists: [TaskList]) -> some View {
        TaskQuickActionSheet(
            task: task,
            lists: sortedLists,
            onEdit: { editingTask = task },
            onMoveToList: { targetListID in
                animateChange { viewModel.moveTask(task, toListID: targetListID, in: modelContext) }
            },
            onStartTask: { onStartFocus(task) },
            onSkipTask: { skipTaskFromInbox(task) },
            onSchedule: { schedulingTask = task }
        )
    }

    func scheduleSheet(for task: OrbitoaTask) -> some View {
        TodayScheduleSheet(
            task: task,
            initialDate: task.scheduledDate ?? Date(),
            onSaveSchedule: { chosenDate, chosenStartTime in
                task.reschedule(to: chosenDate, startTime: chosenStartTime)
                try? modelContext.save()
            },
            onMoveToAnytime: {
                task.reschedule(to: nil, startTime: nil, section: .anytime)
                try? modelContext.save()
            }
        )
        .presentationDetents([.medium, .large])
    }

    func skipTaskFromInbox(_ task: OrbitoaTask) {
        let nextOrder = (tasks.map(\.sortOrder).max() ?? 0) + 1
        task.sortOrder = nextOrder
        if task.isScheduled {
            let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
            task.reschedule(to: tomorrow, startTime: nil, section: task.section)
        }
        try? modelContext.save()
    }

    func detailSheet(for task: OrbitoaTask, sortedLists: [TaskList], categories: [String]) -> some View {
        NavigationStack {
            TodoTaskDetailView(
                task: task,
                viewModel: viewModel,
                lists: sortedLists,
                availableCategories: categories,
                onStartFocus: { focusedTask in
                    editingTask = nil
                    onStartFocus(focusedTask)
                },
                onDeleted: { editingTask = nil }
            )
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { editingTask = nil }
                }
            }
        }
    }

    @ViewBuilder
    var categoryAlertActions: some View {
        TextField("Category name", text: $customCategoryDraft)
        Button("Save") {
            if let target = categoryTargetTask {
                viewModel.assignCategory(customCategoryDraft, to: target, in: modelContext)
            }
            categoryTargetTask = nil
            customCategoryDraft = ""
        }
        Button("Cancel", role: .cancel) {
            categoryTargetTask = nil
            customCategoryDraft = ""
        }
    }

    @ViewBuilder
    var listDeleteDialogActions: some View {
        Button("Delete List", role: .destructive) {
            if let target = listPendingDeletion { viewModel.deleteList(target, in: modelContext) }
            listPendingDeletion = nil
        }
        Button("Cancel", role: .cancel) { listPendingDeletion = nil }
    }

    var isShowingCategoryAlert: Binding<Bool> {
        Binding(
            get: { categoryTargetTask != nil },
            set: { if !$0 { categoryTargetTask = nil; customCategoryDraft = "" } }
        )
    }

    var isShowingListDeleteConfirmation: Binding<Bool> {
        Binding(
            get: { listPendingDeletion != nil },
            set: { if !$0 { listPendingDeletion = nil } }
        )
    }

    func animateChange(_ action: () -> Void) {
        if reduceMotion { action() } else { withAnimation(.snappy(duration: 0.24)) { action() } }
    }
}

#Preview("To-do Inbox") {
    let config = ModelConfiguration(
        isStoredInMemoryOnly: true,
        groupContainer: .none,
        cloudKitDatabase: .none
    )
    if let container = try? ModelContainer(
        for: OrbitoaTask.self,
        SubTask.self,
        TaskList.self,
        UserProfile.self,
        configurations: config
    ) {
        let context = container.mainContext
        context.insert(
            TaskList(
                name: "Cleaning",
                details: "Specific cleaning and reset tasks, such as laundry, dishes, vacuuming, wiping surfaces.",
                emoji: "🧽",
                badgeColor: .sky,
                category: "Home",
                sortOrder: 0
            )
        )
        context.insert(OrbitoaTask(title: "Send work emails", emoji: "✉️", badgeColor: .sky, durationMinutes: 15))
        context.insert(OrbitoaTask(title: "Organize workspace", emoji: "🗂️", badgeColor: .cream, durationMinutes: 30))
        context.insert(OrbitoaTask(title: "Prepare breakfast", emoji: "🍳", badgeColor: .sage, durationMinutes: 15))
        return NavigationStack {
            TodoInboxView()
        }
        .modelContainer(container)
        .preferredColorScheme(.dark)
    }
    return EmptyView()
}
