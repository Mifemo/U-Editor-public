import XCTest
@testable import UEditorKit

final class TabReorderTests: XCTestCase {
    private struct Item: Identifiable, Equatable {
        let id: String
    }

    private func items(_ ids: String...) -> [Item] { ids.map { Item(id: $0) } }
    private func ids(_ tabs: [Item]) -> [String] { tabs.map(\.id) }

    // MARK: move(_:_:of:in:)

    func testMoveBeforeTargetToTheLeft() {
        let result = TabOrdering.move("d", .before, of: "b", in: items("a", "b", "c", "d"))
        XCTAssertEqual(ids(result), ["a", "d", "b", "c"])
    }

    func testMoveAfterTargetToTheRight() {
        let result = TabOrdering.move("a", .after, of: "c", in: items("a", "b", "c", "d"))
        XCTAssertEqual(ids(result), ["b", "c", "a", "d"])
    }

    func testMoveBeforeTargetToTheRight() {
        let result = TabOrdering.move("a", .before, of: "d", in: items("a", "b", "c", "d"))
        XCTAssertEqual(ids(result), ["b", "c", "a", "d"])
    }

    func testMoveAfterTargetToTheLeft() {
        let result = TabOrdering.move("d", .after, of: "a", in: items("a", "b", "c", "d"))
        XCTAssertEqual(ids(result), ["a", "d", "b", "c"])
    }

    func testMoveToTheEnds() {
        let tabs = items("a", "b", "c")
        XCTAssertEqual(ids(TabOrdering.move("c", .before, of: "a", in: tabs)), ["c", "a", "b"])
        XCTAssertEqual(ids(TabOrdering.move("a", .after, of: "c", in: tabs)), ["b", "c", "a"])
    }

    func testMoveNextToItselfOrToTheSamePlaceChangesNothing() {
        let tabs = items("a", "b", "c")
        XCTAssertEqual(TabOrdering.move("b", .before, of: "b", in: tabs), tabs)
        XCTAssertEqual(TabOrdering.move("b", .before, of: "c", in: tabs), tabs)
        XCTAssertEqual(TabOrdering.move("b", .after, of: "a", in: tabs), tabs)
    }

    func testMoveWithUnknownIdsChangesNothing() {
        let tabs = items("a", "b")
        XCTAssertEqual(TabOrdering.move("x", .before, of: "a", in: tabs), tabs)
        XCTAssertEqual(TabOrdering.move("a", .before, of: "x", in: tabs), tabs)
        XCTAssertEqual(TabOrdering.move("a", .before, of: "b", in: [Item]()), [])
    }

    // MARK: moveLeft / moveRight

    func testMoveLeftAndRight() {
        let tabs = items("a", "b", "c")
        XCTAssertEqual(ids(TabOrdering.moveLeft("b", in: tabs)), ["b", "a", "c"])
        XCTAssertEqual(ids(TabOrdering.moveRight("b", in: tabs)), ["a", "c", "b"])
    }

    func testMoveStopsAtTheEdges() {
        let tabs = items("a", "b", "c")
        XCTAssertEqual(TabOrdering.moveLeft("a", in: tabs), tabs)
        XCTAssertEqual(TabOrdering.moveRight("c", in: tabs), tabs)
        XCTAssertFalse(TabOrdering.canMoveLeft("a", in: tabs))
        XCTAssertTrue(TabOrdering.canMoveRight("a", in: tabs))
        XCTAssertTrue(TabOrdering.canMoveLeft("c", in: tabs))
        XCTAssertFalse(TabOrdering.canMoveRight("c", in: tabs))
    }

    func testSingleAndUnknownTabsCannotMove() {
        let single = items("a")
        XCTAssertFalse(TabOrdering.canMoveLeft("a", in: single))
        XCTAssertFalse(TabOrdering.canMoveRight("a", in: single))
        XCTAssertFalse(TabOrdering.canMoveLeft("x", in: single))
        XCTAssertFalse(TabOrdering.canMoveRight("x", in: single))
        XCTAssertEqual(TabOrdering.moveLeft("x", in: single), single)
        XCTAssertEqual(TabOrdering.moveRight("x", in: single), single)
        XCTAssertEqual(TabOrdering.moveLeft("a", in: [Item]()), [])
    }

    func testRepeatedMovesWalkAcrossTheStrip() {
        var tabs = items("a", "b", "c", "d")
        for _ in 0..<5 { tabs = TabOrdering.moveRight("a", in: tabs) }
        XCTAssertEqual(ids(tabs), ["b", "c", "d", "a"])
        for _ in 0..<5 { tabs = TabOrdering.moveLeft("a", in: tabs) }
        XCTAssertEqual(ids(tabs), ["a", "b", "c", "d"])
    }

    // MARK: insertion (tab from another window)

    func testInsertionIndex() {
        let tabs = items("a", "b", "c")
        XCTAssertEqual(TabOrdering.insertionIndex(.before, of: "a", in: tabs), 0)
        XCTAssertEqual(TabOrdering.insertionIndex(.after, of: "a", in: tabs), 1)
        XCTAssertEqual(TabOrdering.insertionIndex(.before, of: "c", in: tabs), 2)
        XCTAssertEqual(TabOrdering.insertionIndex(.after, of: "c", in: tabs), 3)
        XCTAssertEqual(TabOrdering.insertionIndex(.before, of: "x", in: tabs), 3)
        XCTAssertEqual(TabOrdering.insertionIndex(.after, of: Optional<String>.none, in: tabs), 3)
        XCTAssertEqual(TabOrdering.insertionIndex(.after, of: "a", in: [Item]()), 0)
    }

    func testInsertingAtAnIndex() {
        let tabs = items("a", "b", "c")
        XCTAssertEqual(ids(TabOrdering.inserting(Item(id: "x"), at: 0, in: tabs)), ["x", "a", "b", "c"])
        XCTAssertEqual(ids(TabOrdering.inserting(Item(id: "x"), at: 2, in: tabs)), ["a", "b", "x", "c"])
        XCTAssertEqual(ids(TabOrdering.inserting(Item(id: "x"), at: 3, in: tabs)), ["a", "b", "c", "x"])
    }

    func testInsertingClampsTheIndex() {
        let tabs = items("a", "b")
        XCTAssertEqual(ids(TabOrdering.inserting(Item(id: "x"), at: -4, in: tabs)), ["x", "a", "b"])
        XCTAssertEqual(ids(TabOrdering.inserting(Item(id: "x"), at: 99, in: tabs)), ["a", "b", "x"])
    }

    func testInsertingAnExistingIdMovesItInsteadOfDuplicating() {
        let tabs = items("a", "b", "c")
        XCTAssertEqual(ids(TabOrdering.inserting(Item(id: "a"), at: 3, in: tabs)), ["b", "c", "a"])
    }

    // MARK: announcement

    func testPositionAnnouncement() {
        let tabs = items("a", "b", "c")
        XCTAssertEqual(TabOrdering.positionAnnouncement(of: "b", in: tabs), "Moved to position 2 of 3")
        XCTAssertNil(TabOrdering.positionAnnouncement(of: "x", in: tabs))
    }

    // MARK: Real tab items and the drag payload

    func testReorderingTabItemsKeepsTheirFields() {
        let a = TabBarView.TabItem(id: "1", title: "a.swift", filePath: "/a.swift", isDirty: true)
        let b = TabBarView.TabItem(id: "2", title: "b.swift", filePath: "/b.swift")
        let moved = TabOrdering.moveLeft("2", in: [a, b])
        XCTAssertEqual(moved, [b, a])
        XCTAssertTrue(moved[1].isDirty)
    }

    func testDragPayloadRoundTrip() {
        let payload = TabDragPayload(strip: "strip-1", tabId: "tab-1", path: "/tmp/a b.txt")
        XCTAssertEqual(TabDragPayload.decode(payload.encoded()), payload)
    }

    func testDragPayloadRejectsOtherData() {
        XCTAssertNil(TabDragPayload.decode(Data("tab-1".utf8)))
        XCTAssertNil(TabDragPayload.decode(Data()))
    }
}
