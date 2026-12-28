import Foundation

/// Keeps `AppState.liveSessions` current, gives open sessions to the tasks they
/// work on, and proposes tasks for the sessions left over.
@MainActor
public final class SessionTaskMatchLoop {
    private let store: BoardStore
    private let defaults: UserDefaults
    private let scan: @Sendable () -> [LiveClaudeSession]
    private let readPrompts: @Sendable (String) -> CardPrompts?
    private let ask: SessionTaskMatcher.Ask

    /// What each session was last judged on: judged again only when it changes.
    private var judged: [String: String] = [:]
    private var nextAsk = Date.distantPast

    static let dismissedKey = "dismissedTaskSuggestions"
    static let scanInterval: Duration = .seconds(4)
    static let askInterval: TimeInterval = 20
    static let retryInterval: TimeInterval = 300
    /// A session Kanban just launched is claimed by its own card first.
    static let minimumAge: TimeInterval = 20
    nonisolated static let promptLimit = 500

    public init(
        store: BoardStore,
        defaults: UserDefaults = .standard,
        scan: @escaping @Sendable () -> [LiveClaudeSession] = { LiveClaudeSessions.scan() },
        readPrompts: @escaping @Sendable (String) -> CardPrompts? = { CardPromptReader.read(path: $0) },
        ask: @escaping SessionTaskMatcher.Ask = SessionTaskMatcher.askClaude
    ) {
        self.store = store
        self.defaults = defaults
        self.scan = scan
        self.readPrompts = readPrompts
        self.ask = ask
    }

    public func run() async {
        while !Task.isCancelled {
            await pass()
            try? await Task.sleep(for: Self.scanInterval)
        }
    }

    /// The user asked for a fresh look: the next pass, seconds away, asks
    /// about every session without a task again.
    public func refresh() async {
        judged = [:]
        nextAsk = .distantPast
        await store.reconcile()
    }

    /// The user does not want a task for this session.
    public func dismiss(sessionId: String) {
        // Only open sessions are kept, so the list does not grow forever.
        let open = Set(store.state.liveSessions.map(\.id))
        defaults.set(Array(dismissed.intersection(open).union([sessionId])), forKey: Self.dismissedKey)
        store.dispatch(.taskSuggestionsChanged(store.state.taskSuggestions.filter { $0.sessionId != sessionId }))
    }

    private var dismissed: Set<String> { Set(defaults.stringArray(forKey: Self.dismissedKey) ?? []) }

    func pass(now: Date = .now) async {
        let scan = self.scan
        let live = await Task.detached(priority: .utility) { scan() }.value
        store.dispatch(.liveSessionsScanned(live))
        judged = judged.filter { id, _ in live.contains { $0.id == id } }

        guard now >= nextAsk, !store.state.isLoading,
              !store.state.links.values.contains(where: { $0.isLaunching == true }) else { return }
        let tasks = store.state.openTasks
        let suggested = Set(store.state.taskSuggestions.map(\.sessionId))
        let dismissed = self.dismissed

        var due: [(session: LiveClaudeSession, path: String, candidates: [Link], key: String)] = []
        for session in store.state.unattachedLiveSessions
        where now.timeIntervalSince(session.startedAt) >= Self.minimumAge {
            guard let path = store.state.sessions[session.id]?.jsonlPath else { continue }
            let candidates = tasks.filter { $0.canTake(session) }
            // With no task to match, one suggestion is all a session needs.
            if candidates.isEmpty, suggested.contains(session.id) || dismissed.contains(session.id) { continue }
            let key = "\(session.promptedAt?.timeIntervalSince1970 ?? 0) \(session.name ?? "") "
                + candidates.map { "\($0.id):\($0.name ?? "")" }.joined(separator: ",")
            if judged[session.id] != key { due.append((session, path, candidates, key)) }
        }
        guard !due.isEmpty else { return }

        let readPrompts = self.readPrompts
        let requests = due.map { (session: $0.session, path: $0.path, candidates: $0.candidates.map(\.id)) }
        let inputs = await Task.detached(priority: .utility) {
            requests.compactMap { request -> SessionTaskMatcher.SessionInput? in
                guard let prompts = readPrompts(request.path) else { return nil }
                let texts = (prompts.earlier.prefix(1) + prompts.typed.suffix(4)).map { String($0.prefix(Self.promptLimit)) }
                guard !texts.isEmpty else { return nil }
                return .init(id: request.session.id, name: request.session.name, folder: request.session.cwd, prompts: texts,
                             candidateTasks: request.candidates)
            }
        }.value
        for item in due { judged[item.session.id] = item.key }
        guard !inputs.isEmpty else { return }

        let offered = Set(inputs.flatMap(\.candidateTasks))
        let taskInputs = tasks.filter { offered.contains($0.id) }.map {
            SessionTaskMatcher.TaskInput(id: $0.id, title: $0.name ?? "",
                                         details: $0.promptBody.map { String($0.prefix(Self.promptLimit)) })
        }
        nextAsk = now.addingTimeInterval(Self.askInterval)
        do {
            let answers = try await ask(inputs, taskInputs)
            apply(answers, asked: Set(inputs.map(\.id)))
            store.dispatch(.taskMatchingFailed(nil))
        } catch {
            KanbanCodeLog.warn("task-match", "Matching failed: \(error.localizedDescription)")
            for item in due { judged[item.session.id] = nil }
            nextAsk = now.addingTimeInterval(Self.retryInterval)
            store.dispatch(.taskMatchingFailed(error.localizedDescription))
        }
    }

    /// The board may have changed while the model was thinking, so every
    /// answer is checked against the state of now.
    private func apply(_ answers: [SessionTaskMatcher.Answer], asked: Set<String>) {
        var suggestions = store.state.taskSuggestions
        for answer in answers where asked.contains(answer.session) {
            guard let session = store.state.unattachedLiveSessions.first(where: { $0.id == answer.session }) else { continue }
            if let task = store.state.openTasks.first(where: { $0.id == answer.task }), task.canTake(session) {
                KanbanCodeLog.info("task-match", "session=\(session.id.prefix(8)) → card=\(task.id.prefix(12))")
                store.attach(session, to: task.id)
                suggestions.removeAll { $0.sessionId == session.id }
            } else if !dismissed.contains(session.id) {
                let title = answer.title.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !title.isEmpty else { continue }
                suggestions.removeAll { $0.sessionId == session.id }
                suggestions.append(TaskSuggestion(sessionId: session.id, title: String(title.prefix(100)), summary: answer.summary))
            }
        }
        store.dispatch(.taskSuggestionsChanged(suggestions))
    }
}

extension Link {
    /// Whether the model may give this task the session: same project, and the
    /// user did not take the session off it before.
    func canTake(_ session: LiveClaudeSession) -> Bool {
        if manualOverrides.dismissedSessions?.contains(session.id) == true { return false }
        guard let projectPath, !projectPath.isEmpty else { return true }
        return session.isIn(project: projectPath)
    }
}

extension AppState {
    /// Tasks on the board no session works on yet.
    public var openTasks: [Link] {
        links.values.filter {
            ($0.boardColumn == .backlog || $0.boardColumn == .inProgress)
                && $0.sessionLink == nil && $0.tmuxLink == nil && isOwnedLocally($0)
        }.sorted { $0.id < $1.id }
    }

    /// Open sessions no card has, newest first.
    public var unattachedLiveSessions: [LiveClaudeSession] {
        let taken = Set(links.values.compactMap { $0.sessionLink?.sessionId })
        return liveSessions.filter { !taken.contains($0.id) }
    }

    /// The card's session is open in a terminal Kanban does not control.
    /// Resuming it would run the same session twice.
    public func isOpenElsewhere(_ link: Link) -> Bool {
        guard let sessionId = link.sessionLink?.sessionId,
              !(link.tmuxLink?.allSessionNames ?? []).contains(where: { tmuxSessions.contains($0) }) else { return false }
        return liveSessions.contains { $0.id == sessionId && $0.isRunning }
    }
}

/// A session the user can link to a card by hand.
public struct LinkableSession: Identifiable, Sendable, Equatable {
    public let id: String
    public let title: String
    public let folder: String
    public let isOpen: Bool
    /// The card that has the session now, and loses it.
    public let currentCard: String?
}

extension AppState {
    private static let closedSessionLimit = 30

    /// Claude sessions `cardId` can be linked to: the open ones, then the
    /// latest closed ones. A session in a terminal of a card stays with that card.
    public func linkableSessions(for cardId: String) -> [LinkableSession] {
        guard let card = links[cardId], card.tmuxLink == nil, card.effectiveAssistant == .claude,
              isOwnedLocally(card) else { return [] }
        let holders = Dictionary(
            links.values.compactMap { link in link.sessionLink.map { ($0.sessionId, link) } },
            uniquingKeysWith: { a, b in a.boardColumn != nil ? a : b })
        func item(_ id: String, title: String, folder: String, isOpen: Bool) -> LinkableSession? {
            let holder = holders[id]
            guard holder?.id != cardId, holder?.tmuxLink == nil, holder.map(isOwnedLocally) ?? true else { return nil }
            return LinkableSession(
                id: id, title: title, folder: (folder as NSString).lastPathComponent, isOpen: isOpen,
                currentCard: holder.flatMap { $0.boardColumn == nil ? nil : $0.name ?? "Untitled" })
        }
        let open = liveSessions.compactMap {
            item($0.id, title: $0.name ?? sessions[$0.id]?.displayTitle ?? "New session", folder: $0.cwd, isOpen: true)
        }
        let openIds = Set(liveSessions.map(\.id))
        let closed = sessions.values
            .filter { $0.assistant == .claude && !$0.isHeadless && $0.messageCount > 0 && !openIds.contains($0.id) }
            .sorted { $0.modifiedTime > $1.modifiedTime }
            .lazy.compactMap { item($0.id, title: $0.displayTitle, folder: $0.projectPath ?? "", isOpen: false) }
            .prefix(Self.closedSessionLimit)
        return open + closed
    }
}

extension BoardStore {
    /// Links a session the user picked, taking it off the card that has it.
    public func linkSession(_ sessionId: String, to cardId: String) {
        guard state.linkableSessions(for: cardId).contains(where: { $0.id == sessionId }) else { return }
        for holder in state.links.values where holder.sessionLink?.sessionId == sessionId {
            dispatch(.detachSession(cardId: holder.id))
        }
        dispatch(.relinkSession(cardId: cardId, sessionLink: SessionLink(
            sessionId: sessionId, sessionPath: state.sessions[sessionId]?.jsonlPath)))
    }

    public func attach(_ session: LiveClaudeSession, to cardId: String) {
        dispatch(.relinkSession(cardId: cardId, sessionLink: SessionLink(
            sessionId: session.id, sessionPath: state.sessions[session.id]?.jsonlPath)))
    }

    /// Creates the user's task for a session that is already working on it.
    public func createTask(for session: LiveClaudeSession, title: String, summary: String?) {
        guard state.unattachedLiveSessions.contains(where: { $0.id == session.id }) else { return }
        let project = state.configuredProjects.map(\.path).filter { session.isIn(project: $0) }
            .max { $0.count < $1.count }
        dispatch(.createManualTask(Link(
            name: title, projectPath: project ?? session.cwd, column: .inProgress, source: .manual, origin: .human,
            promptBody: summary,
            sessionLink: SessionLink(sessionId: session.id, sessionPath: state.sessions[session.id]?.jsonlPath))))
        dispatch(.taskSuggestionsChanged(state.taskSuggestions.filter { $0.sessionId != session.id }))
    }
}
