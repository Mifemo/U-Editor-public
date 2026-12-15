#if canImport(XCTest)
import XCTest
#else
import Foundation
import XCTestShim
#endif
@testable import MarkdownCore

final class MarkdownParserTests: XCTestCase {

    let parser = MarkdownParser()

    // MARK: - Headings

    func testATXHeadingH1() {
        let result = parser.parse("# Hello World")
        XCTAssertEqual(result, "<h1 id=\"hello-world\">Hello World</h1>\n")
    }

    func testATXHeadingH2() {
        let result = parser.parse("## Second Level")
        XCTAssertEqual(result, "<h2 id=\"second-level\">Second Level</h2>\n")
    }

    func testATXHeadingH3() {
        let result = parser.parse("### Third Level")
        XCTAssertEqual(result, "<h3 id=\"third-level\">Third Level</h3>\n")
    }

    func testATXHeadingH6() {
        let result = parser.parse("###### Sixth Level")
        XCTAssertEqual(result, "<h6 id=\"sixth-level\">Sixth Level</h6>\n")
    }

    func testHeadingWithTrailingHashes() {
        let result = parser.parse("## Heading ##")
        XCTAssertEqual(result, "<h2 id=\"heading\">Heading</h2>\n")
    }

    func testNotAHeadingWithoutSpace() {
        let result = parser.parse("#NotAHeading")
        // Should be treated as a paragraph since there's no space after #
        XCTAssertTrue(result.contains("<p>"))
    }

    // MARK: - Paragraphs

    func testSimpleParagraph() {
        let result = parser.parse("This is a paragraph.")
        XCTAssertEqual(result, "<p>This is a paragraph.</p>\n")
    }

    func testMultiLineParagraph() {
        let result = parser.parse("Line one\nLine two")
        XCTAssertEqual(result, "<p>Line one Line two</p>\n")
    }

    func testTwoParagraphs() {
        let result = parser.parse("Paragraph one.\n\nParagraph two.")
        XCTAssertTrue(result.contains("<p>Paragraph one.</p>"))
        XCTAssertTrue(result.contains("<p>Paragraph two.</p>"))
    }

    // MARK: - Emphasis

    func testBoldWithAsterisks() {
        let result = parser.parseInline("This is **bold** text")
        XCTAssertTrue(result.contains("<strong>bold</strong>"))
    }

    func testBoldWithUnderscores() {
        let result = parser.parseInline("This is __bold__ text")
        XCTAssertTrue(result.contains("<strong>bold</strong>"))
    }

    func testItalicWithAsterisk() {
        let result = parser.parseInline("This is *italic* text")
        XCTAssertTrue(result.contains("<em>italic</em>"))
    }

    func testItalicWithUnderscore() {
        let result = parser.parseInline("This is _italic_ text")
        XCTAssertTrue(result.contains("<em>italic</em>"))
    }

    func testBoldItalic() {
        let result = parser.parseInline("This is ***bold italic*** text")
        XCTAssertTrue(result.contains("<strong><em>bold italic</em></strong>"))
    }

    func testStrikethrough() {
        let result = parser.parseInline("This is ~~deleted~~ text")
        XCTAssertTrue(result.contains("<del>deleted</del>"))
    }

    // MARK: - Inline Code

    func testInlineCode() {
        let result = parser.parseInline("Use `print()` function")
        XCTAssertTrue(result.contains("<code>print()</code>"))
    }

    // MARK: - Links and Images

    func testLink() {
        let result = parser.parseInline("[GitHub](https://github.com)")
        XCTAssertTrue(result.contains("<a href=\"https://github.com\">GitHub</a>"))
    }

    func testImage() {
        let result = parser.parseInline("![Alt text](image.png)")
        XCTAssertTrue(result.contains("<img src=\"image.png\" alt=\"Alt text\" />"))
    }

    // MARK: - Code Blocks

    func testFencedCodeBlock() {
        let markdown = """
        ```swift
        let x = 42
        ```
        """
        let result = parser.parse(markdown)
        XCTAssertTrue(result.contains("<pre><code class=\"language-swift\">"))
        XCTAssertTrue(result.contains("let x = 42"))
        XCTAssertTrue(result.contains("</code></pre>"))
    }

    func testFencedCodeBlockWithoutLanguage() {
        let markdown = """
        ```
        some code
        ```
        """
        let result = parser.parse(markdown)
        XCTAssertTrue(result.contains("<pre><code>"))
        XCTAssertTrue(result.contains("some code"))
    }

    // MARK: - Lists

    func testUnorderedListDash() {
        let markdown = "- Item 1\n- Item 2\n- Item 3"
        let result = parser.parse(markdown)
        XCTAssertTrue(result.contains("<ul>"))
        XCTAssertTrue(result.contains("<li>Item 1</li>"))
        XCTAssertTrue(result.contains("<li>Item 2</li>"))
        XCTAssertTrue(result.contains("<li>Item 3</li>"))
        XCTAssertTrue(result.contains("</ul>"))
    }

    func testUnorderedListAsterisk() {
        let markdown = "* Item A\n* Item B"
        let result = parser.parse(markdown)
        XCTAssertTrue(result.contains("<ul>"))
        XCTAssertTrue(result.contains("<li>Item A</li>"))
        XCTAssertTrue(result.contains("<li>Item B</li>"))
    }

    func testOrderedList() {
        let markdown = "1. First\n2. Second\n3. Third"
        let result = parser.parse(markdown)
        XCTAssertTrue(result.contains("<ol>"))
        XCTAssertTrue(result.contains("<li>First</li>"))
        XCTAssertTrue(result.contains("<li>Second</li>"))
        XCTAssertTrue(result.contains("<li>Third</li>"))
        XCTAssertTrue(result.contains("</ol>"))
    }

    // MARK: - Blockquotes

    func testBlockquote() {
        let markdown = "> This is a quote"
        let result = parser.parse(markdown)
        XCTAssertTrue(result.contains("<blockquote>"))
        XCTAssertTrue(result.contains("This is a quote"))
        XCTAssertTrue(result.contains("</blockquote>"))
    }

    func testMultiLineBlockquote() {
        let markdown = "> Line one\n> Line two"
        let result = parser.parse(markdown)
        XCTAssertTrue(result.contains("<blockquote>"))
        XCTAssertTrue(result.contains("Line one"))
        XCTAssertTrue(result.contains("Line two"))
    }

    // MARK: - Horizontal Rule

    func testHorizontalRuleDashes() {
        let result = parser.parse("---")
        XCTAssertEqual(result, "<hr />\n")
    }

    func testHorizontalRuleAsterisks() {
        let result = parser.parse("***")
        XCTAssertEqual(result, "<hr />\n")
    }

    func testHorizontalRuleUnderscores() {
        let result = parser.parse("___")
        XCTAssertEqual(result, "<hr />\n")
    }

    // MARK: - Tables

    func testSimpleTable() {
        let markdown = """
        | Header 1 | Header 2 |
        | -------- | -------- |
        | Cell 1   | Cell 2   |
        | Cell 3   | Cell 4   |
        """
        let result = parser.parse(markdown)
        XCTAssertTrue(result.contains("<table>"))
        XCTAssertTrue(result.contains("<thead>"))
        XCTAssertTrue(result.contains("<th"))
        XCTAssertTrue(result.contains("Header 1"))
        XCTAssertTrue(result.contains("Header 2"))
        XCTAssertTrue(result.contains("<tbody>"))
        XCTAssertTrue(result.contains("<td"))
        XCTAssertTrue(result.contains("Cell 1"))
        XCTAssertTrue(result.contains("</table>"))
    }

    func testTableAlignment() {
        let markdown = """
        | Left | Center | Right |
        | :--- | :----: | ----: |
        | L    | C      | R     |
        """
        let result = parser.parse(markdown)
        XCTAssertTrue(result.contains("text-align: left"))
        XCTAssertTrue(result.contains("text-align: center"))
        XCTAssertTrue(result.contains("text-align: right"))
    }

    // MARK: - HTML Escaping

    func testHTMLEscaping() {
        let result = parser.escapeHTML("<script>alert('xss')</script>")
        XCTAssertFalse(result.contains("<script>"))
        XCTAssertTrue(result.contains("&lt;script&gt;"))
    }

    func testAmpersandEscaping() {
        let result = parser.escapeHTML("Tom & Jerry")
        XCTAssertTrue(result.contains("Tom &amp; Jerry"))
    }

    // MARK: - Complex Documents

    func testComplexDocument() {
        let markdown = """
        # Project Title

        A brief description of the project.

        ## Features

        - Feature one
        - Feature two
        - Feature three

        ## Installation

        ```bash
        git clone https://example.com
        cd project
        ```

        ## Usage

        Use the **main** function to start:

        1. Open terminal
        2. Run `./start`
        3. Visit [localhost](http://localhost:8080)

        ---

        > Note: This is a blockquote

        | Command | Description |
        | ------- | ----------- |
        | start   | Starts app  |
        | stop    | Stops app   |
        """

        let result = parser.parse(markdown)

        // Check all major elements are present
        XCTAssertTrue(result.contains("<h1 id=\"project-title\">Project Title</h1>"))
        XCTAssertTrue(result.contains("<h2 id=\"features\">Features</h2>"))
        XCTAssertTrue(result.contains("<ul>"))
        XCTAssertTrue(result.contains("<li>Feature one</li>"))
        XCTAssertTrue(result.contains("<pre><code"))
        XCTAssertTrue(result.contains("<strong>main</strong>"))
        XCTAssertTrue(result.contains("<ol>"))
        XCTAssertTrue(result.contains("<code>./start</code>"))
        XCTAssertTrue(result.contains("<a href="))
        XCTAssertTrue(result.contains("<hr />"))
        XCTAssertTrue(result.contains("<blockquote>"))
        XCTAssertTrue(result.contains("<table>"))
    }

    // MARK: - Edge Cases

    func testEmptyInput() {
        let result = parser.parse("")
        XCTAssertEqual(result, "")
    }

    func testOnlyWhitespace() {
        let result = parser.parse("   \n   \n   ")
        XCTAssertEqual(result, "")
    }

    func testCodeBlockPreservesContent() {
        let markdown = """
        ```
        **not bold**
        # not heading
        ```
        """
        let result = parser.parse(markdown)
        // Content inside code blocks should be escaped, not parsed as Markdown
        XCTAssertFalse(result.contains("<strong>"))
        XCTAssertFalse(result.contains("<h1>"))
    }

    // MARK: - Phase 1 new tests

    func testSetextH1() {
        let result = parser.parse("Hello\n=====")
        XCTAssertTrue(result.contains("<h1 id=\"hello\">Hello</h1>"))
    }

    func testSetextH2() {
        let result = parser.parse("Hello\n-----")
        XCTAssertTrue(result.contains("<h2 id=\"hello\">Hello</h2>"))
    }

    func testYAMLFrontMatter() {
        let md = "---\ntitle: Test\n---\n# After"
        let result = parser.parse(md)
        XCTAssertFalse(result.contains("title:"))
        XCTAssertTrue(result.contains("<h1 id=\"after\">After</h1>"))
    }

    func testTaskListUnchecked() {
        let result = parser.parse("- [ ] Buy milk")
        XCTAssertTrue(result.contains("<input type=\"checkbox\" disabled>"))
        XCTAssertTrue(result.contains("Buy milk"))
    }

    func testTaskListChecked() {
        let result = parser.parse("- [x] Done")
        XCTAssertTrue(result.contains("<input type=\"checkbox\" checked disabled>"))
        XCTAssertTrue(result.contains("Done"))
    }

    func testDefinitionList() {
        let result = parser.parse("Apple\n: A fruit")
        XCTAssertTrue(result.contains("<dl>"))
        XCTAssertTrue(result.contains("<dt>Apple</dt>"))
        XCTAssertTrue(result.contains("<dd>A fruit</dd>"))
    }

    func testAdmonitionNote() {
        let result = parser.parse("> [!NOTE]\n> This is a note.")
        XCTAssertTrue(result.contains("admonition-note"))
        XCTAssertTrue(result.contains("Note"))
    }

    func testAdmonitionWarning() {
        let result = parser.parse("> [!WARNING]\n> Be careful.")
        XCTAssertTrue(result.contains("admonition-warning"))
    }

    func testMathBlock() {
        let result = parser.parse("$$\nE=mc^2\n$$")
        XCTAssertTrue(result.contains("math display"))
        XCTAssertTrue(result.contains("E=mc^2"))
    }

    func testInlineMath() {
        let result = parser.parseInline("$x^2$")
        XCTAssertTrue(result.contains("math inline"))
    }

    func testMathIsNotMarkdown() {
        let result = parser.parseInline("$x_1 + y_1 = \\{a, b\\}$ and $a^2$")
        XCTAssertFalse(result.contains("<em>"))
        XCTAssertFalse(result.contains("<sup>"))
        XCTAssertTrue(result.contains("x_1 + y_1 = \\{a, b\\}"))
        XCTAssertTrue(parser.parseInline("\\(x\\)").contains("<span class=\"math inline\">\\(x\\)</span>"))
    }

    func testPricesAndCodeAreNotMath() {
        XCTAssertFalse(parser.parseInline("costs $5 and $10 today").contains("math"))
        XCTAssertFalse(parser.parseInline("`echo $HOME $PATH`").contains("math"))
        XCTAssertTrue(parser.parseInline("`echo $HOME $PATH`").contains("<code>echo $HOME $PATH</code>"))
        XCTAssertEqual(parser.parseInline("\\$5"), "$5")
    }

    func testDisplayMathIsEscaped() {
        let result = parser.parse("$$\na<b\n$$")
        XCTAssertTrue(result.contains("a&lt;b"))
    }

    func testHighlight() {
        let result = parser.parseInline("==highlighted==")
        XCTAssertEqual(result, "<mark>highlighted</mark>")
    }

    func testSuperscript() {
        let result = parser.parseInline("^sup^")
        XCTAssertTrue(result.contains("<sup>sup</sup>"))
    }

    func testSubscript() {
        let result = parser.parseInline("~sub~")
        XCTAssertTrue(result.contains("<sub>sub</sub>"))
    }

    func testEmojiShortcode() {
        let result = parser.parseInline(":smile:")
        XCTAssertTrue(result.contains("😄"))
    }

    func testEscapeSequence() {
        let result = parser.parseInline("\\*not bold\\*")
        XCTAssertFalse(result.contains("<em>"))
        XCTAssertFalse(result.contains("<strong>"))
    }

    func testAutolink() {
        let result = parser.parseInline("<https://example.com>")
        XCTAssertTrue(result.contains("<a href=\"https://example.com\">"))
    }

    func testFootnoteReference() {
        let md = "[^1]: Footnote text\n\nSee [^1]."
        let result = parser.parse(md)
        XCTAssertTrue(result.contains("footnotes"))
        XCTAssertTrue(result.contains("Footnote text"))
    }

    func testHardLineBreakTwoSpaces() {
        let result = parser.parse("Line one  \nLine two")
        XCTAssertTrue(result.contains("<br />"))
    }

    func testInlineHTMLPassthrough() {
        let result = parser.parse("<div class=\"custom\">content</div>")
        XCTAssertTrue(result.contains("<div class=\"custom\">"))
    }

    func testDefinitionsInsideCodeFencesStayInTheCode() {
        let markdown = """
        ```
        [id]: https://example.com
        [^1]: note
        ```
        """
        let html = MarkdownParser().parse(markdown)
        XCTAssertTrue(html.contains("[id]: https://example.com"), html)
        XCTAssertTrue(html.contains("[^1]: note"), html)
        XCTAssertFalse(html.contains("footnotes"), html)
    }
}
