import CoreGraphics
import Testing
@testable import KanbanCode

@Suite("Where a dragged card lands in its column")
struct ReorderSlotTests {
    /// Three cards of 80pt with gaps of 8pt, below the column header.
    private let frames = [
        "a": CGRect(x: 0, y: 56, width: 200, height: 80),
        "b": CGRect(x: 0, y: 144, width: 200, height: 80),
        "c": CGRect(x: 0, y: 232, width: 200, height: 80),
    ]

    private func slot(_ y: CGFloat, dragging: String) -> String? {
        DragState.reorderSlot(y: y, frames: frames, dragging: dragging)
            .map { "\($0.above ? "above" : "below") \($0.targetId)" }
    }

    @Test("Over a card, the half decides the side")
    func overCard() {
        #expect(slot(60, dragging: "c") == "above a")
        #expect(slot(130, dragging: "c") == "below a")
    }

    @Test("Between cards, above the first and below the last also count")
    func outsideCards() {
        #expect(slot(10, dragging: "c") == "above a")
        #expect(slot(139, dragging: "c") == "below a")
        #expect(slot(900, dragging: "a") == "below c")
    }

    @Test("Over itself, a card stays where it is")
    func overItself() {
        #expect(slot(180, dragging: "b") == nil)
    }

    @Test("A column with no other card has no slot")
    func alone() {
        #expect(DragState.reorderSlot(y: 10, frames: [:], dragging: "a") == nil)
    }
}
