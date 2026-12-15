import XCTest
@testable import UEditorKit

final class GitGraphTests: XCTestCase {
    func testParsesCommitAndConnectorRows() {
        let s = "\u{1f}"
        let output = """
        * a1b2c3d\(s)Merge branch 'x'\(s)Ann\(s)2 hours ago
        |\\
        | * e4f5a6b\(s)Fix parser\(s)Bob\(s)3 hours ago
        * | 0f0f0f0\(s)Add tests\(s)Ann\(s)4 hours ago
        |/
        """
        let rows = GitGraph.parse(output)
        XCTAssertEqual(rows.count, 5)
        XCTAssertEqual(rows[0].graph, "* ")
        XCTAssertEqual(rows[0].sha, "a1b2c3d")
        XCTAssertEqual(rows[0].summary, "Merge branch 'x'")
        XCTAssertEqual(rows[1].graph, "|\\")
        XCTAssertNil(rows[1].sha)
        XCTAssertEqual(rows[2].graph, "| * ")
        XCTAssertEqual(rows[2].author, "Bob")
        XCTAssertEqual(rows[3].graph, "* | ")
        XCTAssertEqual(rows[3].sha, "0f0f0f0")
    }
}
