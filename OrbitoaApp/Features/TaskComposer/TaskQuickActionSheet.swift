import SwiftUI

/// Compact bottom sheet shown when tapping a task in To-do or Calendar/Today for quick actions.
public struct TaskQuickActionSheet: View {
    @Environment(\.dismiss) private var dismiss

    public let task: OrbitoaTask
    public let lists: [TaskList]
    public let onEdit: () -> Void
    public let onMoveToList: (UUID?) -> Void
    public let onStartTask: () -> Void
    public let onSkipTask: () -> Void
    public let onSchedule: () -> Void

    private let columns = [
        GridItem(.flexible(), spacing: OrbitoaSpacing.sm),
        GridItem(.flexible(), spacing: OrbitoaSpacing.sm)
    ]

    public init(
        task: OrbitoaTask,
        lists: [TaskList],
        onEdit: @escaping () -> Void,
        onMoveToList: @escaping (UUID?) -> Void,
        onStartTask: @escaping () -> Void,
        onSkipTask: @escaping () -> Void,
        onSchedule: @escaping () -> Void
    ) {
        self.task = task
        self.lists = lists
        self.onEdit = onEdit
        self.onMoveToList = onMoveToList
        self.onStartTask = onStartTask
        self.onSkipTask = onSkipTask
        self.onSchedule = onSchedule
    }

    private var durationDescription: String {
        let minutes = max(1, task.durationMinutes)
        return minutes == 1 ? "Takes about 1 minute" : "Takes about \(minutes) minutes"
    }

    private var resolvedListName: String {
        if let listID = task.listID,
           let matched = lists.first(where: { $0.id == listID }) {
            return matched.name
        }
        return "To-do"
    }

    public var body: some View {
        ZStack(alignment: .top) {
            sheetBackground

            VStack(spacing: OrbitoaSpacing.lg) {
                topBar

                heroSection

                metadataCard

                actionGrid
            }
            .padding(.horizontal, OrbitoaSpacing.lg)
            .padding(.top, OrbitoaSpacing.lg)
            .padding(.bottom, OrbitoaSpacing.xl)
        }
        .presentationDetents([.height(500), .large])
        .presentationDragIndicator(.hidden)
        .presentationCornerRadius(32)
    }

    private var sheetBackground: some View {
        ZStack {
            OrbitoaColor.canvas.ignoresSafeArea()
            LinearGradient(
                colors: [
                    task.badgeColor.fillColor.opacity(0.28),
                    task.badgeColor.fillColor.opacity(0.08),
                    Color.clear
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
        }
    }

    private var topBar: some View {
        OrbitoaGlassEffectContainer(spacing: OrbitoaSpacing.sm) {
            HStack {
                Button {
                    dismiss()
                    onEdit()
                } label: {
                    Text("Edit")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(OrbitoaColor.primaryInk)
                        .padding(.horizontal, 20)
                        .frame(height: 44)
                        .orbitoaGlassCapsule(isInteractive: true)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Edit task")

                Spacer()

                Button {
                    dismiss()
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(OrbitoaColor.primaryInk)
                        .frame(width: 44, height: 44)
                        .orbitoaGlassCircle(isInteractive: true)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss task sheet")
            }
        }
    }

    private var heroSection: some View {
        VStack(spacing: OrbitoaSpacing.md) {
            Circle()
                .fill(task.badgeColor.fillColor)
                .frame(width: 112, height: 112)
                .overlay {
                    Text(task.emoji)
                        .font(.system(size: 50))
                        .accessibilityHidden(true)
                }

            Text(task.title)
                .font(OrbitoaTypography.outfit(size: 30, weight: .medium, relativeTo: .title))
                .foregroundStyle(OrbitoaColor.primaryInk)
                .multilineTextAlignment(.center)
                .lineLimit(2)
        }
        .padding(.top, OrbitoaSpacing.xxs)
    }

    private var metadataCard: some View {
        VStack(spacing: 0) {
            metadataRow(systemImage: "clock", text: durationDescription)

            Divider()
                .overlay(OrbitoaColor.divider)
                .padding(.horizontal, OrbitoaSpacing.md)

            metadataRow(systemImage: "tray", text: "In \(resolvedListName)")
        }
        .background(OrbitoaColor.oledSurface, in: RoundedRectangle(cornerRadius: OrbitoaRadius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: OrbitoaRadius.card, style: .continuous)
                .strokeBorder(OrbitoaColor.hairlineBorder, lineWidth: 1)
        )
    }

    private func metadataRow(systemImage: String, text: String) -> some View {
        HStack(spacing: OrbitoaSpacing.sm) {
            Image(systemName: systemImage)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(OrbitoaColor.secondaryInk)
                .frame(width: 20)

            Text(text)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(OrbitoaColor.primaryInk)

            Spacer()
        }
        .padding(.horizontal, OrbitoaSpacing.md)
        .frame(minHeight: 48)
    }

    private var actionGrid: some View {
        LazyVGrid(columns: columns, spacing: OrbitoaSpacing.sm) {
            moveToListButton

            actionPillButton(title: "Start task", systemImage: "play.circle") {
                dismiss()
                onStartTask()
            }

            actionPillButton(title: "Skip task", systemImage: "xmark.circle") {
                dismiss()
                onSkipTask()
            }

            actionPillButton(title: "Schedule", systemImage: "calendar") {
                dismiss()
                onSchedule()
            }
        }
    }

    private var moveToListButton: some View {
        Menu {
            Button {
                onMoveToList(nil)
            } label: {
                if task.listID == nil {
                    Label("To-do", systemImage: "checkmark")
                } else {
                    Text("To-do")
                }
            }

            ForEach(lists) { list in
                Button {
                    onMoveToList(list.id)
                } label: {
                    if task.listID == list.id {
                        Label(list.name, systemImage: "checkmark")
                    } else {
                        Text(list.name)
                    }
                }
            }
        } label: {
            actionPillLabel(title: "Move to list", systemImage: "tray")
        }
        .accessibilityLabel("Move to list")
    }

    private func actionPillButton(
        title: String,
        systemImage: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            actionPillLabel(title: title, systemImage: systemImage)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    private func actionPillLabel(title: String, systemImage: String) -> some View {
        HStack(spacing: OrbitoaSpacing.xs) {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .semibold))
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundStyle(OrbitoaColor.primaryInk)
        .frame(maxWidth: .infinity, minHeight: 54)
        .padding(.horizontal, OrbitoaSpacing.sm)
        .background(OrbitoaColor.oledSurface, in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(OrbitoaColor.hairlineBorder, lineWidth: 1)
        )
    }
}

#Preview("Task Quick Action Sheet") {
    let sampleTask = OrbitoaTask(
        title: "Prepare breakfast",
        emoji: "🍳",
        badgeColor: .sage,
        durationMinutes: 15
    )
    Color.black
        .ignoresSafeArea()
        .sheet(isPresented: .constant(true)) {
            TaskQuickActionSheet(
                task: sampleTask,
                lists: [],
                onEdit: {},
                onMoveToList: { _ in },
                onStartTask: {},
                onSkipTask: {},
                onSchedule: {}
            )
        }
        .preferredColorScheme(.dark)
}
