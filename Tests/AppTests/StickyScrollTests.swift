import XCTest
@testable import UEditorKit

final class StickyScrollTests: XCTestCase {
    func testCodeScopes() {
        let lines = [
            "struct Model {",          // 0
            "    var name = \"\"",      // 1
            "",                         // 2
            "    func load() {",        // 3
            "        if ready {",       // 4
            "            run()",        // 5
            "            stop()",       // 6
            "        }",                // 7
            "    }",                    // 8
            "}",                        // 9
        ]
        XCTAssertEqual(StickyScroll.headerLines(in: lines, firstVisible: 6, isMarkdown: false), [0, 3, 4])
        XCTAssertEqual(StickyScroll.headerLines(in: lines, firstVisible: 2, isMarkdown: false), [0])
        XCTAssertEqual(StickyScroll.headerLines(in: lines, firstVisible: 6, isMarkdown: false, limit: 2), [3, 4])
        XCTAssertEqual(StickyScroll.headerLines(in: lines, firstVisible: 0, isMarkdown: false), [])
    }

    func testMarkdownHeadings() {
        let lines = ["# Title", "intro", "## Part", "text", "### Detail", "more", "## Next", "end"]
        XCTAssertEqual(StickyScroll.headerLines(in: lines, firstVisible: 5, isMarkdown: true), [0, 2, 4])
        XCTAssertEqual(StickyScroll.headerLines(in: lines, firstVisible: 7, isMarkdown: true), [0, 6])
        XCTAssertNil(StickyScroll.headingLevel("#tag"))
    }
}
