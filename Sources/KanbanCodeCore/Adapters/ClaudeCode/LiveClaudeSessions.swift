import Foundation

/// What the assistant of a running session is doing.
public enum AgentState: Sendable, Equatable {
    case coding
    /// A question or a permission prompt is on screen.
    case asking
    case idle

    /// The `status` Claude Code writes in its session file.
    init(claudeStatus: String?) {
        self = switch claudeStatus {
        case "busy": .coding
        case "waiting": .asking
        default: .idle
        }
    }
}

/// A Claude Code session that is open right now, in any terminal or in the Claude app.
public struct LiveClaudeSession: Identifiable, Sendable, Equatable {
    public let id: String // sessionId
    /// nil for a session of the Claude app that is not replying: the app
    /// starts a process only for a reply.
    public let pid: Int32?
    public let cwd: String
    public let name: String?
    public let agentState: AgentState
    public let startedAt: Date
    /// When the user last entered a prompt.
    public let promptedAt: Date?
    public let isInClaudeApp: Bool

    public init(id: String, pid: Int32?, cwd: String, name: String? = nil, agentState: AgentState = .idle,
                startedAt: Date = .distantPast, promptedAt: Date? = nil, isInClaudeApp: Bool = false) {
        self.id = id
        self.pid = pid
        self.cwd = cwd
        self.name = name
        self.agentState = agentState
        self.startedAt = startedAt
        self.promptedAt = promptedAt
        self.isInClaudeApp = isInClaudeApp
    }

    /// Asked of the system now, not read from the last scan.
    public var isRunning: Bool {
        guard let pid else { return false }
        return kill(pid, 0) == 0 || errno == EPERM
    }

    /// Whether the session runs in `project` or a folder below it.
    public func isIn(project: String) -> Bool {
        cwd == project || cwd.hasPrefix(project.hasSuffix("/") ? project : project + "/")
    }
}

/// Reads `~/.claude/sessions/<pid>.json`, the file Claude Code keeps for each
/// running process. A process that crashed leaves its file behind, so the pid
/// is checked too. Sessions of the Claude app come from the app's own records.
public enum LiveClaudeSessions {
    private struct Record: Decodable {
        let pid: Int32
        let sessionId: String
        let cwd: String
        let name: String?
        let status: String?
        let kind: String?
        let startedAt: Double?
        let promptedAt: Double?

        /// Claude Code keeps spare background sessions ready. One is the
        /// user's only once it got a prompt.
        var isUserSession: Bool {
            kind == nil || kind == "interactive" || (kind == "bg" && promptedAt != nil)
        }
    }

    private struct AppRecord: Decodable {
        let cliSessionId: String?
        let cwd: String?
        let title: String?
        let isArchived: Bool?
        let createdAt: Double?
        let lastActivityAt: Double?
        let latestUserFrameAt: Double?
    }

    /// The app does not say which sessions are open, so one counts as open
    /// until it is archived or was left alone this long.
    static let appSessionLifetime: TimeInterval = 7 * 24 * 3600

    public static func scan(
        directory: String = (NSHomeDirectory() as NSString).appendingPathComponent(".claude/sessions"),
        appDirectory: String = (NSHomeDirectory() as NSString)
            .appendingPathComponent("Library/Application Support/Claude/claude-code-sessions"),
        now: Date = .now
    ) -> [LiveClaudeSession] {
        let app = appSessions(in: appDirectory, now: now)
        let appIds = Set(app.map(\.id))
        let files = (try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? []
        var byId: [String: LiveClaudeSession] = [:]
        for file in files where file.hasSuffix(".json") {
            let path = (directory as NSString).appendingPathComponent(file)
            // A file caught mid-write does not decode; the next scan reads it.
            guard let data = FileManager.default.contents(atPath: path),
                  let record = try? JSONDecoder().decode(Record.self, from: data),
                  record.isUserSession || appIds.contains(record.sessionId) else { continue }
            let session = LiveClaudeSession(
                id: record.sessionId, pid: record.pid, cwd: record.cwd, name: record.name,
                agentState: AgentState(claudeStatus: record.status),
                startedAt: Date(timeIntervalSince1970: (record.startedAt ?? 0) / 1000),
                promptedAt: record.promptedAt.map { Date(timeIntervalSince1970: $0 / 1000) },
                isInClaudeApp: appIds.contains(record.sessionId))
            guard session.isRunning else { continue }
            if let other = byId[session.id], other.startedAt > session.startedAt { continue }
            byId[session.id] = session
        }
        for session in app where byId[session.id] == nil { byId[session.id] = session }
        return byId.values.sorted { ($0.startedAt, $0.id) > ($1.startedAt, $1.id) }
    }

    /// `<account>/<organization>/local_<id>.json`, one file per session.
    private static func appSessions(in directory: String, now: Date) -> [LiveClaudeSession] {
        let files = FileManager.default
        func children(_ path: String) -> [String] {
            ((try? files.contentsOfDirectory(atPath: path)) ?? []).map { (path as NSString).appendingPathComponent($0) }
        }
        let cutoff = now.addingTimeInterval(-appSessionLifetime)
        return children(directory).flatMap(children).flatMap(children).compactMap { path in
            guard (path as NSString).lastPathComponent.hasPrefix("local_"), path.hasSuffix(".json"),
                  // A file untouched for that long cannot hold a recent session.
                  let modified = (try? files.attributesOfItem(atPath: path))?[.modificationDate] as? Date, modified > cutoff,
                  let data = files.contents(atPath: path),
                  let record = try? JSONDecoder().decode(AppRecord.self, from: data),
                  record.isArchived != true, let id = record.cliSessionId, let cwd = record.cwd,
                  let active = record.lastActivityAt.map({ Date(timeIntervalSince1970: $0 / 1000) }), active > cutoff
            else { return nil }
            return LiveClaudeSession(
                id: id, pid: nil, cwd: cwd, name: record.title,
                startedAt: Date(timeIntervalSince1970: (record.createdAt ?? 0) / 1000),
                promptedAt: record.latestUserFrameAt.map { Date(timeIntervalSince1970: $0 / 1000) } ?? active,
                isInClaudeApp: true)
        }
    }
}
