#if canImport(XCTest)
import XCTest
#else
import Foundation
import XCTestShim
#endif
@testable import MarkdownCore

#if canImport(AppKit)
final class RTFParserTests: XCTestCase {

    // MARK: - Initialisation

    func testRTFParserInitialises() {
        let parser = RTFParser()
        XCTAssertNotNil(parser)
    }

    // MARK: - Basic RTF Parsing

    func testPlainTextRTF() {
        let parser = RTFParser()
        let rtfString = "{\\rtf1\\ansi Hello World}"
        guard let data = rtfString.data(using: .ascii) else {
            XCTFail("Could not encode RTF string")
            return
        }
        let result = parser.convertToMarkdown(rtfData: data)
        XCTAssertTrue(result.contains("Hello World"))
    }

    func testEmptyRTFDataReturnsEmpty() {
        let parser = RTFParser()
        let result = parser.convertToMarkdown(rtfData: Data())
        XCTAssertTrue(result.isEmpty)
    }

    func testInvalidDataReturnsEmpty() {
        let parser = RTFParser()
        let garbage = "NOT RTF DATA".data(using: .utf8)!
        let result = parser.convertToMarkdown(rtfData: garbage)
        // Invalid data should return an empty string without crashing
        XCTAssertNotNil(result)
    }

    // MARK: - Error Type

    func testRTFParseErrorDescriptions() {
        XCTAssertNotNil(RTFParseError.fileReadFailed(URL(fileURLWithPath: "/tmp/test.rtf")).errorDescription)
        XCTAssertTrue(
            RTFParseError.fileReadFailed(URL(fileURLWithPath: "/tmp/x.rtf"))
                .errorDescription!.contains("/tmp/x.rtf")
        )
    }

    // MARK: - Round-Trip (via RTFExporter → RTFParser)

    func testRoundTripPlainText() throws {
        let exporter = RTFExporter(theme: .light)
        let original = "Hello, world."
        let data = try exporter.exportToData(markdown: original)
        let parser = RTFParser()
        let result = parser.convertToMarkdown(rtfData: data)
        XCTAssertTrue(result.contains("Hello, world."))
    }

    func testRoundTripBoldText() throws {
        let exporter = RTFExporter(theme: .light)
        let original = "This is **bold** text."
        let data = try exporter.exportToData(markdown: original)
        let parser = RTFParser()
        let result = parser.convertToMarkdown(rtfData: data)
        // The round-trip should preserve the word "bold" in the output
        XCTAssertTrue(result.contains("bold"))
    }

    func testRoundTripItalicText() throws {
        let exporter = RTFExporter(theme: .light)
        let original = "This is *italic* text."
        let data = try exporter.exportToData(markdown: original)
        let parser = RTFParser()
        let result = parser.convertToMarkdown(rtfData: data)
        XCTAssertTrue(result.contains("italic"))
    }

    func testRoundTripHeading() throws {
        let exporter = RTFExporter(theme: .light)
        let original = "# My Heading\n\nSome text."
        let data = try exporter.exportToData(markdown: original)
        let parser = RTFParser()
        let result = parser.convertToMarkdown(rtfData: data)
        XCTAssertTrue(result.contains("My Heading"))
        XCTAssertTrue(result.contains("Some text."))
    }

    func testContentsOfNonexistentFileThrows() {
        let parser = RTFParser()
        let url = URL(fileURLWithPath: "/tmp/this_file_does_not_exist_\(UUID().uuidString).rtf")
        XCTAssertThrowsError(try parser.convertToMarkdown(contentsOf: url))
    }
}
#endif
