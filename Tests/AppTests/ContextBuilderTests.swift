import XCTest
@testable import UEditorKit

final class ContextBuilderTests: XCTestCase {
    private let file = URL(fileURLWithPath: "/proj/a.swift")

    func testSelectionWins() {
        let state = EditorContextSnapshot(currentFile: file, selectedText: "let x = 1", projectRoot: URL(fileURLWithPath: "/proj"),
                                          openFiles: [file], currentFileContent: "whole file", currentLanguage: "swift",
                                          selectedLineRange: 3...4)
        guard case .currentSelection(let text, let url, let start, let end) = DefaultContextBuilder().buildContext(for: state) else {
            return XCTFail("selection expected")
        }
        XCTAssertEqual(text, "let x = 1")
        XCTAssertEqual(url, file)
        XCTAssertEqual([start, end], [3, 4])
    }

    func testFileExcerptIsCapped() {
        let long = String(repeating: "x", count: DefaultContextBuilder.maxFilePreviewCharacters + 500)
        let state = EditorContextSnapshot(currentFile: file, selectedText: "   ", projectRoot: nil, openFiles: [],
                                          currentFileContent: long, currentLanguage: "swift", selectedLineRange: nil)
        guard case .currentFile(_, let language, let preview) = DefaultContextBuilder().buildContext(for: state) else {
            return XCTFail("file expected (whitespace selection must not count)")
        }
        XCTAssertEqual(language, "swift")
        XCTAssertEqual(preview.count, DefaultContextBuilder.maxFilePreviewCharacters)
    }

    func testProjectTreeAndNone() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try "x".write(to: dir.appendingPathComponent("main.swift"), atomically: true, encoding: .utf8)

        let project = EditorContextSnapshot(currentFile: nil, selectedText: nil, projectRoot: dir, openFiles: [],
                                            currentFileContent: nil, currentLanguage: nil, selectedLineRange: nil)
        guard case .projectTree(_, _, let listing) = DefaultContextBuilder().buildContext(for: project) else {
            return XCTFail("project tree expected")
        }
        XCTAssertTrue(listing.contains("main.swift"))

        let empty = EditorContextSnapshot(currentFile: nil, selectedText: nil, projectRoot: nil, openFiles: [],
                                          currentFileContent: nil, currentLanguage: nil, selectedLineRange: nil)
        XCTAssertTrue(DefaultContextBuilder().buildContext(for: empty).isEmpty)
        XCTAssertEqual(DefaultContextBuilder().describe(empty), "No context")
    }
}
