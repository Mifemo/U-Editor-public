import XCTest
@testable import UEditorKit

final class LineToolsTests: XCTestCase {
    private func applied(_ op: LineTools.LineOperation, _ text: String, _ selection: NSRange = NSRange(location: 0, length: 0)) -> String {
        guard let edit = LineTools.apply(op, in: text, selection: selection, shuffle: { $0.reversed() }) else { return text }
        return (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
    }

    func testLineOperationsOnWholeText() {
        XCTAssertEqual(applied(.sortAscending, "b\na10\na9\n"), "a9\na10\nb\n")
        XCTAssertEqual(applied(.sortDescending, "a\nc\nb"), "c\nb\na")
        XCTAssertEqual(applied(.reverse, "1\n2\n3\n"), "3\n2\n1\n")
        XCTAssertEqual(applied(.unique, "x\ny\nx\ny\nz"), "x\ny\nz")
        XCTAssertEqual(applied(.shuffle, "1\n2"), "2\n1")
        XCTAssertEqual(applied(.trimTrailingWhitespace, "a  \nb\t\n"), "a\nb\n")
    }

    func testLineOperationsOnSelectedLinesOnly() {
        let text = "z\nc\nb\na\n"
        // Selection from inside "c" to inside "b": lines 2–3 are sorted, the rest stays.
        XCTAssertEqual(applied(.sortAscending, text, NSRange(location: 2, length: 3)), "z\nb\nc\na\n")
        XCTAssertNil(LineTools.apply(.sortAscending, in: "a\nb", selection: NSRange(location: 0, length: 0)))
    }

    func testIdentifierWords() {
        XCTAssertEqual(LineTools.identifierWords("parseHTTPResponse2"), ["parse", "HTTP", "Response2"])
        XCTAssertEqual(LineTools.identifierWords("user_name-id.value"), ["user", "name", "id", "value"])
        XCTAssertEqual(LineTools.identifierWords("Hello World"), ["Hello", "World"])
    }

    func testCaseConversions() {
        XCTAssertEqual(LineTools.convert("user_name", to: .camel), "userName")
        XCTAssertEqual(LineTools.convert("userName", to: .snake), "user_name")
        XCTAssertEqual(LineTools.convert("UserName", to: .kebab), "user-name")
        XCTAssertEqual(LineTools.convert("  hello world ", to: .title), "  Hello World ")
        XCTAssertEqual(LineTools.convert("Mixed", to: .upper), "MIXED")
    }

    func testConvertUsesWordAtCaret() {
        let text = "let user_name = 1"
        let edit = LineTools.convert(.camel, in: text, selection: NSRange(location: 6, length: 0))
        XCTAssertEqual(edit?.range, NSRange(location: 4, length: 9))
        XCTAssertEqual(edit?.replacement, "userName")
    }

    func testExpandSelectionSteps() {
        let text = "call(foo, \"bar baz\")\nnext"
        var selection = NSRange(location: 12, length: 0) // inside "bar"
        var steps: [String] = []
        while let next = LineTools.expandedSelection(in: text, from: selection) {
            steps.append((text as NSString).substring(with: next))
            selection = next
        }
        XCTAssertEqual(steps, ["bar", "bar baz", "\"bar baz\"", "foo, \"bar baz\"", "(foo, \"bar baz\")",
                               "call(foo, \"bar baz\")", "call(foo, \"bar baz\")\n", text])
    }
}
