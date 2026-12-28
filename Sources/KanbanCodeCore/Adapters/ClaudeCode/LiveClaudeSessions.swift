import Foundation

/// A Claude Code session that is open right now, in any terminal.
public struct LiveClaudeSession: Identifiable, Sendable, Equatable {
    public let id: String // sessionId
    public let pid: Int32
    public let cwd: String
    public let name: String?
    public let isBusy: Bool
    public let startedAt: Date
    /// When the user last entered a prompt.
    public let promptedAt: Date?

    public init(id: String, pid: Int32, cwd: String, name: String? = nil, isBusy: Bool = false,
                startedAt: Date = .distantPast, promptedAt: Date? = nil) {
        self.id = id
        self.pid = pid
        self.cwd = cwd
        self.name = name
        self.isBusy = isBusy
        self.startedAt = startedAt
        self.promptedAt = promptedAt
    }

    /// Asked of the system now, not read from the last scan.
    public var isRunning: Bool { kill(pid, 0) == 0 || errno == EPERM }

    /// Whether the session runs in `project` or a folder below it.
    public func isIn(project: String) -> Bool {
        cwd == project || cwd.hasPrefix(project.hasSuffix("/") ? project : project + "/")
    }
}

/// Reads `~/.claude/sessions/<pid>.json`, the file Claude Code keeps for each
/// running process. A process that crashed leaves its file behind, so the pid
/// is checked too.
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
    }

    public static func scan(
        directory: String = (NSHomeDirectory() as NSString).appendingPathComponent(".claude/sessions")
    ) -> [LiveClaudeSession] {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? []
        var byId: [String: LiveClaudeSession] = [:]
        for file in files where file.hasSuffix(".json") {
            let path = (directory as NSString).appendingPathComponent(file)
            // A file caught mid-write does not decode; the next scan reads it.
            guard let data = FileManager.default.contents(atPath: path),
                  let record = try? JSONDecoder().decode(Record.self, from: data),
                  record.kind == nil || record.kind == "interactive" else { continue }
            let session = LiveClaudeSession(
                id: record.sessionId, pid: record.pid, cwd: record.cwd, name: record.name,
                isBusy: record.status == "busy",
                startedAt: Date(timeIntervalSince1970: (record.startedAt ?? 0) / 1000),
                promptedAt: record.promptedAt.map { Date(timeIntervalSince1970: $0 / 1000) })
            guard session.isRunning else { continue }
            if let other = byId[session.id], other.startedAt > session.startedAt { continue }
            byId[session.id] = session
        }
        return byId.values.sorted { ($0.startedAt, $0.id) > ($1.startedAt, $1.id) }
    }
}
