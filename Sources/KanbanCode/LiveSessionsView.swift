import SwiftUI
import KanbanCodeCore
import struct KanbanCodeCore.Link

/// Every Claude Code session open on this Mac, with the task it works on.
struct LiveSessionsView: View {
    var store: BoardStore
    var onDismissSuggestion: (String) -> Void

    var body: some View {
        let state = store.state
        let cards = Dictionary(
            state.links.values.compactMap { link in link.sessionLink.map { ($0.sessionId, link) } },
            uniquingKeysWith: { a, b in a.boardColumn != nil ? a : b })
        let suggestions = Dictionary(uniqueKeysWithValues: state.taskSuggestions.map { ($0.sessionId, $0) })
        ScrollView {
            LazyVStack(spacing: 8) {
                if let error = state.taskMatchingError {
                    Label("Could not match sessions to tasks: \(error)", systemImage: "exclamationmark.triangle")
                        .font(.app(.caption))
                        .foregroundStyle(.orange)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(state.liveSessions) { session in
                    LiveSessionRow(
                        session: session,
                        details: state.sessions[session.id],
                        card: cards[session.id],
                        suggestion: suggestions[session.id],
                        openTasks: state.openTasks,
                        isSelected: cards[session.id].map { $0.id == state.selectedCardId } ?? false,
                        onOpen: { store.dispatch(.selectCard(cardId: $0)) },
                        onAttach: { store.attach(session, to: $0) },
                        onDetach: { store.dispatch(.detachSession(cardId: $0)) },
                        onCreate: { title, summary in store.createTask(for: session, title: title, summary: summary) },
                        onDismissSuggestion: { onDismissSuggestion(session.id) }
                    )
                }
            }
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 16)
            .padding(.top, 60)
            .padding(.bottom, 16)
        }
        .overlay {
            if state.liveSessions.isEmpty {
                ContentUnavailableView("No open Claude sessions", systemImage: "terminal",
                                       description: Text("Start Claude Code in any terminal or in the Claude app and it shows up here."))
            }
        }
    }
}

private struct LiveSessionRow: View {
    let session: LiveClaudeSession
    let details: Session?
    let card: Link?
    let suggestion: TaskSuggestion?
    let openTasks: [Link]
    let isSelected: Bool
    let onOpen: (String) -> Void
    let onAttach: (String) -> Void
    let onDetach: (String) -> Void
    let onCreate: (String, String?) -> Void
    let onDismissSuggestion: () -> Void

    private var title: String {
        card?.name ?? suggestion?.title ?? session.name ?? details?.displayTitle ?? "New session"
    }

    private var projectName: String {
        let path = session.cwd.range(of: "/.claude/worktrees/").map { String(session.cwd[..<$0.lowerBound]) } ?? session.cwd
        return (path as NSString).lastPathComponent
    }

    private var place: String {
        let path = (session.cwd as NSString).abbreviatingWithTildeInPath
        let folder = session.isInClaudeApp ? "Claude app · \(path)" : path
        guard let branch = details?.gitBranch, !branch.isEmpty else { return folder }
        return "\(folder) · \(branch)"
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            wideRow
            narrowRow
        }
        .padding(12)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(isSelected ? Color.accentColor : .clear, lineWidth: 1.5))
        .contentShape(Rectangle())
        .onTapGesture { if let card { onOpen(card.id) } }
    }

    private var wideRow: some View {
        HStack(spacing: 12) {
            statusDot
            VStack(alignment: .leading, spacing: 3) {
                titleText
                HStack(spacing: 8) {
                    ProjectLabel(name: projectName).layoutPriority(1)
                    Text(place).foregroundStyle(.secondary).truncationMode(.middle)
                    if let tags = card?.tags { TagChips(tags: tags).layoutPriority(1) }
                }
                .font(.app(.caption))
                .lineLimit(1)
            }
            // The ideal width decides when the narrow row takes over.
            .frame(minWidth: 0, idealWidth: 240, maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .trailing, spacing: 3) {
                statusText
                promptedText
            }
            .fixedSize()
            actions
        }
    }

    /// Next to an open card the list can be as narrow as 280 points.
    private var narrowRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                statusDot
                titleText
            }
            ProjectLabel(name: projectName).font(.app(.caption)).lineLimit(1)
            HStack(spacing: 6) {
                statusText.fixedSize()
                promptedText
                Spacer(minLength: 0)
                actions
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var statusDot: some View {
        Circle()
            .fill(session.isBusy ? Color.green : Color.orange)
            .frame(width: 8, height: 8)
            .accessibilityHidden(true)
    }

    private var titleText: some View {
        Text(title).font(.app(.body, weight: .medium)).lineLimit(1)
    }

    private var statusText: some View {
        Text(session.isBusy ? "Working" : "Waiting for you")
            .font(.app(.caption)).foregroundStyle(session.isBusy ? .green : .orange)
    }

    @ViewBuilder private var promptedText: some View {
        if let prompted = session.promptedAt {
            Text(prompted, format: .relative(presentation: .named))
                .font(.app(.caption)).foregroundStyle(.tertiary).lineLimit(1)
        }
    }

    @ViewBuilder private var actions: some View {
        if let card {
            Menu(card.boardColumn?.displayName ?? "Not on board") {
                Button("Open") { onOpen(card.id) }
                Button("Detach Session from Task") { onDetach(card.id) }
                if !openTasks.isEmpty {
                    Section("Move Session to") {
                        ForEach(openTasks) { task in
                            Button(task.name ?? "Untitled") {
                                onDetach(card.id)
                                onAttach(task.id)
                            }
                        }
                    }
                }
            }
            .fixedSize()
        } else {
            Menu("No task") {
                Button("Create Task “\(title)”") { onCreate(title, suggestion?.summary) }
                if suggestion != nil { Button("Dismiss Suggestion", action: onDismissSuggestion) }
                if !openTasks.isEmpty {
                    Section("Attach to") {
                        ForEach(openTasks) { task in
                            Button(task.name ?? "Untitled") { onAttach(task.id) }
                        }
                    }
                }
            }
            .fixedSize()
        }
    }
}
