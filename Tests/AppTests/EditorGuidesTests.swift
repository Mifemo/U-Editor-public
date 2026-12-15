import XCTest
@testable import UEditorKit

final class EditorGuidesTests: XCTestCase {
    func testRulerColumns() {
        XCTAssertEqual(EditorGuides.rulerColumns(from: "120, 80"), [80, 120])
        XCTAssertEqual(EditorGuides.rulerColumns(from: " 80;80 x 0 -5"), [80])
        XCTAssertEqual(EditorGuides.rulerColumns(from: ""), [])
    }

    func testIndentColumns() {
        XCTAssertEqual(EditorGuides.indentColumns(of: "    let x", tabWidth: 4), 4)
        XCTAssertEqual(EditorGuides.indentColumns(of: "\t  x", tabWidth: 4), 6)
        XCTAssertEqual(EditorGuides.indentColumns(of: "  \t x", tabWidth: 4), 5)
        XCTAssertNil(EditorGuides.indentColumns(of: "    \n", tabWidth: 4))
        XCTAssertEqual(EditorGuides.indentColumns(of: "x", tabWidth: 4), 0)
    }

    func testBlankLinesTakeTheSmallerNeighbourIndent() {
        let lines = ["func a() {\n", "        x\n", "\n", "    y\n", "}\n"]
        XCTAssertEqual(EditorGuides.guideIndents(for: lines, tabWidth: 4), [0, 8, 4, 4, 0])
    }

    func testTrailingWhitespace() {
        XCTAssertEqual(EditorGuides.trailingWhitespace(in: "abc  \t\n"), NSRange(location: 3, length: 3))
        XCTAssertNil(EditorGuides.trailingWhitespace(in: "abc\n"))
        XCTAssertEqual(EditorGuides.trailingWhitespace(in: "   "), NSRange(location: 0, length: 3))
    }
}
