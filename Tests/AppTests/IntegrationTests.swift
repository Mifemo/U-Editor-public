import XCTest
@testable import UEditorKit

final class IntegrationTests: XCTestCase {
    func testAppendingSeparatesWithOneNewline() {
        XCTAssertEqual(IntentBridge.appending("new", to: ""), "new\n")
        XCTAssertEqual(IntentBridge.appending("new", to: "old"), "old\nnew\n")
        XCTAssertEqual(IntentBridge.appending("new\n", to: "old\n"), "old\nnew\n")
    }

    func testAppendCreatesAndExtendsFile() throws {
        let path = NSTemporaryDirectory() + "IntegrationTests-\(UUID().uuidString).md"
        defer { try? FileManager.default.removeItem(atPath: path) }
        try IntentBridge.append("first", toFileAt: path)
        try IntentBridge.append("second", toFileAt: path)
        XCTAssertEqual(try String(contentsOfFile: path, encoding: .utf8), "first\nsecond\n")
        XCTAssertThrowsError(try IntentBridge.append("x", toFileAt: NSTemporaryDirectory()))
    }

    func testNewTextRequestComparesByContent() {
        XCTAssertEqual(WindowRequest.newText("a"), .newText("a"))
        XCTAssertNotEqual(WindowRequest.newText("a"), .newText("b"))
    }

    func testSpotlightSummarySkipsFrontMatterAndMarkup() {
        let text = "---\ntitle: Note\n---\n# Heading\n\n- first item\n> quoted   text\n```\ncode\n```\n"
        XCTAssertEqual(SpotlightIndexer.summary(of: text), "Heading first item quoted text code")
        XCTAssertEqual(SpotlightIndexer.summary(of: String(repeating: "word ", count: 100), limit: 9), "word word…")
    }
}
