#if canImport(XCTest)
import XCTest
#else
import Foundation
import XCTestShim
#endif
@testable import MarkdownCore

#if canImport(AppKit)
import AppKit

final class DocxParserTests: XCTestCase {

    // MARK: - Initialisation

    func testDocxParserInitialises() {
        let parser = DocxParser()
        XCTAssertNotNil(parser)
    }

    // MARK: - Basic Parsing

    func testEmptyDataReturnsEmpty() {
        let parser = DocxParser()
        let result = parser.convertToMarkdown(docxData: Data())
        XCTAssertTrue(result.isEmpty)
    }

    func testInvalidDataReturnsEmpty() {
        let parser = DocxParser()
        let garbage = "NOT DOCX DATA".data(using: .utf8)!
        let result = parser.convertToMarkdown(docxData: garbage)
        XCTAssertNotNil(result)
        // Invalid data should return an empty string without crashing.
        XCTAssertTrue(result.isEmpty)
    }

    func testContentsOfNonexistentFileThrows() {
        let parser = DocxParser()
        let url = URL(fileURLWithPath: "/tmp/this_does_not_exist_\(UUID().uuidString).docx")
        XCTAssertThrowsError(try parser.convertToMarkdown(contentsOf: url))
    }

    // MARK: - Error Type

    func testDocxParseErrorDescription() {
        let url = URL(fileURLWithPath: "/tmp/test.docx")
        XCTAssertNotNil(DocxParseError.fileReadFailed(url).errorDescription)
        XCTAssertTrue(DocxParseError.fileReadFailed(url).errorDescription!.contains("/tmp/test.docx"))
    }

    // MARK: - Round-Trip (via RTFExporter → DocxParser)
    //
    // We convert Markdown to RTF, then use NSAttributedString to load that RTF
    // and export it to DOCX so we can test DocxParser end-to-end.

    func testRoundTripPlainText() throws {
        let exporter = RTFExporter(theme: .light)
        let original = "Hello, world."
        let rtfData = try exporter.exportToData(markdown: original)
        // Convert RTF → NSAttributedString → DOCX data
        let docxData = try rtfToDocxData(rtfData: rtfData)
        let parser = DocxParser()
        let result = parser.convertToMarkdown(docxData: docxData)
        XCTAssertTrue(result.contains("Hello, world."))
    }

    func testRoundTripBoldText() throws {
        let exporter = RTFExporter(theme: .light)
        let original = "This is **bold** text."
        let rtfData = try exporter.exportToData(markdown: original)
        let docxData = try rtfToDocxData(rtfData: rtfData)
        let parser = DocxParser()
        let result = parser.convertToMarkdown(docxData: docxData)
        XCTAssertTrue(result.contains("bold"))
    }

    func testRoundTripHeading() throws {
        let exporter = RTFExporter(theme: .light)
        let original = "# My Heading\n\nSome text."
        let rtfData = try exporter.exportToData(markdown: original)
        let docxData = try rtfToDocxData(rtfData: rtfData)
        let parser = DocxParser()
        let result = parser.convertToMarkdown(docxData: docxData)
        XCTAssertTrue(result.contains("My Heading"))
        XCTAssertTrue(result.contains("Some text."))
    }

    // MARK: - Helpers

    /// Convert RTF data to Office Open XML (DOCX) data via NSAttributedString.
    private func rtfToDocxData(rtfData: Data) throws -> Data {
        let attributed = try NSAttributedString(
            data: rtfData,
            options: [.documentType: NSAttributedString.DocumentType.rtf,
                      .characterEncoding: String.Encoding.utf8.rawValue as NSNumber],
            documentAttributes: nil
        )
        return try attributed.data(
            from: NSRange(location: 0, length: attributed.length),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.officeOpenXML]
        )
    }
}
#endif
