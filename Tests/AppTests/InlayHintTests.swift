import XCTest
@testable import UEditorKit

final class InlayHintTests: XCTestCase {
    func testDecodesStringAndPartLabels() throws {
        let json = """
        [{"position":{"line":2,"character":9},"label":": Int","kind":1},
         {"position":{"line":4,"character":11},"label":[{"value":"from"},{"value":":"}],"paddingRight":true}]
        """
        let hints = try JSONDecoder().decode(InlayHintResponse.self, from: Data(json.utf8)).hints
        XCTAssertEqual(hints, [
            InlayHint(line: 2, character: 9, label: ": Int", paddingLeft: false, paddingRight: false),
            InlayHint(line: 4, character: 11, label: "from:", paddingLeft: false, paddingRight: true),
        ])
        XCTAssertTrue(try JSONDecoder().decode(InlayHintResponse.self, from: Data("null".utf8)).hints.isEmpty)
    }
}

final class InlayHintSummaryTests: XCTestCase {
    func testJoinsHintsPerLineInColumnOrder() {
        let hints = [
            InlayHint(line: 1, character: 20, label: "b:", paddingLeft: false, paddingRight: true),
            InlayHint(line: 1, character: 5, label: ": String ", paddingLeft: false, paddingRight: false),
            InlayHint(line: 3, character: 0, label: "  ", paddingLeft: false, paddingRight: false),
        ]
        XCTAssertEqual(InlayHint.lineSummaries(hints), [1: ": String  b:"])
        let long = InlayHint(line: 0, character: 0, label: String(repeating: "x", count: 50), paddingLeft: false, paddingRight: false)
        XCTAssertEqual(InlayHint.lineSummaries([long], limit: 10)[0], "xxxxxxxxx…")
    }
}
