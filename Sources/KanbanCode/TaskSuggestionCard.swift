import SwiftUI
import KanbanCodeCore

/// A proposed task at the top of Backlog, for an open session without one.
struct TaskSuggestionCard: View {
    let suggestion: TaskSuggestion
    let folder: String
    let onAdd: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Label("Suggested", systemImage: "sparkles").foregroundStyle(.secondary)
                ProjectLabel(name: folder)
            }
            .font(.app(.caption)).lineLimit(1)
            Text(suggestion.title).font(.app(.body, weight: .medium)).lineLimit(2)
            Text(suggestion.summary).font(.app(.caption)).foregroundStyle(.secondary).lineLimit(3)
            HStack {
                Button("Add Task", action: onAdd).buttonStyle(.borderedProminent)
                Button("Dismiss", action: onDismiss)
            }
            .controlSize(.small)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(RoundedRectangle(cornerRadius: 8)
            .strokeBorder(Color.secondary.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [5, 3])))
    }
}
