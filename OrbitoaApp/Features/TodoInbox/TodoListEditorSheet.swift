import SwiftData
import SwiftUI

/// Modal sheet for creating, editing, pinning, or deleting a `TaskList`.
public struct TodoListEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let viewModel: TodoInboxViewModel
    private let editingList: TaskList?
    private let availableCategories: [String]
    private let onSaved: (TaskList?) -> Void
    private let onDeleted: () -> Void

    @State private var name: String
    @State private var details: String
    @State private var emoji: String
    @State private var badgeColor: OrbitoaBadgeColor
    @State private var category: String
    @State private var isPinned: Bool
    @State private var showDeleteConfirmation = false
    @State private var validationError: String?

    private static let emojiPresets = [
        "📋", "🏡", "💻", "🧺", "🛒", "🧠",
        "🌿", "🎨", "📚", "✈️", "💪", "🎵"
    ]

    private static let defaultCategorySuggestions = [
        "General", "Life", "Work", "Home", "Focus", "Wellness"
    ]

    public init(
        viewModel: TodoInboxViewModel,
        editingList: TaskList? = nil,
        availableCategories: [String] = [],
        onSaved: @escaping (TaskList?) -> Void = { _ in },
        onDeleted: @escaping () -> Void = {}
    ) {
        self.viewModel = viewModel
        self.editingList = editingList
        self.availableCategories = availableCategories
        self.onSaved = onSaved
        self.onDeleted = onDeleted
        _name = State(initialValue: editingList?.name ?? "")
        _details = State(initialValue: editingList?.details ?? "")
        _emoji = State(initialValue: editingList?.emoji ?? "📋")
        _badgeColor = State(initialValue: editingList?.badgeColor ?? .cream)
        _category = State(initialValue: editingList?.category ?? "General")
        _isPinned = State(initialValue: editingList?.isPinned ?? false)
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: OrbitoaSpacing.lg) {
                    previewCard
                    nameSection
                    detailsSection
                    emojiSection
                    colorSwatchesSection
                    categorySection
                    pinSection
                    saveButton
                    if editingList != nil {
                        deleteListButton
                    }
                }
                .padding(OrbitoaSpacing.md)
            }
            .background(OrbitoaColor.canvas.ignoresSafeArea())
            .navigationTitle(editingList == nil ? "New List" : "Edit List")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
            }
            .confirmationDialog(
                "Delete \"\(TodoOrganizationEngine.validateListName(name) ?? "List")\"?",
                isPresented: $showDeleteConfirmation,
                titleVisibility: .visible
            ) {
                Button("Delete List", role: .destructive) {
                    confirmDeleteList()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Tasks in this list will stay in your To-Do inbox without a list.")
            }
        }
    }
}

private extension TodoListEditorSheet {
    var canSave: Bool {
        TodoOrganizationEngine.validateListName(name) != nil
    }

    var mergedCategorySuggestions: [String] {
        var seen: Set<String> = []
        var result: [String] = []
        for item in availableCategories + Self.defaultCategorySuggestions {
            guard let trimmed = TodoOrganizationEngine.normalizedNonEmpty(item) else {
                continue
            }
            if seen.insert(trimmed.lowercased()).inserted {
                result.append(trimmed)
            }
        }
        return result
    }

    var previewCard: some View {
        HStack(spacing: OrbitoaSpacing.md) {
            OrbitoaIconBadge(
                icon: TodoOrganizationEngine.normalizedNonEmpty(emoji) ?? "📋",
                color: badgeColor,
                size: 52
            )

            VStack(alignment: .leading, spacing: OrbitoaSpacing.xxs) {
                Text(TodoOrganizationEngine.validateListName(name) ?? "Untitled list")
                    .font(OrbitoaTypography.editorialHeadline)
                    .foregroundStyle(OrbitoaColor.primaryInk)
                    .lineLimit(1)

                HStack(spacing: OrbitoaSpacing.xs) {
                    Text(TodoOrganizationEngine.normalizedNonEmpty(category) ?? "General")
                        .font(OrbitoaTypography.caption)
                        .foregroundStyle(OrbitoaColor.secondaryInk)

                    if isPinned {
                        Label("Pinned", systemImage: "pin.fill")
                            .font(OrbitoaTypography.caption)
                            .foregroundStyle(OrbitoaColor.cosmicLatte)
                    }
                }
            }

            Spacer()
        }
        .padding(OrbitoaSpacing.md)
        .orbitoaCardStyle()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("List preview")
    }

    var nameSection: some View {
        VStack(alignment: .leading, spacing: OrbitoaSpacing.xs) {
            Text("List Name")
                .font(OrbitoaTypography.cardTitle)
                .foregroundStyle(OrbitoaColor.primaryInk)

            TextField("e.g. Cleaning, Creative Projects", text: $name)
                .font(OrbitoaTypography.cardSubtitle)
                .padding(.horizontal, OrbitoaSpacing.md)
                .frame(minHeight: 48)
                .orbitoaCardStyle(cornerRadius: OrbitoaRadius.md)
                .accessibilityLabel("List name")
                .onChange(of: name) { _, _ in
                    if validationError != nil {
                        validationError = nil
                    }
                }

            if let validationError {
                Text(validationError)
                    .font(OrbitoaTypography.caption)
                    .foregroundStyle(OrbitoaColor.destructive)
            }
        }
    }

    var detailsSection: some View {
        VStack(alignment: .leading, spacing: OrbitoaSpacing.xs) {
            Text("Description")
                .font(OrbitoaTypography.cardTitle)
                .foregroundStyle(OrbitoaColor.primaryInk)

            TextField(
                "Describe what belongs in this list (optional)",
                text: $details,
                axis: .vertical
            )
            .font(OrbitoaTypography.cardSubtitle)
            .lineLimit(2...5)
            .padding(.horizontal, OrbitoaSpacing.md)
            .padding(.vertical, OrbitoaSpacing.sm)
            .orbitoaCardStyle(cornerRadius: OrbitoaRadius.md)
            .accessibilityLabel("List description")
        }
    }

    var emojiSection: some View {
        VStack(alignment: .leading, spacing: OrbitoaSpacing.xs) {
            HStack {
                Text("Emoji")
                    .font(OrbitoaTypography.cardTitle)
                    .foregroundStyle(OrbitoaColor.primaryInk)
                Spacer()
                TextField("Custom", text: $emoji)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, OrbitoaSpacing.xs)
                    .frame(minWidth: 56, minHeight: 44)
                    .orbitoaCardStyle(cornerRadius: OrbitoaRadius.sm)
                    .accessibilityLabel("Custom emoji")
            }

            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: OrbitoaSpacing.xs), count: 6),
                spacing: OrbitoaSpacing.xs
            ) {
                ForEach(Self.emojiPresets, id: \.self) { item in
                    emojiButton(for: item)
                }
            }
        }
    }

    func emojiButton(for item: String) -> some View {
        let isSelected = emoji == item
        return Button {
            selectWithOptionalMotion {
                emoji = item
            }
        } label: {
            Text(item)
                .font(.title3)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(
                    isSelected ? OrbitoaColor.oledElevated : OrbitoaColor.elevatedSurface,
                    in: RoundedRectangle(cornerRadius: OrbitoaRadius.sm, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: OrbitoaRadius.sm, style: .continuous)
                        .strokeBorder(
                            isSelected ? OrbitoaColor.cosmicLatte : OrbitoaColor.divider,
                            lineWidth: isSelected ? 2 : 1
                        )
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Emoji \(item)")
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    var colorSwatchesSection: some View {
        VStack(alignment: .leading, spacing: OrbitoaSpacing.xs) {
            Text("Badge Color")
                .font(OrbitoaTypography.cardTitle)
                .foregroundStyle(OrbitoaColor.primaryInk)

            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: OrbitoaSpacing.xs), count: 4),
                spacing: OrbitoaSpacing.xs
            ) {
                ForEach(OrbitoaBadgeColor.allCases) { swatch in
                    colorSwatchButton(for: swatch)
                }
            }
        }
    }

    func colorSwatchButton(for swatch: OrbitoaBadgeColor) -> some View {
        let isSelected = badgeColor == swatch
        return Button {
            selectWithOptionalMotion {
                badgeColor = swatch
            }
        } label: {
            HStack(spacing: OrbitoaSpacing.xxs) {
                Circle()
                    .fill(swatch.fillColor)
                    .frame(width: 20, height: 20)
                    .overlay(
                        Circle().strokeBorder(OrbitoaColor.divider, lineWidth: 1)
                    )
                Text(swatch.displayName)
                    .font(OrbitoaTypography.caption)
                    .foregroundStyle(OrbitoaColor.primaryInk)
                    .lineLimit(1)
            }
            .padding(.horizontal, OrbitoaSpacing.xs)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(
                isSelected ? OrbitoaColor.oledElevated : OrbitoaColor.elevatedSurface,
                in: RoundedRectangle(cornerRadius: OrbitoaRadius.sm, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: OrbitoaRadius.sm, style: .continuous)
                    .strokeBorder(
                        isSelected ? OrbitoaColor.cosmicLatte : OrbitoaColor.divider,
                        lineWidth: isSelected ? 2 : 1
                    )
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(swatch.displayName) color")
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

private extension TodoListEditorSheet {
    var categorySection: some View {
        VStack(alignment: .leading, spacing: OrbitoaSpacing.xs) {
            Text("Category Tag")
                .font(OrbitoaTypography.cardTitle)
                .foregroundStyle(OrbitoaColor.primaryInk)

            TextField("Category (e.g. Life, Work)", text: $category)
                .font(OrbitoaTypography.cardSubtitle)
                .padding(.horizontal, OrbitoaSpacing.md)
                .frame(minHeight: 48)
                .orbitoaCardStyle(cornerRadius: OrbitoaRadius.md)
                .accessibilityLabel("Category tag")

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: OrbitoaSpacing.xs) {
                    ForEach(mergedCategorySuggestions, id: \.self) { suggestion in
                        let isSelected = category.trimmingCharacters(in: .whitespacesAndNewlines)
                            .localizedCaseInsensitiveCompare(suggestion) == .orderedSame
                        Button {
                            selectWithOptionalMotion {
                                category = suggestion
                            }
                        } label: {
                            Text(suggestion)
                                .font(
                                    isSelected
                                        ? OrbitoaTypography.caption.weight(.bold)
                                        : OrbitoaTypography.caption
                                )
                                .foregroundStyle(
                                    isSelected ? OrbitoaColor.cosmicLatteInk : OrbitoaColor.primaryInk
                                )
                                .padding(.horizontal, OrbitoaSpacing.sm)
                                .frame(minHeight: 44)
                                .background(
                                    isSelected ? OrbitoaColor.cosmicLatte : OrbitoaColor.oledElevated,
                                    in: Capsule()
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Category \(suggestion)")
                        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                    }
                }
            }
        }
    }

    var pinSection: some View {
        Toggle(isOn: $isPinned) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Pin list")
                    .font(OrbitoaTypography.cardTitle)
                    .foregroundStyle(OrbitoaColor.primaryInk)
                Text("Pinned lists appear first in your To-Do shelf.")
                    .font(OrbitoaTypography.caption)
                    .foregroundStyle(OrbitoaColor.secondaryInk)
            }
        }
        .tint(OrbitoaColor.cosmicLatte)
        .padding(OrbitoaSpacing.md)
        .orbitoaCardStyle()
    }

    var saveButton: some View {
        OrbitoaPrimaryButton(
            title: editingList == nil ? "Create List" : "Save Changes",
            trailingSystemImage: "checkmark",
            isEnabled: canSave
        ) {
            saveList()
        }
    }

    var deleteListButton: some View {
        Button(role: .destructive) {
            showDeleteConfirmation = true
        } label: {
            Label("Delete List", systemImage: "trash")
                .font(OrbitoaTypography.ctaLabel)
                .foregroundStyle(OrbitoaColor.destructive)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(
                    OrbitoaColor.elevatedSurface,
                    in: Capsule()
                )
                .overlay(
                    Capsule()
                        .strokeBorder(OrbitoaColor.destructive.opacity(0.35), lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Delete list")
        .accessibilityHint("Deletes this list and keeps its tasks in your inbox")
    }
}

private extension TodoListEditorSheet {
    func selectWithOptionalMotion(_ action: () -> Void) {
        if reduceMotion {
            action()
        } else {
            withAnimation(.snappy(duration: 0.2)) {
                action()
            }
        }
    }

    func saveList() {
        if let editingList {
            let draft = TodoListDraft(
                name: name, details: details, emoji: emoji,
                color: badgeColor, category: category, isPinned: isPinned
            )
            guard viewModel.updateList(editingList, with: draft, in: modelContext) else {
                validationError = "Please enter a non-empty list name."
                return
            }
            onSaved(editingList)
            dismiss()
        } else {
            guard let created = viewModel.createList(
                name: name, details: details, emoji: emoji, color: badgeColor,
                category: category, isPinned: isPinned, in: modelContext
            ) else {
                validationError = "Please enter a non-empty list name."
                return
            }
            onSaved(created)
            dismiss()
        }
    }

    func confirmDeleteList() {
        guard let editingList else { return }
        viewModel.deleteList(editingList, in: modelContext)
        onDeleted()
        dismiss()
    }
}
