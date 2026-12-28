import Foundation
import Testing
@testable import KanbanCodeCore

@Suite("Live Claude sessions")
struct LiveClaudeSessionsTests {
    @Test("Lists running interactive sessions and skips dead, headless and broken files")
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
        try write("1.abc.key", "secret")

        let found = LiveClaudeSessions.scan(directory: dir)
        #expect(found.map(\.id) == ["open"])
        #expect(found.first?.isBusy == true)
        #expect(found.first?.promptedAt == Date(timeIntervalSince1970: 2))
        #expect(LiveClaudeSessions.scan(directory: dir + "/missing").isEmpty)
    }

    @Test("A folder that only starts with the project's name is another project")
    func projectBoundary() {
        #expect(LiveClaudeSession(id: "s", pid: 1, cwd: "/repo/sub").isIn(project: "/repo"))
        #expect(!LiveClaudeSession(id: "s", pid: 1, cwd: "/repo-two").isIn(project: "/repo"))
    }
}
