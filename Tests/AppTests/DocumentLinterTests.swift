import XCTest
@testable import UEditorKit

final class DocumentLinterTests: XCTestCase {
    private func messages(_ text: String, _ language: String) -> [String] {
        DocumentLinter.issues(in: text, languageId: language).map(\.message)
    }

    func testMarkdownFenceAndInlineCode() {
        XCTAssertEqual(messages("# Title\n```swift\nlet a = 1\n", "markdown"), ["Code block is not closed (```)"])
        XCTAssertEqual(messages("Use `code here\n", "markdown"), ["Inline code is not closed (`)"])
        XCTAssertTrue(messages("Use `a` and ``b`` and\n```\n` inside fence\n```\n", "markdown").isEmpty)
    }

    func testMarkdownIssuePosition() {
        let issue = DocumentLinter.issues(in: "ok\nx `y", languageId: "md").first
        XCTAssertEqual(issue?.line, 1)
        XCTAssertEqual(issue?.column, 2)
    }

    func testLaTeXEnvironmentsAndBraces() {
        XCTAssertTrue(messages("\\begin{itemize}\n\\item a % }\n\\end{itemize}\n", "latex").isEmpty)
        XCTAssertEqual(messages("\\begin{figure}\n\\begin{center}\n\\end{figure}\n", "tex"),
                       ["\\begin{center} is not closed"])
        XCTAssertEqual(messages("\\end{table}", "tex"), ["\\end{table} without \\begin{table}"])
        XCTAssertEqual(messages("\\textbf{a", "tex"), ["Unmatched {"])
        XCTAssertTrue(messages("50\\% \\{ literal", "tex").isEmpty)
        XCTAssertTrue(messages("\\begin{verbatim}\n{ \\end{x}\n\\end{verbatim}", "tex").isEmpty)
    }

    func testHTMLTags() {
        XCTAssertTrue(messages("<ul><li>a<li>b</ul><br><img src=x>", "html").isEmpty)
        XCTAssertEqual(messages("<div><span>x</div>", "html"), ["<span> is not closed"])
        XCTAssertEqual(messages("</section>", "html"), ["</section> without <section>"])
        XCTAssertTrue(messages("<script>if (a < b) { x('</div>') }</script><!-- <div> -->", "html").isEmpty)
    }

    func testJSONAndXMLAndYAML() {
        XCTAssertTrue(messages("{\"a\": [1, 2]}", "json").isEmpty)
        XCTAssertEqual(DocumentLinter.issues(in: "{\"a\": }", languageId: "json").count, 1)
        XCTAssertTrue(messages("<a><b/></a>", "xml").isEmpty)
        XCTAssertEqual(DocumentLinter.issues(in: "<a><b></a>", languageId: "xml").count, 1)
        XCTAssertEqual(messages("a:\n\tb: 1\n", "yaml"), ["YAML does not allow tabs for indentation"])
        XCTAssertTrue(messages("anything", "swift").isEmpty)
    }

    func testLineAndColumnFromMessage() {
        XCTAssertEqual(DocumentLinter.lineAndColumn(inMessage: "Badly formed object around line 3, column 7.").line, 2)
        XCTAssertEqual(DocumentLinter.lineAndColumn(inMessage: "Badly formed object around line 3, column 7.").column, 6)
        XCTAssertEqual(DocumentLinter.lineAndColumn(inMessage: "No position").line, 0)
    }
}
