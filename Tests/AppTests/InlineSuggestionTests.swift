#if os(macOS)
import XCTest
@testable import UEditorKit

/// Cleaning AI answers for ghost text, and when the editor asks for a suggestion.
final class InlineSuggestionTests: XCTestCase {
    func testStripsCodeFences() {
        XCTAssertEqual(InlineSuggestionService.clean("```swift\nreturn x\n```", prefix: "func f() {\n    ", suffix: "\n}"),
                       "return x")
    }

    func testStripsARepeatedLineStart() {
        XCTAssertEqual(InlineSuggestionService.clean("let total = price * 2", prefix: "let total = ", suffix: ""),
                       "price * 2")
        XCTAssertEqual(InlineSuggestionService.clean("    let total = price * 2", prefix: "    let total = ", suffix: ""),
                       "price * 2")
    }

    func testKeepsCompletionsThatMerelyStartLikeAShortLine() {
        XCTAssertEqual(InlineSuggestionService.clean("nd then", prefix: "a", suffix: ""), "nd then")
        XCTAssertEqual(InlineSuggestionService.clean("and b", prefix: "a", suffix: ""), "and b")
    }

    func testStripsRepeatedIndentationOnAnEmptyLine() {
        XCTAssertEqual(InlineSuggestionService.clean("    return 1", prefix: "if x {\n    ", suffix: "\n}"), "return 1")
    }

    func testDropsTheCursorMarkerAndBlankAnswers() {
        XCTAssertEqual(InlineSuggestionService.clean("\(InlineSuggestionService.cursorMarker)done", prefix: "abc ", suffix: ""),
                       "done")
        XCTAssertNil(InlineSuggestionService.clean("  \n ", prefix: "abc ", suffix: ""))
        XCTAssertNil(InlineSuggestionService.clean("", prefix: "abc ", suffix: ""))
    }

    func testLimitsTheLength() {
        let raw = (1...30).map { "line \($0)" }.joined(separator: "\n")
        let cleaned = InlineSuggestionService.clean(raw, prefix: "start\n", suffix: "")
        XCTAssertEqual(cleaned?.components(separatedBy: "\n").count, InlineSuggestionService.maxLines)
    }

    func testAsksOnlyAtTheEndOfALine() {
        let text = "let x = 1\nlet y" as NSString
        let atEnd = SyntaxTextView.inlineSuggestionContext(in: text, caret: text.length)
        XCTAssertEqual(atEnd?.prefix, "let x = 1\nlet y")
        XCTAssertEqual(atEnd?.suffix, "")
        XCTAssertNil(SyntaxTextView.inlineSuggestionContext(in: text, caret: 4), "caret inside a line")

        let trailing = "value = 2   \nnext" as NSString
        XCTAssertEqual(SyntaxTextView.inlineSuggestionContext(in: trailing, caret: 9)?.suffix, "   \nnext")
        XCTAssertNil(SyntaxTextView.inlineSuggestionContext(in: "ab" as NSString, caret: 2), "too little context")
    }
}
#endif
