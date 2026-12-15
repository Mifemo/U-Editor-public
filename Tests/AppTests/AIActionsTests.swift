import XCTest
@testable import UEditorKit

final class AIActionsTests: XCTestCase {
    func testStripFencesRemovesOneSurroundingFence() {
        XCTAssertEqual(AIActions.stripFences("```swift\nlet a = 1\n```"), "let a = 1")
        XCTAssertEqual(AIActions.stripFences("let a = 1"), "let a = 1")
        XCTAssertEqual(AIActions.stripFences("```\nx\n```\nmore"), "```\nx\n```\nmore")
    }

    func testPromptsContainTheCode() {
        XCTAssertTrue(AIActions.explainPrompt(code: "let x = 1", language: "swift").contains("```swift\nlet x = 1\n```"))
        XCTAssertTrue(AIActions.fixPrompt(code: "x", language: nil, diagnostic: "boom").contains("“boom”"))
    }
}
