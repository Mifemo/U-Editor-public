import XCTest
@testable import U_Editor_CLI

final class FormatterServiceTests: XCTestCase {
    func testYAMLStructureIsPreserved() async throws {
        let yaml = "root:\n  child:\n    leaf: 1\n  other: 2\n"
        let result = try await FormatterService().format(content: yaml, language: "yaml")
        XCTAssertEqual(result.formatted, yaml)
        XCTAssertFalse(result.changed)
    }

    func testTwoSpaceSourceScalesToFour() async throws {
        let source = "func f() {\n  if x {\n    y()\n  }\n}\n"
        let result = try await FormatterService().format(content: source, language: "swift")
        XCTAssertEqual(result.formatted, "func f() {\n    if x {\n        y()\n    }\n}\n")
    }

    func testIndentOverrideFromEditorConfig() async throws {
        var service = FormatterService()
        service.indentOverride = 2
        let result = try await service.format(content: "a {\n    b\n}\n", language: "swift")
        XCTAssertEqual(result.formatted, "a {\n  b\n}\n")
    }

    func testMarkdownKeepsLeadingWhitespaceAndHardBreaks() async throws {
        let md = "- item\n    - nested   \nline  \n"
        let result = try await FormatterService().format(content: md, language: "markdown")
        XCTAssertEqual(result.formatted, "- item\n    - nested  \nline  \n")
    }

    func testCRLFAndTrailingWhitespaceNormalized() async throws {
        let result = try await FormatterService().format(content: "a  \r\nb\t\r\n\r\n\r\n", language: "go")
        XCTAssertEqual(result.formatted, "a\nb\n")
    }

    func testJSONSlashesAreNotEscaped() async throws {
        let result = try await FormatterService().format(content: #"{"u":"a/b"}"#, language: "json")
        XCTAssertTrue(result.formatted.contains("a/b"))
    }
}

final class DocumentServiceTests: XCTestCase {
    private func convert(_ markdown: String, to format: String) async throws -> String {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let input = dir.appendingPathComponent("in.md")
        let output = dir.appendingPathComponent("out.txt")
        try markdown.write(to: input, atomically: true, encoding: .utf8)
        _ = try await DocumentService().export(inputPath: input.path, outputPath: output.path, toFormat: format)
        return try String(contentsOf: output, encoding: .utf8)
    }

    func testHTMLIsEscaped() async throws {
        let html = try await convert("# <script>alert(1)</script>\n", to: "html")
        XCTAssertFalse(html.contains("<script>"))
        XCTAssertTrue(html.contains("&lt;script&gt;"))
    }

    func testListsAndInlineFormatting() async throws {
        let html = try await convert("- one\n- **two**\n", to: "html")
        XCTAssertTrue(html.contains("<ul>"))
        XCTAssertTrue(html.contains("<strong>two</strong>"))
        XCTAssertEqual(html.components(separatedBy: "<ul>").count, 2) // one list, not one per item
    }

    func testLaTeXSpecialCharactersAreEscaped() async throws {
        let tex = try await convert("50% of $x_1 & #tags\n", to: "latex")
        XCTAssertTrue(tex.contains("50\\% of \\$x\\_1 \\& \\#tags"))
    }

    func testPDFIsRejected() async {
        do {
            _ = try await convert("x", to: "pdf")
            XCTFail("PDF export must fail")
        } catch {
            XCTAssertTrue(error is CLIError)
        }
    }
}

final class ScaffoldServiceTests: XCTestCase {
    func testPathTraversalNameIsRejected() async {
        do {
            _ = try await ScaffoldService().scaffold(type: "project", name: "../evil", language: "swift", dest: NSTemporaryDirectory())
            XCTFail("expected invalidArgument")
        } catch let error as CLIError {
            guard case .invalidArgument = error else { return XCTFail("wrong error \(error)") }
        } catch {
            XCTFail("wrong error type")
        }
    }
}
