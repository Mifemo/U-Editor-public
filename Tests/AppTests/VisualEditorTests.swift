#if os(macOS)
import XCTest
import AppKit
@testable import UEditorKit

/// The Markdown <-> rich text codec behind `VisualMarkdownEditor` (the pure parts; no views).
final class VisualMarkdownCodecTests: XCTestCase {
    private typealias Codec = VisualMarkdownCodec
    private typealias Span = VisualMarkdownCodec.Span
    private typealias Style = VisualMarkdownCodec.InlineStyle

    private let theme = VisualMarkdownTheme(fontSize: 15, isDark: false)

    func testClassifiesBlockLines() {
        XCTAssertEqual(Codec.classify("## Title"), Codec.Line(kind: .heading2, prefix: "## ", content: "Title"))
        XCTAssertEqual(Codec.classify("  - [x] done"), Codec.Line(kind: .task, prefix: "  - [x] ", content: "done"))
        XCTAssertEqual(Codec.classify("3. third"), Codec.Line(kind: .ordered, prefix: "3. ", content: "third"))
        XCTAssertEqual(Codec.classify("> quoted"), Codec.Line(kind: .quote, prefix: "> ", content: "quoted"))
        XCTAssertEqual(Codec.classify("#hashtag").kind, .body)
        XCTAssertEqual(Codec.classify("---").kind, .raw)
        XCTAssertEqual(Codec.classify("| a | b |").kind, .raw)

        var fence: VisualMarkdownCodec.Fence? = nil
        XCTAssertEqual(Codec.classify("```swift", openFence: &fence).kind, .fenceOpen)
        XCTAssertEqual(Codec.classify("# not a heading", openFence: &fence).kind, .code)
        XCTAssertEqual(Codec.classify("```", openFence: &fence).kind, .fenceClose)
        XCTAssertNil(fence)
    }

    func testParsesInlineMarkup() {
        XCTAssertEqual(Codec.parseInline("A **bold** *it* `code` [link](https://x.y) ~~gone~~"), [
            Span("A "),
            Span("bold", Style(bold: true)),
            Span(" "),
            Span("it", Style(italic: true)),
            Span(" "),
            Span("code", Style(code: true)),
            Span(" "),
            Span("link", Style(link: "https://x.y")),
            Span(" "),
            Span("gone", Style(strikethrough: true))
        ])
    }

    func testInlineSerializationRoundTrips() {
        let samples = [
            "plain text",
            "A **bold** and *italic* word",
            "***both*** and ~~strike~~",
            "`a*b` and [site](https://example.com)",
            "**bold [link](u) inside**",
            "<u>under</u> line",
            "![alt](img.png) image"
        ]
        for sample in samples {
            XCTAssertEqual(Codec.serializeInline(Codec.parseInline(sample)), sample, sample)
        }
    }

    func testPlainTextIsEscapedOnlyWhereNeeded() {
        XCTAssertEqual(Codec.serializeInline([Span("2*3 = 6 and snake_case")]), "2\\*3 = 6 and snake_case")
        XCTAssertEqual(Codec.parseInline("2\\*3"), [Span("2*3")])
        XCTAssertEqual(Codec.escapeBlockStart("# not a heading"), "\\# not a heading")
        XCTAssertEqual(Codec.escapeBlockStart("1. not a list"), "1\\. not a list")
        XCTAssertEqual(Codec.escapeBlockStart("just text"), "just text")
    }

    func testUntouchedDocumentRoundTripsExactly() {
        let markdown = "# Title\n\nSome __bold__ text with a_b and * star\n- [ ] task\n  1) nested\n> quote\n"
            + "```swift\nlet x = 1 // *not* emphasis\n```\n| a | b |\n|---|---|\n![img](pic.png)\n"
        let rendered = Codec.render(markdown: markdown, theme: theme)
        XCTAssertEqual(Codec.markdown(from: rendered), markdown)
    }

    func testEditedParagraphsAreRegenerated() {
        let rendered = Codec.render(markdown: "Hello __world__\n- item", theme: theme)
        XCTAssertEqual(rendered.string, "Hello world\n•\titem")
        let world = (rendered.string as NSString).range(of: "world")
        let boldAttributes = rendered.attributes(at: NSMaxRange(world) - 1, effectiveRange: nil)
        rendered.insert(NSAttributedString(string: "s", attributes: boldAttributes), at: NSMaxRange(world))
        let itemAttributes = rendered.attributes(at: rendered.length - 1, effectiveRange: nil)
        rendered.append(NSAttributedString(string: "s", attributes: itemAttributes))
        XCTAssertEqual(Codec.markdown(from: rendered), "Hello **worlds**\n- items")
    }

    func testListMarkersAreDisplayOnly() {
        let rendered = Codec.render(markdown: "- one\n2. two\n- [x] three", theme: theme)
        XCTAssertEqual(rendered.string, "•\tone\n2.\ttwo\n☑\tthree")
        XCTAssertEqual(Codec.markdown(from: rendered), "- one\n2. two\n- [x] three")
    }

    func testApplyBlockStyleToMarkdownLines() {
        XCTAssertEqual(Codec.applyBlockStyle(.heading(2), to: ["Title"]), ["## Title"])
        XCTAssertEqual(Codec.applyBlockStyle(.heading(1), to: ["- item"]), ["# item"])
        XCTAssertEqual(Codec.applyBlockStyle(.ordered, to: ["a", "", "b"]), ["1. a", "", "2. b"])
        XCTAssertEqual(Codec.applyBlockStyle(.task, to: ["> todo"]), ["- [ ] todo"])
        XCTAssertEqual(Codec.applyBlockStyle(.codeBlock, to: ["let x = 1"]), ["```", "let x = 1", "```"])
        XCTAssertEqual(Codec.applyBlockStyle(.body, to: ["```", "# keep", "```"]), ["# keep"])
        XCTAssertEqual(Codec.applyBlockStyle(.heading(1), to: [""]), ["# "])
    }

    func testListContinuationAndTaskToggle() {
        XCTAssertEqual(Codec.nextListPrefix(after: "  9. "), "  10. ")
        XCTAssertEqual(Codec.nextListPrefix(after: "- [x] "), "- [ ] ")
        XCTAssertEqual(Codec.nextListPrefix(after: "* "), "* ")
        XCTAssertEqual(Codec.toggleTaskLine("- [ ] buy milk"), "- [x] buy milk")
        XCTAssertEqual(Codec.toggleTaskLine("plain"), "plain")
    }

    func testParagraphRange() {
        let text = "one\ntwo\nthree" as NSString
        XCTAssertEqual(Codec.paragraphRange(in: text, for: NSRange(location: 5, length: 0)), NSRange(location: 4, length: 4))
        XCTAssertEqual(Codec.paragraphRange(in: text, for: NSRange(location: 1, length: 5)), NSRange(location: 0, length: 8))
        XCTAssertEqual(Codec.paragraphRange(in: text, for: NSRange(location: 13, length: 0)), NSRange(location: 8, length: 5))
    }
}
#endif
