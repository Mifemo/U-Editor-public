import XCTest
@testable import UEditorKit

final class ProtectedRangesTests: XCTestCase {
    private func protected(_ text: String) -> [String] {
        ProtectedRanges.ranges(in: text).map { (text as NSString).substring(with: $0) }
    }

    func testFrontMatterCodeAndMath() {
        let text = "---\ntitle: x\n---\nHello `code` and $x^2$ costs $5 and $6.\n\n```swift\nlet a = 1\n```\nEnd"
        XCTAssertEqual(protected(text), ["---\ntitle: x\n---\n", "`code`", "$x^2$", "```swift\nlet a = 1\n```"])
    }

    func testInlineCodeInsideFenceIsNotCountedTwice() {
        let text = "Text\n```\nlet s = `x`\n```\n"
        XCTAssertEqual(protected(text), ["```\nlet s = `x`\n```"])
    }

    func testDisplayMathAndUnclosedFence() {
        XCTAssertEqual(protected("A $$\\sum x$$ B"), ["$$\\sum x$$"])
        XCTAssertEqual(protected("Prose\n~~~\ncode"), ["~~~\ncode"])
    }

    func testPlainProseHasNoRanges() {
        XCTAssertTrue(protected("Just a sentence that costs $5.").isEmpty)
    }
}
