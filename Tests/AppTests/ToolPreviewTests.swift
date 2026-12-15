import XCTest
@testable import UEditorKit

final class ToolPreviewTests: XCTestCase {
    func testHandlesDiagramMarkupAndLogExtensions() {
        XCTAssertTrue(ToolPreview.handles("puml"))
        XCTAssertTrue(ToolPreview.handles("DOT"))
        XCTAssertTrue(ToolPreview.handles("log"))
        XCTAssertFalse(ToolPreview.handles("swift"))
    }

    func testSVGIsEmbedded() {
        let html = ToolPreview.html(ext: "svg", text: "<svg xmlns=\"http://www.w3.org/2000/svg\"><circle r=\"5\"/></svg>", isDark: false)
        XCTAssertTrue(html?.contains("<circle") == true)
        XCTAssertTrue(html?.contains("Content-Security-Policy") == true)
    }

    func testLogTableEscapesAndColoursLevels() {
        let table = ToolPreview.logTable("2024-01-01 10:00:00 ERROR boom <b>\nplain")
        XCTAssertTrue(table.contains("lvl-error"))
        XCTAssertTrue(table.contains("&lt;b&gt;"))
    }

    func testUnknownExtensionIsNil() {
        XCTAssertNil(ToolPreview.html(ext: "swift", text: "x", isDark: false))
    }
}
