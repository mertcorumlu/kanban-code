import AppKit
import SwiftUI
import Testing
import KanbanCodeCore
import struct KanbanCodeCore.Link
@testable import KanbanCode

/// Draws cards in each agent state to PNGs, for looking at them without the
/// app: `KANBAN_TAG_SNAPSHOT=<directory> swift test --filter AgentStateTag`.
@Suite("Agent state tag")
@MainActor
struct AgentStateTagSnapshotTests {
    private nonisolated static let directory = ProcessInfo.processInfo.environment["KANBAN_TAG_SNAPSHOT"]

    @Test("The icon hops in Core Animation, and again after it left the window")
    func hops() throws {
        let view = HoppingIconView()
        view.show(.claude, tint: .systemGreen)
        view.frame = NSRect(x: 0, y: 0, width: 13, height: 13)
        let window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        let content = try #require(window.contentView)
        func hop() -> CAKeyframeAnimation? {
            view.imageView.layer?.animation(forKey: HoppingIconView.animationKey) as? CAKeyframeAnimation
        }
        content.addSubview(view)
        view.layoutSubtreeIfNeeded()
        #expect(view.imageView.image != nil)
        #expect(hop()?.repeatCount == .infinity)

        view.removeFromSuperview()
        view.imageView.layer?.removeAllAnimations()
        content.addSubview(view)
        #expect(hop() != nil)
    }

    private func card(_ name: String, _ state: AgentState?) -> KanbanCodeCard {
        var link = Link(name: name, projectPath: "/work/view-tracking-tool", column: .inProgress, source: .manual,
                        sessionLink: SessionLink(sessionId: name))
        link.tags = ["devops", "security"]
        return KanbanCodeCard(link: link, reportedAgentState: state)
    }

    @Test(.enabled(if: directory != nil), arguments: [NSAppearance.Name.aqua, .darkAqua])
    func cards(appearance: NSAppearance.Name) throws {
        let directory = try #require(Self.directory)
        let cards = [card("Implement one-time Discord DM outreach", .coding), card("Check DevOps Audit", .asking),
                     card("AI UGC Tool Implementation", .idle), card("No open session", nil)]
        let view = VStack(spacing: 8) {
            ForEach(cards) { card in
                CardView(card: card, isSelected: false, onCopyConversationMarkdown: {}, subagentCount: 0,
                         activeDirectSubagentCount: 0, onShowSubagents: {}, onSetPinned: { _ in },
                         onSetSelfCompactContextThreshold: { _ in })
            }
        }
        .padding(12)
        .frame(width: 240, height: 420)
        .background(Color(nsColor: .windowBackgroundColor))
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 240, height: 420)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: appearance)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: .now.addingTimeInterval(0.3))
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let png = try #require(bitmap.representation(using: .png, properties: [:]))
        try png.write(to: URL(fileURLWithPath: directory).appendingPathComponent("\(appearance.rawValue).png"))
    }
}
