import XCTest
@testable import UEditorKit

final class PostfixTemplatesTests: XCTestCase {
    func testMatchFindsExpressionAndKeyPrefix() {
        let text = "let x = 1\nfoo.items[0].fo"
        let match = PostfixTemplates.match(in: text, caret: (text as NSString).length)
        XCTAssertEqual(match?.expression, "foo.items[0]")
        XCTAssertEqual(match?.keyPrefix, "fo")
        XCTAssertEqual(match?.range, NSRange(location: 10, length: 15))
    }

    func testMatchHandlesCallsAndRejectsNumbers() {
        let call = "make(a, b)."
        XCTAssertEqual(PostfixTemplates.match(in: call, caret: (call as NSString).length)?.expression, "make(a, b)")
        let number = "3.if"
        XCTAssertNil(PostfixTemplates.match(in: number, caret: 4))
        XCTAssertNil(PostfixTemplates.match(in: ".if", caret: 3))
    }

    func testSnippetsSubstituteExpressionPerLanguage() {
        let match = PostfixTemplates.match(in: "ready.i", caret: 7)!
        XCTAssertEqual(PostfixTemplates.snippets(for: match, languageId: "swift").map(\.trigger), ["if", "iflet"])
        XCTAssertEqual(PostfixTemplates.snippets(for: match, languageId: "python").first?.body, "if ready:\n    $0")
        XCTAssertTrue(PostfixTemplates.snippets(for: match, languageId: "markdown").isEmpty)
        let loop = PostfixTemplates.match(in: "names.for", caret: 9)!
        XCTAssertEqual(PostfixTemplates.snippets(for: loop, languageId: "js").first?.expand().text, "for (const item of names) {\n  \n}")
    }

    func testEveryRowHasExpressionPlaceholder() {
        for row in PostfixTemplates.table {
            XCTAssertFalse(row.bodies.isEmpty)
            XCTAssertTrue(row.bodies.values.allSatisfy { $0.contains("$EXPR") }, row.key)
        }
    }
}
