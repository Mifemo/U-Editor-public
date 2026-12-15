import XCTest
@testable import UEditorKit

final class WritingToolsTests: XCTestCase {
    func testFootnotes() {
        let text = "Claim.[^1]\n\n[^1]: Source."
        XCTAssertEqual(Footnotes.nextLabel(in: text), "2")
        let inserted = Footnotes.insertEdit(at: 0, in: "Hello world.")
        XCTAssertEqual(inserted.text, "[^1]Hello world.\n\n[^1]: ")
        XCTAssertEqual(inserted.caret, (inserted.text as NSString).length)
        let second = Footnotes.insertEdit(at: 6, in: inserted.text + "Source.")
        XCTAssertEqual(second.text, "[^1]He[^2]llo world.\n\n[^1]: Source.\n[^2]: ")
        let definition = Footnotes.counterpart(at: 7, in: text)
        XCTAssertEqual(definition.map { (text as NSString).substring(with: $0) }, "[^1]:")
        let reference = Footnotes.counterpart(at: 13, in: text)
        XCTAssertEqual(reference?.location, 6)
    }

    func testWritingGoalAndWordCount() {
        let text = "---\ntitle: X\ngoal: 1,000\n---\n# Heading here\n\nOne two three.\n```\nignored code words\n```\n- item"
        XCTAssertEqual(WritingGoal.goal(in: text), 1000)
        XCTAssertNil(WritingGoal.goal(in: "no front matter"))
        XCTAssertEqual(WritingGoal.wordCount(text), 6)
        XCTAssertTrue(WritingGoal.progressText(words: 350, goal: 1000).hasSuffix("(35 %)"))
    }

    func testStyleCheck() {
        let issues = StyleCheck.issues(in: "It was really quickly done, the the end. At the end of the day `very` fine. Ein sehr gutes Ergebnis.")
        let found = issues.map { "\($0.kind.rawValue):\(($0.message))" }
        XCTAssertTrue(issues.contains { $0.kind == .filler && $0.message.contains("really") })
        XCTAssertTrue(issues.contains { $0.kind == .adverb && $0.message.contains("quickly") })
        XCTAssertTrue(issues.contains { $0.kind == .repetition && $0.message.contains("the") }, "\(found)")
        XCTAssertTrue(issues.contains { $0.kind == .cliche })
        XCTAssertTrue(issues.contains { $0.message.contains("sehr") })
        XCTAssertFalse(issues.contains { $0.message.contains("very") }) // inside code
        XCTAssertFalse(StyleCheck.issues(in: "The family reply was only friendly.").contains { $0.kind == .adverb })
    }

    func testTemplatesAndDailyNotes() {
        let date = Date(timeIntervalSince1970: 1_760_000_000) // 2025-10-09 08:53 UTC
        let utc = TimeZone(identifier: "UTC")!
        let expanded = NoteTemplates.expand("# {{title}} {{date}} {{time}} {{date:yyyy}}", title: "Plan", date: date,
                                            locale: Locale(identifier: "en_US_POSIX"), timeZone: utc)
        XCTAssertEqual(expanded, "# Plan 2025-10-09 08:53 2025")
        XCTAssertEqual(NoteTemplates.dailyNotePath(folder: "/notes/Daily", date: date, timeZone: utc), "/notes/Daily/2025-10-09.md")
    }

    func testFocusRanges() {
        let text = "First one. Second here! Third?\n\nNext paragraph."
        let ns = text as NSString
        XCTAssertEqual(ns.substring(with: FocusRanges.sentence(at: 13, in: text)), "Second here!")
        XCTAssertEqual(ns.substring(with: FocusRanges.sentence(at: 2, in: text)), "First one.")
        XCTAssertEqual(ns.substring(with: FocusRanges.paragraph(at: 40, in: text)), "Next paragraph.")
        XCTAssertEqual(ns.substring(with: FocusRanges.paragraph(at: 3, in: text)), "First one. Second here! Third?\n")
    }
}

final class StyleCheckDiagnosticsTests: XCTestCase {
    func testDiagnosticsUseLineAndColumn() {
        let diagnostics = StyleCheck.diagnostics(in: "Fine.\nIt is really good.")
        XCTAssertEqual(diagnostics.count, 1)
        XCTAssertEqual(diagnostics[0].range.start.line, 1)
        XCTAssertEqual(diagnostics[0].range.start.character, 6)
        XCTAssertEqual(diagnostics[0].range.end.character, 12)
        XCTAssertEqual(diagnostics[0].severity, .information)
    }
}
