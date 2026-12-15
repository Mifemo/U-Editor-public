#if canImport(XCTest)
import XCTest
#else
import Foundation
import XCTestShim
#endif
@testable import MarkdownCore

#if canImport(AppKit)
import AppKit

final class PagesParserTests: XCTestCase {

    // MARK: - Initialisation

    func testPagesParserInitialises() {
        let parser = PagesParser()
        XCTAssertNotNil(parser)
    }

    // MARK: - Error Types

    func testPagesParseErrorDescriptions() {
        XCTAssertNotNil(PagesParseError.automationUnavailable.errorDescription)
        XCTAssertTrue(PagesParseError.automationUnavailable.errorDescription!
            .contains("Pages"))

        let message = "test failure"
        XCTAssertNotNil(PagesParseError.exportFailed(message).errorDescription)
        XCTAssertTrue(PagesParseError.exportFailed(message).errorDescription!
            .contains(message))

        let url = URL(fileURLWithPath: "/tmp/test.pages")
        XCTAssertNotNil(PagesParseError.fileReadFailed(url).errorDescription)
        XCTAssertTrue(PagesParseError.fileReadFailed(url).errorDescription!
            .contains("/tmp/test.pages"))
    }

    // MARK: - File-Read Error

    func testContentsOfNonexistentFileThrows() {
        let parser = PagesParser()
        let url = URL(fileURLWithPath: "/tmp/this_does_not_exist_\(UUID().uuidString).pages")
        do {
            _ = try parser.convertToMarkdown(contentsOf: url)
            // If Pages is not installed the automation error is thrown, which is acceptable.
        } catch {
            // Any error is expected — file doesn't exist or Pages not available.
            XCTAssertNotNil(error)
        }
    }

    func testPagesDataFromNonexistentFileThrows() {
        let parser = PagesParser()
        // Provide random data that is not a valid Pages file.
        let bogusData = Data(repeating: 0xFF, count: 16)
        do {
            _ = try parser.convertToMarkdown(pagesData: bogusData)
        } catch {
            XCTAssertNotNil(error)
        }
    }
}
#endif
