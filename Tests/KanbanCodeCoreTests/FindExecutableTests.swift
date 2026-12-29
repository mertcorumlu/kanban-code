import Testing
@testable import KanbanCodeCore

@Suite("Finding an executable")
struct FindExecutableTests {
    @Test("the login shell is asked only when the standard folders have no match")
    func userPathIsLastResort() {
        var asked = 0
        func userPath() -> String? { asked += 1; return ":/nowhere:/bin" }

        #expect(ShellCommand.findExecutable("sh", in: ["/nowhere", "/bin"], userPath: userPath()) == "/bin/sh")
        #expect(asked == 0)
        #expect(ShellCommand.findExecutable("sh", in: ["/nowhere"], userPath: userPath()) == "/bin/sh")
        #expect(asked == 1)
        #expect(ShellCommand.findExecutable("no-such-tool", in: ["/bin"], userPath: userPath()) == nil)
    }
}
