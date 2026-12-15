import XCTest
@testable import UEditorKit

final class MarkdownTablesTests: XCTestCase {
    private let messy = "Intro\n\n|Name|Qty|\n|:-|--:|\n|Apple|3|\n|Kiwi fruit|12|\n\nAfter"

    private func apply(_ edit: TextEditing.Edit, to text: String) -> String {
        (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
    }

    func testFindsAndFormatsTable() throws {
        let location = (messy as NSString).range(of: "Apple").location
        let table = try XCTUnwrap(MarkdownTables.table(at: location, in: messy))
        XCTAssertEqual(table.header, ["Name", "Qty"])
        XCTAssertEqual(table.alignments, [.left, .right])
        XCTAssertEqual(table.rows, [["Apple", "3"], ["Kiwi fruit", "12"]])
        XCTAssertEqual(MarkdownTables.format(table), """
        | Name       | Qty |
        | :--------- | --: |
        | Apple      |   3 |
        | Kiwi fruit |  12 |
        """)
        XCTAssertNil(MarkdownTables.table(at: 0, in: messy))
    }

    func testFormatEditKeepsSurroundingText() throws {
        let location = (messy as NSString).range(of: "Kiwi").location
        let edit = try XCTUnwrap(MarkdownTables.formatEdit(at: location, in: messy))
        let result = apply(edit, to: messy)
        XCTAssertTrue(result.hasPrefix("Intro\n\n| Name       | Qty |\n"))
        XCTAssertTrue(result.hasSuffix("|  12 |\n\nAfter"))
        XCTAssertEqual((result as NSString).substring(with: NSRange(location: edit.selection.location, length: 4)), "Kiwi")
    }

    func testTabMovesToNextCellAndAddsRow() throws {
        let text = "| a | b |\n| - | - |\n| 1 | 2 |"
        let atOne = (text as NSString).range(of: "1").location
        let next = try XCTUnwrap(MarkdownTables.moveEdit(from: atOne, in: text, forward: true))
        let formatted = apply(next, to: text)
        XCTAssertEqual((formatted as NSString).substring(with: next.selection), "2")
        let atTwo = (formatted as NSString).range(of: "2").location
        let added = try XCTUnwrap(MarkdownTables.moveEdit(from: atTwo, in: formatted, forward: true))
        XCTAssertEqual(apply(added, to: formatted).components(separatedBy: "\n").count, 4)
        let back = try XCTUnwrap(MarkdownTables.moveEdit(from: atOne, in: text, forward: false))
        XCTAssertEqual((apply(back, to: text) as NSString).substring(with: back.selection), "b")
    }

    func testInsertColumnAndRow() throws {
        let text = "| a | b |\n| --- | --- |\n| 1 | 2 |"
        let atA = (text as NSString).range(of: "a").location
        let column = try XCTUnwrap(MarkdownTables.insertEdit(at: atA, in: text, column: true))
        XCTAssertEqual(apply(column, to: text).components(separatedBy: "\n")[0], "| a   |     | b   |")
        let row = try XCTUnwrap(MarkdownTables.insertEdit(at: atA, in: text, column: false))
        XCTAssertEqual(apply(row, to: text).components(separatedBy: "\n").count, 4)
    }

    func testCellSplittingRespectsEscapesAndCode() {
        XCTAssertEqual(MarkdownTables.splitCells("| a \\| b | `x|y` | c |"), ["a \\| b", "`x|y`", "c"])
        XCTAssertTrue(MarkdownTables.isDelimiterLine("|:---:|---|"))
        XCTAssertFalse(MarkdownTables.isDelimiterLine("| a | b |"))
        XCTAssertEqual(MarkdownTables.displayWidth("日本"), 4)
    }
}
