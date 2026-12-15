import XCTest
@testable import UEditorKit

final class WikiLinkPreviewTests: XCTestCase {
    func testTransformsLinksButNotEmbedsOrCode() {
        let text = "See [[Project Plan]] and [[Ideas#Later On|later]]. ![[pic.png]] `[[code]]`"
        XCTAssertEqual(WikiLinkPreview.transform(text),
                       "See [Project Plan](ueditor-note:Project%20Plan) and [later](ueditor-note:Ideas#Later%20On). ![[pic.png]] `[[code]]`")
    }

    func testParseRoundTrips() throws {
        let link = NoteLinks.WikiLink(range: NSRange(location: 0, length: 0), target: "Plan (v2)", heading: "Next Steps", alias: nil)
        let url = try XCTUnwrap(URL(string: WikiLinkPreview.url(for: link)))
        let parsed = try XCTUnwrap(WikiLinkPreview.parse(url))
        XCTAssertEqual(parsed.target, "Plan (v2)")
        XCTAssertEqual(parsed.heading, "Next Steps")
        XCTAssertNil(WikiLinkPreview.parse(URL(string: "https://example.com")!))
    }
}
