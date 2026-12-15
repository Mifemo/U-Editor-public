#if canImport(XCTest)
import XCTest
#else
import Foundation
import XCTestShim
#endif
@testable import MarkdownCore

final class MarkdownFormatterTests: XCTestCase {

    private let formatter = MarkdownFormatter()

    func testNormalizesHeadingSpacing() {
        XCTAssertEqual(formatter.format("#   Heading"), "# Heading\n")
        XCTAssertEqual(formatter.format("##\tSub"), "## Sub\n")
    }

    func testLeavesNonHeadingHashUntouched() {
        // No space after the # — this is a paragraph, not a heading.
        XCTAssertEqual(formatter.format("#hashtag"), "#hashtag\n")
    }

    func testNormalizesUnorderedBullets() {
        XCTAssertEqual(formatter.format("* one\n+ two\n- three"),
                       "- one\n- two\n- three\n")
    }

    func testPreservesBulletIndentation() {
        XCTAssertEqual(formatter.format("  * nested"), "  - nested\n")
    }

    func testLeavesThematicBreaksAlone() {
        XCTAssertEqual(formatter.format("***"), "***\n")
        XCTAssertEqual(formatter.format("* * *"), "* * *\n")
    }

    func testStripsTrailingWhitespaceAndCollapsesBlankLines() {
        XCTAssertEqual(formatter.format("a   \n\n\n\nb"), "a\n\nb\n")
    }

    func testTrimsLeadingAndTrailingBlankLinesAndAddsFinalNewline() {
        XCTAssertEqual(formatter.format("\n\nhello\n\n\n"), "hello\n")
    }

    func testPreservesFencedCodeVerbatim() {
        let input = "```\n* not a bullet\n#notheading\n```"
        XCTAssertEqual(formatter.format(input), "```\n* not a bullet\n#notheading\n```\n")
    }

    func testNormalizesCarriageReturns() {
        XCTAssertEqual(formatter.format("a\r\nb"), "a\nb\n")
    }

    func testIsIdempotentOnCleanDocument() {
        let clean = "# Title\n\nHello world.\n\n- one\n- two\n"
        XCTAssertEqual(formatter.format(clean), clean)
    }
}
