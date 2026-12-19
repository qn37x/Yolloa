import SwiftUI

struct TodoTaskDetailHeaderCard: View {
    let task: OrbitoaTask
    let emoji: String
    let badgeColor: OrbitoaBadgeColor
    let titlePreview: String
    let priority: TaskPriority
    let durationMinutes: Int
    let onToggleComplete: () -> Void
    let onStartFocus: (() -> Void)?

    var body: some View {
        HStack(spacing: OrbitoaSpacing.md) {
            OrbitoaIconBadge(
                icon: TodoOrganizationEngine.normalizedNonEmpty(emoji) ?? "✅",
                color: badgeColor,
                size: 48
            )

            VStack(alignment: .leading, spacing: OrbitoaSpacing.xxs) {
                Text(titlePreview)
                    .font(OrbitoaTypography.editorialHeadline)
                    .foregroundStyle(OrbitoaColor.primaryInk)
                    .strikethrough(task.isCompleted)
                    .lineLimit(2)

                Text("\(max(1, durationMinutes)) min • \(priority.displayName) priority")
                    .font(OrbitoaTypography.caption)
                    .foregroundStyle(OrbitoaColor.secondaryInk)
            }

            Spacer(minLength: OrbitoaSpacing.xs)

            if let onStartFocus {
                Button(action: onStartFocus) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(OrbitoaColor.periwinkleAccent)
                        .frame(width: 44, height: 44)
                        .background(OrbitoaColor.lavenderSurface, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Start focus session")
            }

            Button(action: onToggleComplete) {
                Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(task.isCompleted ? OrbitoaColor.success : OrbitoaColor.tertiaryInk)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(task.isCompleted ? "Mark incomplete" : "Mark complete")
        }
        .padding(OrbitoaSpacing.md)
        .orbitoaCardStyle()
    }
}

struct TodoTaskCoreFieldsSection: View {
    @Binding var title: String
    @Binding var notes: String
    @Binding var priority: TaskPriority
    @Binding var durationMinutes: Int
    @Binding var validationError: String?

    private static let durationPresets = [10, 15, 30, 45, 60, 90]

    var body: some View {
        VStack(alignment: .leading, spacing: OrbitoaSpacing.sm) {
            Text("Details")
                .font(OrbitoaTypography.cardTitle)
                .foregroundStyle(OrbitoaColor.primaryInk)

            TextField("To-do title", text: $title)
                .font(OrbitoaTypography.cardSubtitle)
                .padding(.horizontal, OrbitoaSpacing.md)
                .frame(minHeight: 48)
                .orbitoaCardStyle(cornerRadius: OrbitoaRadius.md)
                .accessibilityLabel("To-do title")
                .onChange(of: title) { _, _ in
                    if validationError != nil {
                        validationError = nil
                    }
                }

            if let validationError {
                Text(validationError)
                    .font(OrbitoaTypography.caption)
                    .foregroundStyle(OrbitoaColor.destructive)
            }

            TextField("Notes or context", text: $notes, axis: .vertical)
                .font(OrbitoaTypography.cardSubtitle)
                .lineLimit(3...6)
                .padding(OrbitoaSpacing.md)
                .orbitoaCardStyle(cornerRadius: OrbitoaRadius.md)
                .accessibilityLabel("Notes")

            Picker("Priority", selection: $priority) {
                ForEach(TaskPriority.allCases) { level in
                    Text(level.displayName).tag(level)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityLabel("Priority")

            durationSelector
        }
    }

    private var durationSelector: some View {
        VStack(alignment: .leading, spacing: OrbitoaSpacing.xs) {
            Stepper(value: $durationMinutes, in: 1...480, step: 5) {
                HStack {
                    Text("Duration")
                        .font(OrbitoaTypography.cardSubtitle)
                        .foregroundStyle(OrbitoaColor.primaryInk)
                    Spacer()
                    Text("\(durationMinutes) min")
                        .font(OrbitoaTypography.cardTitle)
                        .foregroundStyle(OrbitoaColor.periwinkleAccent)
                }
            }
            .padding(.horizontal, OrbitoaSpacing.md)
            .frame(minHeight: 48)
            .orbitoaCardStyle(cornerRadius: OrbitoaRadius.md)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: OrbitoaSpacing.xs) {
                    ForEach(Self.durationPresets, id: \.self) { minutes in
                        let selected = durationMinutes == minutes
                        Button {
                            durationMinutes = minutes
                        } label: {
                            Text("\(minutes)m")
                                .font(selected ? OrbitoaTypography.caption.weight(.bold) : OrbitoaTypography.caption)
                                .foregroundStyle(selected ? OrbitoaColor.invertedInk : OrbitoaColor.primaryInk)
                                .padding(.horizontal, OrbitoaSpacing.sm)
                                .frame(minHeight: 44)
                                .background(
                                    selected ? OrbitoaColor.periwinkleAccent : OrbitoaColor.lavenderSurface,
                                    in: Capsule()
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(minutes) minutes")
                        .accessibilityAddTraits(selected ? [.isSelected] : [])
                    }
                }
            }
        }
    }
}

struct TodoTaskOrganizationSection: View {
    let lists: [TaskList]
    @Binding var selectedListID: UUID?
    @Binding var categoryText: String
    let suggestedCategories: [String]
    let reduceMotion: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: OrbitoaSpacing.sm) {
            Text("List & Category")
                .font(OrbitoaTypography.cardTitle)
                .foregroundStyle(OrbitoaColor.primaryInk)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: OrbitoaSpacing.xs) {
                    listPill(title: "Inbox", emoji: "📥", isSelected: selectedListID == nil) {
                        select { selectedListID = nil }
                    }
                    ForEach(lists) { list in
                        listPill(title: list.name, emoji: list.emoji, isSelected: selectedListID == list.id) {
                            select { selectedListID = list.id }
                        }
                    }
                }
            }

            HStack(spacing: OrbitoaSpacing.xs) {
                TextField("Category tag (optional)", text: $categoryText)
                    .font(OrbitoaTypography.cardSubtitle)
                    .padding(.horizontal, OrbitoaSpacing.md)
                    .frame(minHeight: 48)
                    .orbitoaCardStyle(cornerRadius: OrbitoaRadius.md)
                    .accessibilityLabel("Category")

                if !categoryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button {
                        select { categoryText = "" }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title3)
                            .foregroundStyle(OrbitoaColor.tertiaryInk)
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear category")
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: OrbitoaSpacing.xs) {
                    ForEach(suggestedCategories, id: \.self) { category in
                        categoryChip(for: category)
                    }
                }
            }
        }
    }

    private func categoryChip(for category: String) -> some View {
        let isSelected = categoryText.trimmingCharacters(in: .whitespacesAndNewlines)
            .localizedCaseInsensitiveCompare(category) == .orderedSame
        return Button {
            select { categoryText = category }
        } label: {
            Text(category)
                .font(
                    isSelected
                        ? OrbitoaTypography.caption.weight(.bold)
                        : OrbitoaTypography.caption
                )
                .foregroundStyle(isSelected ? OrbitoaColor.invertedInk : OrbitoaColor.primaryInk)
                .padding(.horizontal, OrbitoaSpacing.sm)
                .frame(minHeight: 44)
                .background(
                    isSelected ? OrbitoaColor.periwinkleAccent : OrbitoaColor.lavenderSurface,
                    in: Capsule()
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Category \(category)")
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    private func listPill(
        title: String,
        emoji: String,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: OrbitoaSpacing.xxs) {
                Text(emoji)
                Text(title)
                    .font(isSelected ? OrbitoaTypography.caption.weight(.bold) : OrbitoaTypography.caption)
                    .lineLimit(1)
            }
            .foregroundStyle(isSelected ? OrbitoaColor.invertedInk : OrbitoaColor.primaryInk)
            .padding(.horizontal, OrbitoaSpacing.sm)
            .frame(minHeight: 44)
            .background(
                isSelected ? OrbitoaColor.periwinkleAccent : OrbitoaColor.elevatedSurface,
                in: Capsule()
            )
            .overlay(
                Capsule()
                    .strokeBorder(isSelected ? Color.clear : OrbitoaColor.divider, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Move to \(title)")
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    private func select(_ action: () -> Void) {
        if reduceMotion {
            action()
        } else {
            withAnimation(.snappy(duration: 0.2)) {
                action()
            }
        }
    }
}

struct TodoTaskAppearanceSection: View {
    @Binding var emoji: String
    @Binding var badgeColor: OrbitoaBadgeColor
    let reduceMotion: Bool

    private static let emojiOptions = ["✅", "💳", "🧠", "🧺", "💻", "🌿", "📚", "☀️"]

    var body: some View {
        VStack(alignment: .leading, spacing: OrbitoaSpacing.xs) {
            Text("Badge")
                .font(OrbitoaTypography.cardTitle)
                .foregroundStyle(OrbitoaColor.primaryInk)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: OrbitoaSpacing.xs) {
                    ForEach(Self.emojiOptions, id: \.self) { symbol in
                        let selected = emoji == symbol
                        Button {
                            apply { emoji = symbol }
                        } label: {
                            Text(symbol)
                                .font(.title3)
                                .frame(width: 44, height: 44)
                                .background(
                                    selected ? OrbitoaColor.lavenderSurface : OrbitoaColor.elevatedSurface,
                                    in: Circle()
                                )
                                .overlay(
                                    Circle()
                                        .strokeBorder(
                                            selected ? OrbitoaColor.periwinkleAccent : OrbitoaColor.divider,
                                            lineWidth: selected ? 2 : 1
                                        )
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Emoji \(symbol)")
                        .accessibilityAddTraits(selected ? [.isSelected] : [])
                    }
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: OrbitoaSpacing.xs) {
                    ForEach(OrbitoaBadgeColor.allCases) { swatch in
                        let selected = badgeColor == swatch
                        Button {
                            apply { badgeColor = swatch }
                        } label: {
                            Circle()
                                .fill(swatch.fillColor)
                                .frame(width: 36, height: 36)
                                .overlay(
                                    Circle()
                                        .strokeBorder(
                                            selected ? OrbitoaColor.periwinkleAccent : OrbitoaColor.divider,
                                            lineWidth: selected ? 2.5 : 1
                                        )
                                )
                                .frame(width: 44, height: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(swatch.displayName) badge color")
                        .accessibilityAddTraits(selected ? [.isSelected] : [])
                    }
                }
            }
        }
    }

    private func apply(_ action: () -> Void) {
        if reduceMotion {
            action()
        } else {
            withAnimation(.snappy(duration: 0.2)) {
                action()
            }
        }
    }
}
