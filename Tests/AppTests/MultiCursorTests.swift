import XCTest
@testable import UEditorKit

final class MultiCursorTests: XCTestCase {
    private func apply(_ edit: MultiCursor.Edit, to text: String) -> String {
        var result = text as NSString
        for replacement in edit.replacements.reversed() {
            result = result.replacingCharacters(in: replacement.range, with: replacement.text) as NSString
        }
        return result as String
    }

    private func carets(_ locations: Int...) -> [NSRange] {
        locations.map { NSRange(location: $0, length: 0) }
    }

    func testTypingAtSeveralCursors() {
        let text = "ab\ncd\nef"
        let edit = MultiCursor.insert("X", at: carets(1, 4, 7))
        XCTAssertEqual(apply(edit, to: text), "aXb\ncXd\neXf")
        XCTAssertEqual(edit.selections, carets(2, 6, 10))
    }

    func testReplacingSelections() {
        let text = "foo bar foo"
        let edit = MultiCursor.insert("baz", at: [NSRange(location: 8, length: 3), NSRange(location: 0, length: 3)])
        XCTAssertEqual(apply(edit, to: text), "baz bar baz")
        XCTAssertEqual(edit.selections, carets(3, 11))
    }

    func testDeleteBackwardAndForward() {
        let text = "ab\ncd"
        let back = MultiCursor.delete(at: carets(1, 4), in: text, forward: false)
        XCTAssertEqual(apply(back, to: text), "b\nd")
        XCTAssertEqual(back.selections, carets(0, 2))
        let forward = MultiCursor.delete(at: carets(0, 3), in: text, forward: true)
        XCTAssertEqual(apply(forward, to: text), "b\nd")
        // A cursor at the start deletes nothing; emoji are removed whole.
        XCTAssertEqual(apply(MultiCursor.delete(at: carets(0, 3), in: "a👍b", forward: false), to: "a👍b"), "ab")
    }

    func testPasteDistributesLinesOverCursors() {
        let edit = MultiCursor.paste("1\n2\n", at: carets(0, 2))
        XCTAssertEqual(apply(edit, to: "a\nb"), "1a\n2b")
        XCTAssertEqual(apply(MultiCursor.paste("x\ny", at: carets(0, 2, 4)), to: "a\nb\nc"), "x\nya\nx\nyb\nx\nyc")
    }

    func testAddCursorAboveAndBelowKeepsColumn() {
        let text = "hello\nhi\nworld"
        let below = MultiCursor.addingCursor(.down, to: carets(4), in: text)
        XCTAssertEqual(below, carets(4, 8)) // "hi" is shorter: end of that line
        let further = MultiCursor.addingCursor(.down, to: below, in: text)
        XCTAssertEqual(further, carets(4, 8, 11))
        XCTAssertEqual(MultiCursor.addingCursor(.up, to: carets(4), in: text), carets(4))
    }

    func testMovingCursors() {
        let text = "ab\ncd"
        XCTAssertEqual(MultiCursor.moved(carets(1, 4), .left, in: text), carets(0, 3))
        XCTAssertEqual(MultiCursor.moved(carets(0, 3), .right, in: text), carets(1, 4))
        XCTAssertEqual(MultiCursor.moved(carets(1), .down, in: text), carets(4))
        XCTAssertEqual(MultiCursor.moved([NSRange(location: 0, length: 2)], .right, in: text), carets(2))
    }

    func testOccurrencesAndNormalization() {
        XCTAssertEqual(MultiCursor.occurrences(of: "ab", in: "ab xab ab"),
                       [NSRange(location: 0, length: 2), NSRange(location: 4, length: 2), NSRange(location: 7, length: 2)])
        XCTAssertEqual(MultiCursor.normalized(carets(3, 1, 3)), carets(1, 3))
        XCTAssertEqual(MultiCursor.normalized([NSRange(location: 0, length: 4), NSRange(location: 2, length: 4)]),
                       [NSRange(location: 0, length: 6)])
    }
}
