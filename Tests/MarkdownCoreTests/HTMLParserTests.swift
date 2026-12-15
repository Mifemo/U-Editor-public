#if canImport(XCTest)
import XCTest
#else
import Foundation
import XCTestShim
#endif
@testable import MarkdownCore

final class HTMLParserTests: XCTestCase {

    // MARK: - Headings

    func testH1ConvertsToMarkdownHeading() {
        let parser = HTMLParser()
        let result = parser.convertToMarkdown("<h1>Hello World</h1>")
        XCTAssertTrue(result.contains("# Hello World"))
    }

    func testH2ToMarkdown() {
        let parser = HTMLParser()
        let result = parser.convertToMarkdown("<h2>Subtitle</h2>")
        XCTAssertTrue(result.contains("## Subtitle"))
    }

    func testH3ToH6() {
        let parser = HTMLParser()
        XCTAssertTrue(parser.convertToMarkdown("<h3>A</h3>").contains("### A"))
        XCTAssertTrue(parser.convertToMarkdown("<h4>B</h4>").contains("#### B"))
        XCTAssertTrue(parser.convertToMarkdown("<h5>C</h5>").contains("##### C"))
        XCTAssertTrue(parser.convertToMarkdown("<h6>D</h6>").contains("###### D"))
    }

    // MARK: - Paragraphs

    func testParagraph() {
        let parser = HTMLParser()
        let result = parser.convertToMarkdown("<p>Hello, world.</p>")
        XCTAssertTrue(result.contains("Hello, world."))
    }

    func testMultipleParagraphs() {
        let parser = HTMLParser()
        let result = parser.convertToMarkdown("<p>First</p><p>Second</p>")
        XCTAssertTrue(result.contains("First"))
        XCTAssertTrue(result.contains("Second"))
    }

    // MARK: - Inline Formatting

    func testBoldStrong() {
        let parser = HTMLParser()
        XCTAssertTrue(parser.convertToMarkdown("<strong>bold</strong>").contains("**bold**"))
        XCTAssertTrue(parser.convertToMarkdown("<b>bold</b>").contains("**bold**"))
    }

    func testItalicEm() {
        let parser = HTMLParser()
        XCTAssertTrue(parser.convertToMarkdown("<em>italic</em>").contains("*italic*"))
        XCTAssertTrue(parser.convertToMarkdown("<i>italic</i>").contains("*italic*"))
    }

    func testStrikethrough() {
        let parser = HTMLParser()
        XCTAssertTrue(parser.convertToMarkdown("<del>removed</del>").contains("~~removed~~"))
        XCTAssertTrue(parser.convertToMarkdown("<s>removed</s>").contains("~~removed~~"))
    }

    func testInlineCode() {
        let parser = HTMLParser()
        let result = parser.convertToMarkdown("<p>Use <code>let x = 1</code> here.</p>")
        XCTAssertTrue(result.contains("`let x = 1`"))
    }

    // MARK: - Links and Images

    func testLink() {
        let parser = HTMLParser()
        let result = parser.convertToMarkdown("<a href=\"https://example.com\">Example</a>")
        XCTAssertTrue(result.contains("[Example](https://example.com)"))
    }

    func testImage() {
        let parser = HTMLParser()
        let result = parser.convertToMarkdown("<img src=\"image.png\" alt=\"A diagram\" />")
        XCTAssertTrue(result.contains("![A diagram](image.png)"))
    }

    func testImageSelfClosingWithoutSlash() {
        let parser = HTMLParser()
        let result = parser.convertToMarkdown("<img src=\"pic.jpg\" alt=\"photo\">")
        XCTAssertTrue(result.contains("![photo](pic.jpg)"))
    }

    // MARK: - Code Blocks

    func testFencedCodeBlock() {
        let parser = HTMLParser()
        let html = "<pre><code class=\"language-swift\">let x = 1\n</code></pre>"
        let result = parser.convertToMarkdown(html)
        XCTAssertTrue(result.contains("```swift"))
        XCTAssertTrue(result.contains("let x = 1"))
        XCTAssertTrue(result.contains("```"))
    }

    func testFencedCodeBlockNoLanguage() {
        let parser = HTMLParser()
        let html = "<pre><code>plain code\n</code></pre>"
        let result = parser.convertToMarkdown(html)
        XCTAssertTrue(result.contains("```"))
        XCTAssertTrue(result.contains("plain code"))
    }

    // MARK: - Lists

    func testUnorderedList() {
        let parser = HTMLParser()
        let html = "<ul><li>Alpha</li><li>Beta</li></ul>"
        let result = parser.convertToMarkdown(html)
        XCTAssertTrue(result.contains("- Alpha"))
        XCTAssertTrue(result.contains("- Beta"))
    }

    func testOrderedList() {
        let parser = HTMLParser()
        let html = "<ol><li>First</li><li>Second</li></ol>"
        let result = parser.convertToMarkdown(html)
        XCTAssertTrue(result.contains("1. First"))
        XCTAssertTrue(result.contains("2. Second"))
    }

    // MARK: - Blockquote

    func testBlockquote() {
        let parser = HTMLParser()
        let html = "<blockquote><p>A quote.</p></blockquote>"
        let result = parser.convertToMarkdown(html)
        XCTAssertTrue(result.contains("> "))
        XCTAssertTrue(result.contains("A quote."))
    }

    // MARK: - Horizontal Rule

    func testHorizontalRule() {
        let parser = HTMLParser()
        let result = parser.convertToMarkdown("<hr />")
        XCTAssertTrue(result.contains("---"))
    }

    // MARK: - Tables

    func testTable() {
        let parser = HTMLParser()
        let html = """
        <table>
        <thead><tr><th>Name</th><th>Value</th></tr></thead>
        <tbody><tr><td>Foo</td><td>1</td></tr></tbody>
        </table>
        """
        let result = parser.convertToMarkdown(html)
        XCTAssertTrue(result.contains("| Name | Value |"))
        XCTAssertTrue(result.contains("| --- | --- |"))
        XCTAssertTrue(result.contains("| Foo | 1 |"))
    }

    // MARK: - HTML Entities

    func testHTMLEntitiesDecoded() {
        let parser = HTMLParser()
        let result = parser.convertToMarkdown("<p>5 &amp; 3 &lt; 10 &gt; 0</p>")
        XCTAssertTrue(result.contains("5 & 3 < 10 > 0"))
    }

    func testQuoteEntity() {
        let parser = HTMLParser()
        let result = parser.convertToMarkdown("<p>Say &quot;hello&quot;</p>")
        XCTAssertTrue(result.contains("\"hello\""))
    }

    // MARK: - Full Document

    func testFullHTMLDocument() {
        let parser = HTMLParser()
        let html = """
        <!DOCTYPE html>
        <html lang="en">
        <head><title>Test</title></head>
        <body>
        <h1>Title</h1>
        <p>A <strong>bold</strong> paragraph.</p>
        </body>
        </html>
        """
        let result = parser.convertToMarkdown(html)
        XCTAssertTrue(result.contains("# Title"))
        XCTAssertTrue(result.contains("**bold**"))
    }

    // MARK: - Round-Trip: Markdown → HTML → Markdown

    func testRoundTripHeadingsAndParagraph() {
        let original = "# Hello\n\nA paragraph."
        let html = HTMLRenderer().renderBody(markdown: original)
        let parser = HTMLParser()
        let recovered = parser.convertToMarkdown(html)
        XCTAssertTrue(recovered.contains("# Hello"))
        XCTAssertTrue(recovered.contains("A paragraph."))
    }

    func testRoundTripBoldItalic() {
        let original = "**bold** and *italic*"
        let html = HTMLRenderer().renderBody(markdown: original)
        let parser = HTMLParser()
        let recovered = parser.convertToMarkdown(html)
        XCTAssertTrue(recovered.contains("**bold**"))
        XCTAssertTrue(recovered.contains("*italic*"))
    }

    func testRoundTripLink() {
        let original = "[Example](https://example.com)"
        let html = HTMLRenderer().renderBody(markdown: original)
        let parser = HTMLParser()
        let recovered = parser.convertToMarkdown(html)
        XCTAssertTrue(recovered.contains("[Example](https://example.com)"))
    }

    func testRoundTripUnorderedList() {
        let original = "- Alpha\n- Beta\n- Gamma"
        let html = HTMLRenderer().renderBody(markdown: original)
        let parser = HTMLParser()
        let recovered = parser.convertToMarkdown(html)
        XCTAssertTrue(recovered.contains("- Alpha"))
        XCTAssertTrue(recovered.contains("- Beta"))
        XCTAssertTrue(recovered.contains("- Gamma"))
    }

    func testRoundTripCodeBlock() {
        let original = "```swift\nlet x = 1\n```"
        let html = HTMLRenderer().renderBody(markdown: original)
        let parser = HTMLParser()
        let recovered = parser.convertToMarkdown(html)
        XCTAssertTrue(recovered.contains("```swift"))
        XCTAssertTrue(recovered.contains("let x = 1"))
    }

    func testRoundTripTable() {
        let original = "| A | B |\n|---|---|\n| 1 | 2 |"
        let html = HTMLRenderer().renderBody(markdown: original)
        let parser = HTMLParser()
        let recovered = parser.convertToMarkdown(html)
        XCTAssertTrue(recovered.contains("| A | B |"))
        XCTAssertTrue(recovered.contains("| 1 | 2 |"))
    }

    func testRoundTripBlockquote() {
        let original = "> A quote"
        let html = HTMLRenderer().renderBody(markdown: original)
        let parser = HTMLParser()
        let recovered = parser.convertToMarkdown(html)
        XCTAssertTrue(recovered.contains("> "))
        XCTAssertTrue(recovered.contains("A quote"))
    }

    func testRoundTripHorizontalRule() {
        let original = "---"
        let html = HTMLRenderer().renderBody(markdown: original)
        let parser = HTMLParser()
        let recovered = parser.convertToMarkdown(html)
        XCTAssertTrue(recovered.contains("---"))
    }

    func testRoundTripStrikethrough() {
        let original = "~~removed~~"
        let html = HTMLRenderer().renderBody(markdown: original)
        let parser = HTMLParser()
        let recovered = parser.convertToMarkdown(html)
        XCTAssertTrue(recovered.contains("~~removed~~"))
    }

    func testRoundTripImage() {
        let original = "![Alt text](image.png)"
        let html = HTMLRenderer().renderBody(markdown: original)
        let parser = HTMLParser()
        let recovered = parser.convertToMarkdown(html)
        XCTAssertTrue(recovered.contains("![Alt text](image.png)"))
    }

    // MARK: - Phase 5 new tests

    func testMarkTagRoundTrip() {
        let html = "<p><mark>highlighted</mark></p>"
        let result = HTMLParser().convertToMarkdown(html)
        XCTAssertTrue(result.contains("==highlighted=="))
    }

    func testSupTagRoundTrip() {
        let html = "<p><sup>2</sup></p>"
        let result = HTMLParser().convertToMarkdown(html)
        XCTAssertTrue(result.contains("^2^"))
    }

    func testSubTagRoundTrip() {
        let html = "<p><sub>2</sub></p>"
        let result = HTMLParser().convertToMarkdown(html)
        XCTAssertTrue(result.contains("~2~"))
    }

    func testFigureRoundTrip() {
        let html = "<figure><img src=\"photo.jpg\" alt=\"A photo\" /><figcaption>Caption</figcaption></figure>"
        let result = HTMLParser().convertToMarkdown(html)
        XCTAssertTrue(result.contains("![Caption](photo.jpg)") || result.contains("photo.jpg"))
    }

    func testAbbrRoundTrip() {
        let html = "<p><abbr title=\"HyperText Markup Language\">HTML</abbr></p>"
        let result = HTMLParser().convertToMarkdown(html)
        XCTAssertTrue(result.contains("HTML"))
        XCTAssertTrue(result.contains("HyperText Markup Language"))
    }

    func testMathInlineSpan() {
        let html = "<p><span class=\"math inline\">x^2</span></p>"
        let result = HTMLParser().convertToMarkdown(html)
        XCTAssertTrue(result.contains("$x^2$"))
    }

    func testMathDisplayDiv() {
        let html = "<div class=\"math display\">E=mc^2</div>"
        let result = HTMLParser().convertToMarkdown(html)
        XCTAssertTrue(result.contains("$$"))
    }
}
