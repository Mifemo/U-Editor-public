import XCTest
@testable import UEditorKit

final class LineDiffTests: XCTestCase {
    func testIdenticalTextsHaveNoHunks() {
        let diff = LineDiff.fileDiff(old: "a\nb\n", new: "a\nb\n", path: "x")
        XCTAssertTrue(diff.hunks.isEmpty)
        XCTAssertEqual(diff.addedLineCount, 0)
    }

    func testOperationsDescribeTheChange() {
        let ops = LineDiff.operations(old: "a\nb\nc", new: "a\nB\nc\nd")
        XCTAssertEqual(ops, [.same("a"), .removed("b"), .added("B"), .same("c"), .added("d")])
    }

    func testHunksCountLinesAndKeepContext() {
        let old = (1...20).map { "line \($0)" }.joined(separator: "\n")
        var newLines = (1...20).map { "line \($0)" }
        newLines[9] = "changed"
        let diff = LineDiff.fileDiff(old: old, new: newLines.joined(separator: "\n"), path: "x", context: 2)
        XCTAssertEqual(diff.hunks.count, 1)
        XCTAssertEqual(diff.addedLineCount, 1)
        XCTAssertEqual(diff.removedLineCount, 1)
        let hunk = diff.hunks[0]
        XCTAssertEqual(hunk.oldStartLine, 8)
        XCTAssertEqual(hunk.oldLineCount, 5)
        XCTAssertEqual(hunk.newLineCount, 5)
    }

    func testSeparateChangesMakeSeparateHunks() {
        let old = (1...30).map(String.init).joined(separator: "\n")
        var lines = (1...30).map(String.init)
        lines[1] = "x"
        lines[25] = "y"
        XCTAssertEqual(LineDiff.fileDiff(old: old, new: lines.joined(separator: "\n"), path: "x").hunks.count, 2)
    }

    func testCRLFLinesCompareEqual() {
        XCTAssertEqual(LineDiff.operations(old: "a\r\nb\r\n", new: "a\nb\n"), [.same("a"), .same("b")])
    }
}
