#if canImport(XCTest)
import XCTest
#else
import Foundation
import XCTestShim
#endif
@testable import MarkdownCore

#if canImport(AppKit)
final class WordExporterTests: XCTestCase {

    func testWordExporterInitializesWithDefaultTheme() {
        let exporter = WordExporter()
        XCTAssertNotNil(exporter)
    }

    func testWordExporterInitializesWithLightTheme() {
        let exporter = WordExporter(theme: .light)
        XCTAssertNotNil(exporter)
    }

    func testWordExporterInitializesWithDarkTheme() {
        let exporter = WordExporter(theme: .dark)
        XCTAssertNotNil(exporter)
    }

    func testWordExportErrorDescriptions() {
        XCTAssertNotNil(WordExportError.automationUnavailable.errorDescription)
        XCTAssertNotNil(WordExportError.encodingFailed.errorDescription)
        XCTAssertNotNil(WordExportError.exportFailed("test reason").errorDescription)
        XCTAssertTrue(WordExportError.exportFailed("test reason").errorDescription?.contains("test reason") == true)
    }

    func testWordExportProducesFile() throws {
        let exporter = WordExporter(theme: .light)
        let outputURL = FileManager.default.temporaryDirectory.appendingPathComponent("test_\(UUID().uuidString).docx")
        defer { try? FileManager.default.removeItem(at: outputURL) }

        try exporter.export(markdown: "# Hello\n\nWorld", to: outputURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: outputURL.path))
    }
}
#endif
