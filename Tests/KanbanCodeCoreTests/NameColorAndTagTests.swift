import Foundation
import Testing
@testable import KanbanCodeCore

@Suite("Name colors and tags")
struct NameColorAndTagTests {
    @Test("A name keeps its color across launches, and another seed changes it")
    func stable() {
        // Fixed values: a change here recolors every project of every user.
        let color = NameColor("kanban-code")
        #expect(color.hue == 300)
        #expect(color.strength == 4)
        #expect(color.shade == 1)
        #expect(NameColor("Kanban-Code") == color)
        #expect(NameColor("kanban-code", seed: 1) != color)
    }

    @Test("Names spread over the colors, and every color is readable")
    func spread() {
        let colors = (0..<2000).map { NameColor("project-\($0)") }
        #expect(Set(colors.map { "\($0.hue) \($0.strength) \($0.shade)" }).count > 1700)
        #expect(Set(colors.map(\.hue)).count > 350)

        func luminance(_ c: (red: Double, green: Double, blue: Double)) -> Double {
            func linear(_ x: Double) -> Double { x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear(c.red) + 0.7152 * linear(c.green) + 0.0722 * linear(c.blue)
        }
        let darkCard = luminance((0.2, 0.2, 0.2)), lightCard = luminance((0.95, 0.95, 0.95))
        // WCAG AA for text.
        #expect(colors.allSatisfy { (luminance($0.rgb(dark: true)) + 0.05) / (darkCard + 0.05) >= 4.5 })
        #expect(colors.allSatisfy { (lightCard + 0.05) / (luminance($0.rgb(dark: false)) + 0.05) >= 4.5 })
    }

    @Test("Tags are cleaned up, saved and synced")
    func tags() throws {
        #expect(CardTags.parse(" #bug, UI ,Bug,, # ") == ["bug", "UI"])

        var state = AppState()
        state.links["c"] = Link(id: "c", column: .backlog, source: .manual)
        _ = Reducer.reduce(state: &state, action: .setCardTags(cardId: "c", tags: ["UI", "ui", " bug "]))
        let link = try #require(state.links["c"])
        #expect(link.tags == ["UI", "bug"])
        #expect(state.allTags == ["bug", "UI"])
        #expect(try JSONDecoder().decode(Link.self, from: JSONEncoder().encode(link)).tags == ["UI", "bug"])
        #expect(LinkSync.changedSharedFields(link, Link(id: "c", column: .backlog, source: .manual)).contains("tags"))

        _ = Reducer.reduce(state: &state, action: .setCardTags(cardId: "c", tags: []))
        #expect(state.links["c"]?.tags == nil)
    }

    @Test("A task can go to configured projects and to the folders in use, worktrees folded into their repo")
    func projects() {
        var state = AppState()
        state.configuredProjects = [Project(path: "/work/main", name: "Main")]
        state.links["c"] = Link(id: "c", projectPath: "/work/beta", column: .backlog, source: .manual)
        state.links["d"] = Link(id: "d", projectPath: "/work/hidden", column: .allSessions, source: .discovered)
        state.liveSessions = [
            LiveClaudeSession(id: "1", pid: 1, cwd: "/work/alpha/.claude/worktrees/x"),
            LiveClaudeSession(id: "2", pid: 1, cwd: "/work/main"),
        ]
        #expect(state.assignableProjects.map(\.path) == ["/work/main", "/work/alpha", "/work/beta"])
    }
}
