import SwiftUI

struct TodoTaskSubtasksSection: View {
    let task: OrbitoaTask
    @Binding var newSubtaskTitle: String
    let onAddSubtask: () -> Void
    let onToggleSubtask: (SubTask) -> Void
    let onDeleteSubtask: (SubTask) -> Void

    private var sortedSubtasks: [SubTask] {
        guard !task.isDeleted, task.modelContext != nil else {
            return []
        }
        return task.subtasks.sorted { $0.sortOrder < $1.sortOrder }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: OrbitoaSpacing.xs) {
            HStack {
                Text("Checklist")
                    .font(OrbitoaTypography.cardTitle)
                    .foregroundStyle(OrbitoaColor.primaryInk)
                Spacer()
                if !task.isDeleted, task.modelContext != nil, !task.subtasks.isEmpty {
                    Text("\(task.completedSubtaskCount)/\(task.subtasks.count)")
                        .font(OrbitoaTypography.caption)
                        .foregroundStyle(OrbitoaColor.secondaryInk)
                }
            }

            VStack(spacing: OrbitoaSpacing.xs) {
                ForEach(sortedSubtasks) { subtask in
                    subtaskRow(subtask)
                }

                HStack(spacing: OrbitoaSpacing.xs) {
                    TextField("Add a step...", text: $newSubtaskTitle)
                        .font(OrbitoaTypography.cardSubtitle)
                        .padding(.horizontal, OrbitoaSpacing.md)
                        .frame(minHeight: 44)
                        .orbitoaCardStyle(cornerRadius: OrbitoaRadius.md)
                        .onSubmit(onAddSubtask)
                        .accessibilityLabel("New checklist step")

                    Button(action: onAddSubtask) {
                        Image(systemName: "plus")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(OrbitoaColor.invertedInk)
                            .frame(width: 44, height: 44)
                            .background(
                                TodoOrganizationEngine.normalizedNonEmpty(newSubtaskTitle) == nil
                                    ? OrbitoaColor.tertiaryInk
                                    : OrbitoaColor.periwinkleAccent,
                                in: Circle()
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(TodoOrganizationEngine.normalizedNonEmpty(newSubtaskTitle) == nil)
                    .accessibilityLabel("Add step")
                }
            }
        }
    }

    private func subtaskRow(_ subtask: SubTask) -> some View {
        HStack(spacing: OrbitoaSpacing.xs) {
            Button {
                onToggleSubtask(subtask)
            } label: {
                HStack(spacing: OrbitoaSpacing.sm) {
                    Image(
                        systemName: subtask.isCompleted ? "checkmark.circle.fill" : "circle"
                    )
                    .font(.body.weight(.semibold))
                    .foregroundStyle(
                        subtask.isCompleted ? OrbitoaColor.success : OrbitoaColor.tertiaryInk
                    )

                    Text(subtask.title)
                        .font(OrbitoaTypography.cardSubtitle)
                        .foregroundStyle(
                            subtask.isCompleted ? OrbitoaColor.secondaryInk : OrbitoaColor.primaryInk
                        )
                        .strikethrough(subtask.isCompleted)
                        .multilineTextAlignment(.leading)

                    Spacer()
                }
                .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(subtask.title)
            .accessibilityValue(subtask.isCompleted ? "Completed" : "Incomplete")

            Button(role: .destructive) {
                onDeleteSubtask(subtask)
            } label: {
                Image(systemName: "minus.circle")
                    .foregroundStyle(OrbitoaColor.tertiaryInk)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove step \(subtask.title)")
        }
        .padding(.horizontal, OrbitoaSpacing.sm)
        .orbitoaCardStyle(cornerRadius: OrbitoaRadius.md)
    }
}
