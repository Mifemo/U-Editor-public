import XCTest
@testable import UEditorKit

final class PasteImageTests: XCTestCase {
    func testImageNamesSkipExistingFiles() {
        XCTAssertEqual(SyntaxTextView.pastedImageName(existing: []), "image-1.png")
        XCTAssertEqual(SyntaxTextView.pastedImageName(existing: ["image-1.png", "Image-2.PNG", "x.png"]), "image-3.png")
    }

    func testImageMarkupPerFormat() {
        XCTAssertEqual(SyntaxTextView.ImageMarkup(languageId: "markdown")?.reference(to: "assets/a.png"), "![](assets/a.png)")
        XCTAssertEqual(SyntaxTextView.ImageMarkup(languageId: "tex")?.reference(to: "assets/a.png"),
                       "\\includegraphics[width=\\linewidth]{assets/a.png}")
        XCTAssertEqual(SyntaxTextView.ImageMarkup(languageId: "html")?.reference(to: "a.png"), "<img src=\"a.png\" alt=\"\">")
        XCTAssertNil(SyntaxTextView.ImageMarkup(languageId: "swift"))
    }
}

final class BracketMatchingTests: XCTestCase {
    private func match(_ text: String, _ caret: Int) -> [Int]? {
        SyntaxTextView.matchingBracket(in: text as NSString, caret: caret).map { [$0.0, $0.1] }
    }

    func testMatchesAroundCaret() {
        XCTAssertEqual(match("f(a[1])", 2), [1, 6])     // after "("
        XCTAssertEqual(match("f(a[1])", 7), [6, 1])     // after ")"
        XCTAssertEqual(match("f(a[1])", 3), [3, 5])     // before "["
        XCTAssertEqual(match("{ { } }", 0), [0, 6])
    }

    func testNoMatch() {
        XCTAssertNil(match("abc", 1))
        XCTAssertNil(match("(abc", 1))
        XCTAssertNil(match("", 0))
    }
}

final class SnippetStopTests: XCTestCase {
    private func shift(_ stops: [NSRange], _ edit: NSRange, _ length: Int) -> [NSRange] {
        SyntaxTextView.shiftedSnippetStops(stops, edit: edit, replacementLength: length)
    }

    func testStopsAfterAnEditMove() {
        // Typing 3 characters over a 5-character field before the stop at 20.
        XCTAssertEqual(shift([NSRange(location: 20, length: 4)], NSRange(location: 10, length: 5), 3),
                       [NSRange(location: 18, length: 4)])
    }

    func testStopsBeforeAnEditStay() {
        XCTAssertEqual(shift([NSRange(location: 2, length: 3)], NSRange(location: 10, length: 0), 1),
                       [NSRange(location: 2, length: 3)])
    }

    func testEditInsideAStopResizesIt() {
        XCTAssertEqual(shift([NSRange(location: 10, length: 4)], NSRange(location: 11, length: 2), 5),
                       [NSRange(location: 10, length: 7)])
    }

    func testOverwrittenStopIsDropped() {
        XCTAssertEqual(shift([NSRange(location: 10, length: 4)], NSRange(location: 8, length: 10), 0), [])
    }

    func testInsertionAtAnEmptyFinalStopPushesIt() {
        XCTAssertEqual(shift([NSRange(location: 30, length: 0)], NSRange(location: 30, length: 0), 2),
                       [NSRange(location: 32, length: 0)])
    }
}

final class FoldingEngineTests: XCTestCase {
    private func hidden(_ text: String, _ ranges: [NSRange]) -> [String] {
        ranges.map { (text as NSString).substring(with: $0) }
    }

    func testMarkdownSectionsEndAtSameOrHigherLevel() {
        let text = "# A\nintro\n## A1\nx\n# B\ny\n"
        let folds = FoldingEngine.sectionFolds(in: text, languageId: "markdown")
        XCTAssertEqual(hidden(text, folds), ["\nintro\n## A1\nx", "\nx", "\ny"])
    }

    func testHeadingsInsideCodeFencesAreIgnored() {
        let text = "# A\n```\n# not a heading\n```\n"
        XCTAssertEqual(FoldingEngine.headingLines(in: text, languageId: "md").count, 1)
    }

    func testCodeBlockFoldsDeeperIndentedLines() {
        let text = "func f() {\n    a()\n\n    b()\n}\nlet x = 1\n"
        let fold = FoldingEngine.fold(atLine: 0, in: text, languageId: "swift")
        XCTAssertEqual(fold.map { (text as NSString).substring(with: $0) }, "\n    a()\n\n    b()")
        XCTAssertNil(FoldingEngine.fold(atLine: 5, in: text, languageId: "swift"))
    }

    func testLaTeXSectionAtLine() {
        let text = "\\section{One}\nText\n\\subsection{Two}\nMore\n\\section{Three}\n"
        let fold = FoldingEngine.fold(atLine: 1, in: text, languageId: "latex")
        XCTAssertEqual(fold.map { (text as NSString).substring(with: $0) }, "\nText\n\\subsection{Two}\nMore")
    }

    func testFoldsShiftAndOpenWithEdits() {
        let folds = [NSRange(location: 10, length: 5)]
        XCTAssertEqual(SyntaxTextView.shiftedFolds(folds, edit: NSRange(location: 2, length: 0), replacementLength: 3),
                       [NSRange(location: 13, length: 5)])
        XCTAssertEqual(SyntaxTextView.shiftedFolds(folds, edit: NSRange(location: 20, length: 1), replacementLength: 0), folds)
        XCTAssertEqual(SyntaxTextView.shiftedFolds(folds, edit: NSRange(location: 12, length: 1), replacementLength: 0), [])
    }
}

final class CommandPaletteTests: XCTestCase {
    func testFuzzyScore() {
        XCTAssertNotNil(CommandPaletteView.fuzzyScore("fip", in: "Edit: Find in Project"))
        XCTAssertNil(CommandPaletteView.fuzzyScore("xyz", in: "Edit: Find in Project"))
        // Word starts and consecutive letters rank higher.
        let wordStart = CommandPaletteView.fuzzyScore("sav", in: "File: Save")
        let scattered = CommandPaletteView.fuzzyScore("sav", in: "View: Show as Pages View")
        XCTAssertGreaterThan(wordStart ?? 0, scattered ?? 0)
    }
}

final class ExternalFormatterTests: XCTestCase {
    func testToolsPerLanguage() {
        XCTAssertEqual(ExternalFormatter.tool(forLanguage: "swift")?.candidates.first?.name, "swift-format")
        XCTAssertEqual(ExternalFormatter.tool(forLanguage: "TS")?.candidates.first?.name, "prettier")
        XCTAssertNil(ExternalFormatter.tool(forLanguage: "plaintext"))
        XCTAssertNil(ExternalFormatter.tool(forLanguage: nil))
    }

    func testRunPipesTextThrough() async throws {
        let big = String(repeating: "line äöü\n", count: 20_000)
        let output = try await ExternalFormatter.run("/bin/cat", arguments: [], input: big, directory: nil, tool: "cat")
        XCTAssertEqual(output, big)
    }

    func testFailureIsReported() async {
        do {
            _ = try await ExternalFormatter.run("/usr/bin/false", arguments: [], input: "x", directory: nil, tool: "false")
            XCTFail("expected an error")
        } catch {
            XCTAssertTrue(error.localizedDescription.hasPrefix("false failed"))
        }
    }
}

final class OllamaClientTests: XCTestCase {
    func testProgressLines() {
        let line = #"{"status":"pulling 8eeb52dfb3bb","digest":"sha256:8eeb","total":2000,"completed":500}"#
        let parsed = OllamaClient.parseProgressLine(line)
        XCTAssertEqual(parsed?.progress.status, "pulling 8eeb52dfb3bb")
        XCTAssertEqual(parsed?.progress.fraction, 0.25)
        XCTAssertNil(parsed?.error)
        XCTAssertEqual(OllamaClient.parseProgressLine(#"{"error":"pull model manifest: file does not exist"}"#)?.error,
                       "pull model manifest: file does not exist")
        XCTAssertNil(OllamaClient.parseProgressLine("not json"))
        XCTAssertNil(OllamaClient.parseProgressLine(#"{"status":"success"}"#)?.progress.fraction)
    }
}
