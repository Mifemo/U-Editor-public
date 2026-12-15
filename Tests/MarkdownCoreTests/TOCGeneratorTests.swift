#if canImport(XCTest)
import XCTest
#else
import Foundation
import XCTestShim
#endif
@testable import MarkdownCore

final class TOCGeneratorTests: XCTestCase {
    func testTOCLinksMatchPreviewAnchors() {
        let headings = ["Größe & Maße", "API: v2.0", "Hello `code` World"]
        let markdown = headings.map { "## \($0)" }.joined(separator: "\n\n")
        let html = MarkdownParser().parse(markdown)
        let toc = TOCGenerator.generateTOC(from: markdown)
        for heading in headings {
            let anchor = TOCGenerator.headingAnchor(heading)
            XCTAssertTrue(html.contains("id=\"\(anchor)\""), "\(anchor) missing in \(html)")
            XCTAssertTrue(toc.contains("(#\(anchor))"), "\(anchor) missing in \(toc)")
        }
        XCTAssertEqual(TOCGenerator.headingAnchor("Größe & Maße"), "größe--maße")
    }

    func testHeadingsInCodeFencesAreSkipped() {
        let markdown = """
        ## Setup
        ```bash
        # install
        brew install foo
        ```
        ~~~
        ## Not a heading
        ~~~
        ## Usage ##
        """
        let headings = TOCGenerator.extractHeadings(from: markdown)
        XCTAssertEqual(headings.map(\.text), ["Setup", "Usage"])
        XCTAssertEqual(headings.map(\.lineNumber), [0, 8])
    }
}
