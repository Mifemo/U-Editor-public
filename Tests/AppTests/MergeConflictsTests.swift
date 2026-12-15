import XCTest
@testable import UEditorKit

final class MergeConflictsTests: XCTestCase {
    private let text = """
    start
    <<<<<<< HEAD
    let a = 1
    =======
    let a = 2
    >>>>>>> feature
    middle
    <<<<<<< ours
    x
    ||||||| base
    w
    =======
    y
    >>>>>>> theirs
    end

    """

    func testFindsBlocksWithLabelsAndBase() {
        let blocks = MergeConflicts.blocks(in: text)
        XCTAssertEqual(blocks.count, 2)
        XCTAssertEqual(blocks[0].current, "let a = 1\n")
        XCTAssertEqual(blocks[0].incoming, "let a = 2\n")
        XCTAssertEqual(blocks[0].currentLabel, "HEAD")
        XCTAssertEqual(blocks[0].incomingLabel, "feature")
        XCTAssertNil(blocks[0].base)
        XCTAssertEqual(blocks[1].base, "w\n")
        XCTAssertEqual(blocks[1].current, "x\n")
        XCTAssertEqual(blocks[1].incoming, "y\n")
        XCTAssertTrue(MergeConflicts.hasMarkers(text))
        XCTAssertFalse(MergeConflicts.hasMarkers("no conflicts"))
    }

    func testResolutions() {
        let block = MergeConflicts.blocks(in: text)[0]
        XCTAssertTrue(MergeConflicts.resolve(block, .current, in: text).hasPrefix("start\nlet a = 1\nmiddle\n"))
        XCTAssertTrue(MergeConflicts.resolve(block, .incoming, in: text).hasPrefix("start\nlet a = 2\nmiddle\n"))
        XCTAssertTrue(MergeConflicts.resolve(block, .both, in: text).hasPrefix("start\nlet a = 1\nlet a = 2\nmiddle\n"))
        XCTAssertTrue(MergeConflicts.resolve(block, .none, in: text).hasPrefix("start\nmiddle\n"))
    }

    func testBlockNearCaret() {
        let blocks = MergeConflicts.blocks(in: text)
        XCTAssertEqual(MergeConflicts.block(near: 0, in: blocks), blocks[0])
        XCTAssertEqual(MergeConflicts.block(near: blocks[1].range.location + 3, in: blocks), blocks[1])
        XCTAssertEqual(MergeConflicts.block(near: (text as NSString).length, in: blocks), blocks[0])
    }

    func testUnfinishedBlockIsIgnored() {
        XCTAssertTrue(MergeConflicts.blocks(in: "<<<<<<< a\nx\n=======\n").isEmpty)
    }
}
