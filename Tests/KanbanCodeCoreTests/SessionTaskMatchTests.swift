import Foundation
import Testing
@testable import KanbanCodeCore

@Suite("Live Claude sessions")
struct LiveClaudeSessionsTests {
    @Test("Lists running interactive and background sessions, and skips dead, headless, spare and broken ones")
    func scan() throws {
        let dir = NSTemporaryDirectory() + "live-sessions-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: dir) }
        let pid = ProcessInfo.processInfo.processIdentifier
        func write(_ name: String, _ text: String) throws {
            try text.write(toFile: dir + "/" + name, atomically: true, encoding: .utf8)
        }
        try write("1.json", #"{"pid":\#(pid),"sessionId":"open","cwd":"/repo","kind":"interactive","status":"busy","startedAt":1000,"promptedAt":2000}"#)
        try write("2.json", #"{"pid":99999999,"sessionId":"dead","cwd":"/repo","kind":"interactive"}"#)
        try write("3.json", #"{"pid":\#(pid),"sessionId":"script","cwd":"/repo","kind":"headless"}"#)
        try write("4.json", "{")
        try write("5.json", #"{"pid":\#(pid),"sessionId":"background","cwd":"/repo/.claude/worktrees/w","kind":"bg","status":"busy","startedAt":500,"promptedAt":2000}"#)
        try write("6.json", #"{"pid":\#(pid),"sessionId":"spare","cwd":"/repo","kind":"bg","status":"idle","startedAt":500}"#)
        try write("1.abc.key", "secret")

        let found = LiveClaudeSessions.scan(directory: dir, appDirectory: dir + "/app")
        #expect(found.map(\.id) == ["open", "background"])
        #expect(found.first?.agentState == .coding)
        try write("1.json", #"{"pid":\#(pid),"sessionId":"open","cwd":"/repo","kind":"interactive","startedAt":1000,"status":"waiting","waitingFor":"input needed"}"#)
        #expect(LiveClaudeSessions.scan(directory: dir, appDirectory: dir + "/app").first?.agentState == .asking)
        #expect(found.first?.promptedAt == Date(timeIntervalSince1970: 2))
        #expect(LiveClaudeSessions.scan(directory: dir + "/missing", appDirectory: dir + "/app").isEmpty)
    }

    @Test("Lists recent sessions of the Claude app, and takes the process of one that is replying")
    func claudeApp() throws {
        let dir = NSTemporaryDirectory() + "app-sessions-\(UUID().uuidString)"
        let app = dir + "/app/account/org"
        try FileManager.default.createDirectory(atPath: app, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: dir) }
        let now = Date.now
        let recent = (now.timeIntervalSince1970 - 3600) * 1000
        let old = (now.timeIntervalSince1970 - 8 * 24 * 3600) * 1000
        func write(_ id: String, archived: Bool = false, active: Double) throws {
            try #"{"cliSessionId":"\#(id)","cwd":"/repo","title":"T","isArchived":\#(archived),"createdAt":\#(old),"lastActivityAt":\#(active)}"#
                .write(toFile: app + "/local_\(id).json", atomically: true, encoding: .utf8)
        }
        try write("idle", active: recent)
        try write("replying", active: recent)
        try write("archived", archived: true, active: recent)
        try write("old", active: old)
        try #"{"cwd":"/repo","lastActivityAt":\#(recent)}"#.write(toFile: app + "/local_new.json", atomically: true, encoding: .utf8)
        try "[]".write(toFile: app + "/scheduled-tasks.json", atomically: true, encoding: .utf8)
        let pid = ProcessInfo.processInfo.processIdentifier
        try #"{"pid":\#(pid),"sessionId":"replying","cwd":"/repo","kind":"sdk","status":"busy"}"#
            .write(toFile: dir + "/1.json", atomically: true, encoding: .utf8)

        let found = Dictionary(uniqueKeysWithValues: LiveClaudeSessions.scan(directory: dir, appDirectory: dir + "/app", now: now)
            .map { ($0.id, $0) })
        #expect(Set(found.keys) == ["idle", "replying"])
        #expect(found["idle"]?.isInClaudeApp == true)
        #expect(found["idle"]?.isRunning == false)
        #expect(found["idle"]?.name == "T")
        #expect(found["replying"]?.isInClaudeApp == true)
        #expect(found["replying"]?.agentState == .coding)
        #expect(found["idle"]?.agentState == .idle)
        #expect(found["replying"]?.isRunning == true)
    }

    @Test("A folder that only starts with the project's name is another project")
    func projectBoundary() {
        #expect(LiveClaudeSession(id: "s", pid: 1, cwd: "/repo/sub").isIn(project: "/repo"))
        #expect(!LiveClaudeSession(id: "s", pid: 1, cwd: "/repo-two").isIn(project: "/repo"))
    }
}

@Suite("Session task matching")
@MainActor
struct SessionTaskMatchTests {
    private final class Calls: @unchecked Sendable {
        var inputs: [[SessionTaskMatcher.SessionInput]] = []
    }

    private struct Down: Error {}

    private let pid = ProcessInfo.processInfo.processIdentifier

    private func makeStore(_ links: [Link], sessions: [String] = ["s1"]) -> BoardStore {
        let dir = NSTemporaryDirectory() + "match-\(UUID().uuidString)"
        let coordination = CoordinationStore(basePath: dir)
        let store = BoardStore(
            effectHandler: EffectHandler(coordinationStore: coordination,
                                         queuedPromptJournal: QueuedPromptJournal(basePath: dir)),
            discovery: EmptyDiscovery(), coordinationStore: coordination)
        store.dispatch(.reconciled(ReconciliationResult(
            links: links,
            sessions: sessions.map { Session(id: $0, projectPath: "/repo", jsonlPath: "/t/\($0).jsonl") },
            activityMap: [:], tmuxSessions: [])))
        return store
    }

    private func makeLoop(
        _ store: BoardStore, live: [LiveClaudeSession], calls: Calls = Calls(),
        answer: @escaping @Sendable ([SessionTaskMatcher.SessionInput]) throws -> [SessionTaskMatcher.Answer]
    ) -> SessionTaskMatchLoop {
        SessionTaskMatchLoop(
            store: store, defaults: UserDefaults(suiteName: "match-\(UUID().uuidString)")!,
            scan: { live }, readPrompts: { _ in CardPrompts(typed: ["fix the login"]) },
            ask: { sessions, _ in calls.inputs.append(sessions); return try answer(sessions) })
    }

    private func session(_ id: String = "s1", cwd: String = "/repo") -> LiveClaudeSession {
        LiveClaudeSession(id: id, pid: pid, cwd: cwd)
    }

    private func task(_ id: String = "card_1", project: String? = "/repo") -> Link {
        Link(id: id, name: "Fix login", projectPath: project, column: .backlog, source: .manual)
    }

    @Test("A matched session is attached and its task moves to In Progress")
    func attaches() async {
        let store = makeStore([task()])
        await makeLoop(store, live: [session()]) { _ in
            [.init(session: "s1", task: "card_1", title: "Fix login", summary: "x")]
        }.pass()
        let link = store.state.links["card_1"]
        #expect(link?.sessionLink?.sessionId == "s1")
        #expect(link?.sessionLink?.sessionPath == "/t/s1.jsonl")
        #expect(link?.boardColumn == .inProgress)
        #expect(store.state.taskSuggestions.isEmpty)
    }

    @Test("A session is never given a task of another project, whatever the model says")
    func otherProject() async {
        let store = makeStore([task(project: "/other")])
        await makeLoop(store, live: [session()]) { _ in
            [.init(session: "s1", task: "card_1", title: "Fix login", summary: "x")]
        }.pass()
        #expect(store.state.links["card_1"]?.sessionLink == nil)
        #expect(store.state.taskSuggestions.map(\.title) == ["Fix login"])
    }

    @Test("A project typed with ~ is the same folder, on new and on saved cards")
    func tildeProject() async throws {
        let home = NSHomeDirectory()
        #expect(task(project: "~/repo/").projectPath == home + "/repo")
        let saved = #"{"id":"card_1","name":"Fix login","column":"backlog","source":"manual","projectPath":"~/repo"}"#
        let card = try JSONDecoder().decode(Link.self, from: Data(saved.utf8))
        let store = makeStore([card])
        await makeLoop(store, live: [session(cwd: home + "/repo")]) { _ in
            [.init(session: "s1", task: "card_1", title: "Fix login", summary: "x")]
        }.pass()
        #expect(store.state.links["card_1"]?.sessionLink?.sessionId == "s1")
    }

    @Test("One task goes to one session")
    func oneSessionPerTask() async {
        let store = makeStore([task()], sessions: ["s1", "s2"])
        await makeLoop(store, live: [session("s1"), session("s2")]) { _ in
            ["s1", "s2"].map { .init(session: $0, task: "card_1", title: "T \($0)", summary: "x") }
        }.pass()
        #expect(store.state.links["card_1"]?.sessionLink?.sessionId == "s1")
        #expect(store.state.taskSuggestions.map(\.sessionId) == ["s2"])
    }

    @Test("The model is asked again only when something changed")
    func asksOnce() async {
        let store = makeStore([task()])
        let calls = Calls()
        let loop = makeLoop(store, live: [session()], calls: calls) { _ in
            [.init(session: "s1", task: nil, title: "Other work", summary: "x")]
        }
        await loop.pass()
        await loop.pass(now: .now.addingTimeInterval(1000))
        #expect(calls.inputs.count == 1)
        store.dispatch(.createManualTask(task("card_2")))
        await loop.pass(now: .now.addingTimeInterval(2000))
        #expect(calls.inputs.count == 2)
    }

    @Test("Refresh asks again at once, though nothing changed")
    func refreshAsks() async {
        let store = makeStore([task()])
        let calls = Calls()
        let loop = makeLoop(store, live: [session()], calls: calls) { _ in
            [.init(session: "s1", task: nil, title: "Other work", summary: "x")]
        }
        let start = Date.now
        await loop.pass(now: start)
        await loop.refresh()
        store.dispatch(.reconciled(ReconciliationResult(
            links: [task()], sessions: [Session(id: "s1", projectPath: "/repo", jsonlPath: "/t/s1.jsonl")],
            activityMap: [:], tmuxSessions: [])))
        await loop.pass(now: start.addingTimeInterval(1))
        #expect(calls.inputs.count == 2)
    }

    @Test("A failed call is reported and tried again later")
    func failure() async {
        let store = makeStore([task()])
        let calls = Calls()
        let loop = makeLoop(store, live: [session()], calls: calls) { _ in throw Down() }
        await loop.pass()
        #expect(store.state.taskMatchingError != nil)
        await loop.pass(now: .now.addingTimeInterval(100))
        #expect(calls.inputs.count == 1)
        await loop.pass(now: .now.addingTimeInterval(400))
        #expect(calls.inputs.count == 2)
    }

    @Test("A dismissed suggestion stays away, and adding one creates an attached task")
    func suggestions() async throws {
        let store = makeStore([], sessions: ["s1", "s2"])
        let loop = makeLoop(store, live: [session("s1"), session("s2")]) { inputs in
            inputs.map { .init(session: $0.id, task: nil, title: "Work \($0.id)", summary: "x") }
        }
        await loop.pass()
        #expect(store.state.taskSuggestions.count == 2)
        loop.dismiss(sessionId: "s1")
        store.createTask(for: session("s2"), title: "Work s2", summary: "x")
        await loop.pass(now: .now.addingTimeInterval(1000))
        #expect(store.state.taskSuggestions.isEmpty)
        let card = try #require(store.state.links.values.first)
        #expect(card.sessionLink?.sessionId == "s2")
        #expect(card.boardColumn == .inProgress)
    }

    @Test("A session taken off a task is not matched to it again")
    func detach() async {
        var link = task()
        link.sessionLink = SessionLink(sessionId: "s1")
        link.column = .inProgress
        let store = makeStore([link])
        store.dispatch(.detachSession(cardId: "card_1"))
        #expect(store.state.links["card_1"]?.boardColumn == .backlog)
        await makeLoop(store, live: [session()]) { _ in
            [.init(session: "s1", task: "card_1", title: "Fix login", summary: "x")]
        }.pass()
        #expect(store.state.links["card_1"]?.sessionLink == nil)
        // By hand it can go back.
        store.attach(session(), to: "card_1")
        #expect(store.state.links["card_1"]?.sessionLink?.sessionId == "s1")
    }

    @Test("Linking a session by hand takes it off the task that had it")
    func linkByHand() {
        var wrong = task("card_wrong")
        wrong.sessionLink = SessionLink(sessionId: "s1")
        var terminal = task("card_terminal")
        terminal.sessionLink = SessionLink(sessionId: "s2")
        terminal.tmuxLink = TmuxLink(sessionName: "t")
        let store = makeStore([task(), wrong, terminal], sessions: ["s1", "s2"])
        store.dispatch(.liveSessionsScanned([session("s1"), session("s2")]))

        #expect(store.state.linkableSessions(for: "card_1").map(\.id) == ["s1"])
        #expect(store.state.linkableSessions(for: "card_1").first?.currentCard == "Fix login")
        #expect(store.state.linkableSessions(for: "card_terminal").isEmpty)

        store.linkSession("s2", to: "card_1")
        #expect(store.state.links["card_1"]?.sessionLink == nil)
        store.linkSession("s1", to: "card_1")
        #expect(store.state.links["card_1"]?.sessionLink?.sessionId == "s1")
        #expect(store.state.links["card_wrong"]?.sessionLink == nil)
        #expect(store.state.linkableSessions(for: "card_1").isEmpty)
    }

    @Test("Closed sessions can be linked too, after the open ones, without scripts")
    func linkClosedSession() {
        let store = makeStore([task()], sessions: [])
        func closed(_ id: String, at time: Double, entrypoint: String? = nil) -> Session {
            Session(id: id, projectPath: "/repo", messageCount: 2,
                    modifiedTime: Date(timeIntervalSince1970: time), entrypoint: entrypoint)
        }
        store.dispatch(.reconciled(ReconciliationResult(
            links: [task()],
            sessions: [closed("old", at: 1), closed("new", at: 2), closed("script", at: 3, entrypoint: Session.headlessEntrypoint)],
            activityMap: [:], tmuxSessions: [])))
        store.dispatch(.liveSessionsScanned([session("s1")]))
        #expect(store.state.linkableSessions(for: "card_1").map(\.id) == ["s1", "new", "old"])
    }

    @Test("The dismissed session survives saving")
    func dismissedPersists() throws {
        var overrides = ManualOverrides()
        overrides.dismissedSessions = ["s1"]
        let copy = try JSONDecoder().decode(ManualOverrides.self, from: JSONEncoder().encode(overrides))
        #expect(copy.dismissedSessions == ["s1"])
    }

    @Test("A session open in the user's terminal is not resumed a second time")
    func openElsewhere() {
        var link = task()
        link.sessionLink = SessionLink(sessionId: "s1")
        let store = makeStore([link])
        #expect(!store.state.isOpenElsewhere(link))
        store.dispatch(.liveSessionsScanned([session()]))
        #expect(store.state.isOpenElsewhere(link))
        #expect(store.state.cards.first?.sessionStatus == .openElsewhere(inClaudeApp: false))
        store.dispatch(.liveSessionsScanned([]))
        #expect(store.state.cards.first?.sessionStatus == .ended)
        store.dispatch(.liveSessionsScanned([LiveClaudeSession(id: "s1", pid: 99_999_999, cwd: "/repo")]))
        #expect(!store.state.isOpenElsewhere(link))
    }

    @Test("A task in Done goes back to In Progress when its session starts again, not while it wraps up")
    func reopens() {
        var link = task()
        link.sessionLink = SessionLink(sessionId: "s1")
        let store = makeStore([link])
        func scan(_ state: AgentState, prompted: Date = .distantPast) {
            store.dispatch(.liveSessionsScanned([
                LiveClaudeSession(id: "s1", pid: pid, cwd: "/repo", agentState: state, promptedAt: prompted)]))
        }
        var column: KanbanCodeColumn? { store.state.links["card_1"]?.column }

        scan(.coding)
        store.dispatch(.moveCard(cardId: "card_1", to: .done))
        scan(.coding)
        #expect(column == .done)
        // A session file caught mid-write is missing for one scan.
        store.dispatch(.liveSessionsScanned([]))
        scan(.coding)
        #expect(column == .done)
        scan(.idle)
        #expect(column == .done)
        scan(.coding)
        #expect(column == .inProgress)
        #expect(store.state.links["card_1"]?.manualOverrides.column == false)

        // Prompted while Kanban was not looking.
        store.dispatch(.moveCard(cardId: "card_1", to: .done))
        store.dispatch(.liveSessionsScanned([]))
        scan(.coding, prompted: .now.addingTimeInterval(1))
        #expect(column == .inProgress)

        store.dispatch(.moveCard(cardId: "card_1", to: .inReview))
        scan(.idle)
        scan(.coding)
        #expect(column == .inReview)
    }

    /// Asks the real model: `KANBAN_LIVE_MATCH=1 swift test --filter liveModel`.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["KANBAN_LIVE_MATCH"] != nil))
    func liveModel() async throws {
        let answers = try await SessionTaskMatcher.askClaude([
            .init(id: "S1", name: nil, folder: "/shop", prompts: ["after signing in users bounce back to /login, find out why"], candidateTasks: ["T1"]),
            .init(id: "S2", name: nil, folder: "/shop", prompts: ["upgrade tailwind to v4"], candidateTasks: ["T1"]),
        ], [.init(id: "T1", title: "Fix login redirect loop", details: nil)])
        #expect(answers.first { $0.session == "S1" }?.task == "T1")
        let other = try #require(answers.first { $0.session == "S2" })
        #expect(other.task == nil && !other.title.isEmpty)
    }

    /// Two tasks look alike and the newest prompts say nothing: the name decides.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["KANBAN_LIVE_MATCH"] != nil))
    func liveModelUsesName() async throws {
        let answers = try await SessionTaskMatcher.askClaude([
            .init(id: "S1", name: "Shop accessibility audit", folder: "/shop",
                  prompts: ["review all our pages and write a report", "did you update the report", "you there?"],
                  candidateTasks: ["T1", "T2"]),
        ], [.init(id: "T1", title: "Check performance audit", details: "check the audit and fix issues"),
            .init(id: "T2", title: "Shop Accessibility Audit", details: "we have a full audit with issues. identify and fix.")])
        #expect(answers.first?.task == "T2")
    }

    @Test("The model is told the session's name")
    func sendsName() async {
        let calls = Calls()
        let named = LiveClaudeSession(id: "s1", pid: pid, cwd: "/repo", name: "Login audit")
        await makeLoop(makeStore([task()]), live: [named], calls: calls) { _ in [] }.pass()
        #expect(calls.inputs.first?.first?.name == "Login audit")
    }

    @Test("Reads the structured answer and reports an error answer")
    func parse() throws {
        let ok = #"{"is_error":false,"structured_output":{"sessions":[{"session":"s","task":null,"title":"T","summary":"S"}]}}"#
        #expect(try SessionTaskMatcher.parse(ok, exitCode: 0) == [.init(session: "s", task: nil, title: "T", summary: "S")])
        #expect(throws: SessionTaskMatcher.Failed.self) {
            try SessionTaskMatcher.parse(#"{"is_error":true,"result":"Not logged in"}"#, exitCode: 1)
        }
        #expect(throws: SessionTaskMatcher.Failed.self) { try SessionTaskMatcher.parse("", exitCode: 1) }
    }
}

private struct EmptyDiscovery: SessionDiscovery {
    func discoverSessions() async throws -> [Session] { [] }
    func discoverNewOrModified(since: Date) async throws -> [Session] { [] }
}
