import KanbanCodeCore

enum CardDropIntent: Equatable {
    case move
    case start
    case resume
    case archive
    case invalid(String)

    var isAllowed: Bool {
        if case .invalid = self {
            return false
        }
        return true
    }

    static func resolve(_ card: KanbanCodeCard, to column: KanbanCodeColumn, isOpenElsewhere: Bool = false) -> CardDropIntent {
        switch column {
        case .inProgress:
            // Back from Testing or Done, or worked on in a terminal of the user's.
            if isOpenElsewhere || (card.link.tmuxLink != nil && [.inReview, .done].contains(card.column)) {
                return .move
            }
            if card.link.tmuxLink != nil {
                return .invalid("Session is already running - card moves to In Progress automatically when Claude is actively working")
            }
            if card.column == .backlog && card.link.sessionLink == nil {
                return .start
            }
            if card.link.sessionLink != nil {
                return .resume
            }
            return .move

        case .allSessions:
            return .archive

        case .backlog, .waiting, .inReview, .done:
            return .move
        }
    }
}
