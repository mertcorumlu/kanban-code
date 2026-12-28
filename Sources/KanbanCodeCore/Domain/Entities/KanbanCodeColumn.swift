import Foundation

/// The columns on the Kanban board, in display order.
public enum KanbanCodeColumn: String, Codable, CaseIterable, Sendable {
    case backlog
    case inProgress = "in_progress"
    case waiting = "requires_attention"
    case inReview = "in_review"
    case done
    case allSessions = "all_sessions"

    public var displayName: String {
        switch self {
        case .backlog: "Backlog"
        case .inProgress: "In Progress"
        case .waiting: "Waiting"
        case .inReview: "Testing"
        case .done: "Done"
        case .allSessions: "All Sessions"
        }
    }

    /// The columns of the board view. The others are states of a card inside
    /// In Progress (`waiting`) or off the board (`allSessions`).
    public static let boardColumns: [KanbanCodeColumn] = [.backlog, .inProgress, .inReview, .done]

    public var allowsBoardTaskCreation: Bool {
        self != .allSessions
    }
}

extension Link {
    /// Where the board shows the card, nil when it does not: the board holds
    /// only the tasks the user created, not sessions or agents' cards.
    public var boardColumn: KanbanCodeColumn? {
        guard source != .discovered, !isAgentCreated, parentCardId == nil, !manuallyArchived else { return nil }
        switch column {
        case .backlog, .inReview, .done: return column
        // A task whose session went quiet is unfinished, not archived.
        case .inProgress, .waiting, .allSessions: return .inProgress
        }
    }
}
