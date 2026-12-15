import XCTest
@testable import UEditorKit

/// Pure text-editing commands: formatting toggles, list continuation / renumbering, smart typography and
/// line operations.
final class TextEditingTests: XCTestCase {

    // MARK: Helpers

    private func apply(_ edit: TextEditing.Edit?, to text: String) -> String? {
        guard let edit = edit else { return nil }
        return (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
    }

    private func range(_ location: Int, _ length: Int = 0) -> NSRange {
        return NSRange(location: location, length: length)
    }

    private func toggle(_ style: TextEditing.FormattingStyle, _ text: String, _ selection: NSRange,
                        _ kind: TextEditing.DocumentKind = .markdown) -> (text: String?, selection: NSRange?) {
        let edit = TextEditing.toggle(style, in: text, selection: selection, kind: kind)
        return (apply(edit, to: text), edit?.selection)
    }

    // MARK: Document kind

    func testDocumentKindFromLanguageId() {
        XCTAssertEqual(TextEditing.DocumentKind.from(languageId: "Markdown"), .markdown)
        XCTAssertEqual(TextEditing.DocumentKind.from(languageId: "tex"), .latex)
        XCTAssertEqual(TextEditing.DocumentKind.from(languageId: "HTML"), .html)
        XCTAssertEqual(TextEditing.DocumentKind.from(languageId: "swift"), .other)
        XCTAssertEqual(TextEditing.DocumentKind.from(languageId: nil), .other)
        XCTAssertNil(TextEditing.toggle(.bold, in: "x", selection: range(0, 1), kind: .other))
    }

    // MARK: Inline toggles (Markdown)

    func testBoldWrapsSelection() {
        let result = toggle(.bold, "hello world", range(6, 5))
        XCTAssertEqual(result.text, "hello **world**")
        XCTAssertEqual(result.selection, range(8, 5))
    }

    func testBoldUnwrapsWhenMarkersSurroundSelection() {
        let result = toggle(.bold, "hello **world**", range(8, 5))
        XCTAssertEqual(result.text, "hello world")
        XCTAssertEqual(result.selection, range(6, 5))
    }

    func testBoldUnwrapsWhenSelectionIncludesMarkers() {
        let result = toggle(.bold, "a **b** c", range(2, 5))
        XCTAssertEqual(result.text, "a b c")
        XCTAssertEqual(result.selection, range(2, 1))
    }

    func testEmptyCaretWrapsAndUnwrapsWord() {
        let wrapped = toggle(.bold, "say hello now", range(6))
        XCTAssertEqual(wrapped.text, "say **hello** now")
        XCTAssertEqual(wrapped.selection, range(8))

        let unwrapped = toggle(.bold, "say **hello** now", range(8))
        XCTAssertEqual(unwrapped.text, "say hello now")
        XCTAssertEqual(unwrapped.selection, range(6))
    }

    func testEmptyCaretWithoutWordInsertsPairThenRemovesIt() {
        let inserted = toggle(.bold, "a ", range(2))
        XCTAssertEqual(inserted.text, "a ****")
        XCTAssertEqual(inserted.selection, range(4))

        let removed = toggle(.bold, "a ****", range(4))
        XCTAssertEqual(removed.text, "a ")
        XCTAssertEqual(removed.selection, range(2))
    }

    func testItalicOnBoldAddsEmphasisAndItalicUnwraps() {
        let added = toggle(.italic, "**bold**", range(2, 4))
        XCTAssertEqual(added.text, "***bold***")
        XCTAssertEqual(added.selection, range(3, 4))

        let removed = toggle(.italic, "*it*", range(1, 2))
        XCTAssertEqual(removed.text, "it")
        XCTAssertEqual(removed.selection, range(0, 2))
    }

    func testOtherInlineMarkdownStyles() {
        XCTAssertEqual(toggle(.strikethrough, "x", range(0, 1)).text, "~~x~~")
        XCTAssertEqual(toggle(.code, "x", range(0, 1)).text, "`x`")
        XCTAssertEqual(toggle(.underline, "x", range(0, 1)).text, "<u>x</u>")
        XCTAssertEqual(toggle(.highlight, "x", range(0, 1)).text, "==x==")
        XCTAssertEqual(toggle(.math, "x", range(0, 1)).text, "$x$")
    }

    // MARK: Links

    func testMarkdownLinkWrapsSelectionAndSelectsURL() {
        let result = toggle(.link, "see docs here", range(4, 4))
        XCTAssertEqual(result.text, "see [docs](url) here")
        XCTAssertEqual(result.selection, range(11, 3))
    }

    func testMarkdownLinkUnwrapsLabel() {
        let result = toggle(.link, "see [docs](http://x) here", range(5, 4))
        XCTAssertEqual(result.text, "see docs here")
        XCTAssertEqual(result.selection, range(4, 4))
    }

    func testMarkdownLinkPlaceholderOnEmptyDocument() {
        let result = toggle(.link, "", range(0))
        XCTAssertEqual(result.text, "[text](url)")
        XCTAssertEqual(result.selection, range(1, 4))
    }

    // MARK: Line styles (Markdown)

    func testHeadingAddsReplacesAndRemovesLevel() {
        let h2 = toggle(.heading(2), "Title", range(2))
        XCTAssertEqual(h2.text, "## Title")
        XCTAssertEqual(h2.selection, range(5))

        let h3 = toggle(.heading(3), "## Title", range(5))
        XCTAssertEqual(h3.text, "### Title")
        XCTAssertEqual(h3.selection, range(6))

        let off = toggle(.heading(3), "### Title", range(6))
        XCTAssertEqual(off.text, "Title")
        XCTAssertEqual(off.selection, range(2))
    }

    func testHeadingOnSeveralLinesSkipsBlankLines() {
        let result = toggle(.heading(1), "A\n\nB", range(0, 4))
        XCTAssertEqual(result.text, "# A\n\n# B")
        XCTAssertEqual(result.selection, range(0, 8))
    }

    func testQuoteToggle() {
        let on = toggle(.quote, "line", range(0))
        XCTAssertEqual(on.text, "> line")
        XCTAssertEqual(on.selection, range(2))

        let off = toggle(.quote, "> line", range(2))
        XCTAssertEqual(off.text, "line")
        XCTAssertEqual(off.selection, range(0))
    }

    func testBulletListToggleOnSeveralLines() {
        XCTAssertEqual(toggle(.bulletList, "a\nb", range(0, 3)).text, "- a\n- b")
        XCTAssertEqual(toggle(.bulletList, "- a\n- b", range(0, 7)).text, "a\nb")
    }

    func testNumberedListToggleNumbersLinesAndConvertsBullets() {
        XCTAssertEqual(toggle(.numberedList, "x\ny", range(0, 3)).text, "1. x\n2. y")
        XCTAssertEqual(toggle(.numberedList, "- x\n- y", range(0, 7)).text, "1. x\n2. y")
    }

    func testTaskListToggle() {
        let result = toggle(.taskList, "todo", range(0))
        XCTAssertEqual(result.text, "- [ ] todo")
        XCTAssertEqual(result.selection, range(6))
    }

    func testMarkdownCodeBlockWrapAndUnwrap() {
        let wrapped = toggle(.codeBlock, "let x = 1", range(0))
        XCTAssertEqual(wrapped.text, "```\nlet x = 1\n```")
        XCTAssertEqual(wrapped.selection, range(3))

        let unwrapped = toggle(.codeBlock, "```\nlet x = 1\n```", range(5))
        XCTAssertEqual(unwrapped.text, "let x = 1")
        XCTAssertEqual(unwrapped.selection, range(0, 9))
    }

    // MARK: LaTeX

    func testLaTeXBoldWrapAndUnwrap() {
        let wrapped = toggle(.bold, "make it bold", range(8, 4), .latex)
        XCTAssertEqual(wrapped.text, "make it \\textbf{bold}")
        XCTAssertEqual(wrapped.selection, range(16, 4))

        let unwrapped = toggle(.bold, "make it \\textbf{bold}", range(16, 4), .latex)
        XCTAssertEqual(unwrapped.text, "make it bold")
        XCTAssertEqual(unwrapped.selection, range(8, 4))
    }

    func testLaTeXHeadingLevels() {
        let sub = toggle(.heading(2), "Intro", range(0), .latex)
        XCTAssertEqual(sub.text, "\\subsection{Intro}")
        XCTAssertEqual(sub.selection, range(12))

        let section = toggle(.heading(1), "\\subsection{Intro}", range(14), .latex)
        XCTAssertEqual(section.text, "\\section{Intro}")
        XCTAssertEqual(section.selection, range(11))

        XCTAssertEqual(toggle(.heading(1), "\\section{Intro}", range(11), .latex).text, "Intro")
    }

    func testLaTeXItemizeWrapAndUnwrapFromInside() {
        let wrapped = toggle(.bulletList, "a\nb", range(0, 3), .latex)
        XCTAssertEqual(wrapped.text, "\\begin{itemize}\n\\item a\n\\item b\n\\end{itemize}")
        XCTAssertEqual(wrapped.selection, range(16, 15))

        let unwrapped = toggle(.bulletList, "\\begin{itemize}\n\\item a\n\\item b\n\\end{itemize}", range(17), .latex)
        XCTAssertEqual(unwrapped.text, "a\nb")
    }

    func testLaTeXQuoteAndLinkOnEmptyDocument() {
        let quote = toggle(.quote, "", range(0), .latex)
        XCTAssertEqual(quote.text, "\\begin{quote}\n\n\\end{quote}")
        XCTAssertEqual(quote.selection, range(14))

        let link = toggle(.link, "", range(0), .latex)
        XCTAssertEqual(link.text, "\\href{url}{text}")
        XCTAssertEqual(link.selection, range(11, 4))
    }

    // MARK: HTML

    func testHTMLInlineAndHeading() {
        let bold = toggle(.bold, "x", range(0, 1), .html)
        XCTAssertEqual(bold.text, "<strong>x</strong>")
        XCTAssertEqual(bold.selection, range(8, 1))

        let heading = toggle(.heading(1), "Title", range(0), .html)
        XCTAssertEqual(heading.text, "<h1>Title</h1>")
        XCTAssertEqual(heading.selection, range(4))
        XCTAssertEqual(toggle(.heading(1), "<h1>Title</h1>", range(4), .html).text, "Title")
    }

    func testHTMLLinkWrapAndUnwrap() {
        let wrapped = toggle(.link, "home", range(0, 4), .html)
        XCTAssertEqual(wrapped.text, "<a href=\"url\">home</a>")
        XCTAssertEqual(wrapped.selection, range(9, 3))

        let unwrapped = toggle(.link, "<a href=\"https://x\">home</a>", range(20, 4), .html)
        XCTAssertEqual(unwrapped.text, "home")
        XCTAssertEqual(unwrapped.selection, range(0, 4))
    }

    func testHTMLBulletListWrapsLine() {
        let result = toggle(.bulletList, "a", range(0), .html)
        XCTAssertEqual(result.text, "<ul>\n<li>a</li>\n</ul>")
        XCTAssertEqual(result.selection, range(9))
    }

    // MARK: List continuation

    func testContinueBulletList() {
        let edit = TextEditing.continueList(in: "- item", caret: 6)
        XCTAssertEqual(edit, TextEditing.Edit(range: range(6), replacement: "\n- ", selection: range(9)))
    }

    func testContinueOrderedListIncrementsNumber() {
        let edit = TextEditing.continueList(in: "1. one", caret: 6)
        XCTAssertEqual(apply(edit, to: "1. one"), "1. one\n2. ")
        XCTAssertEqual(edit?.selection, range(10))
    }

    func testContinueTaskListStartsUnchecked() {
        let edit = TextEditing.continueList(in: "- [x] done", caret: 10)
        XCTAssertEqual(apply(edit, to: "- [x] done"), "- [x] done\n- [ ] ")
        XCTAssertEqual(edit?.selection, range(17))
    }

    func testContinueQuoteAndQuotedList() {
        let quote = TextEditing.continueList(in: "> quoted", caret: 8)
        XCTAssertEqual(apply(quote, to: "> quoted"), "> quoted\n> ")
        XCTAssertEqual(quote?.selection, range(11))

        let quotedList = TextEditing.continueList(in: "> - a", caret: 5)
        XCTAssertEqual(apply(quotedList, to: "> - a"), "> - a\n> - ")
        XCTAssertEqual(quotedList?.selection, range(10))
    }

    func testContinueLaTeXItem() {
        let text = "  \\item First"
        let edit = TextEditing.continueList(in: text, caret: 13)
        XCTAssertEqual(apply(edit, to: text), "  \\item First\n  \\item ")
        XCTAssertEqual(edit?.selection, range(22))
    }

    func testReturnOnEmptyItemEndsList() {
        let edit = TextEditing.continueList(in: "- a\n- ", caret: 6)
        XCTAssertEqual(apply(edit, to: "- a\n- "), "- a\n")
        XCTAssertEqual(edit?.selection, range(4))
    }

    func testContinueListReturnsNilOutsideItems() {
        XCTAssertNil(TextEditing.continueList(in: "plain", caret: 5))
        XCTAssertNil(TextEditing.continueList(in: "- a", caret: 1))
        XCTAssertNil(TextEditing.continueList(in: "", caret: 0))
    }

    // MARK: Renumbering

    func testRenumberOrderedList() {
        let text = "1. a\n5. b\n9. c"
        let edit = TextEditing.renumberOrderedList(in: text, around: 0)
        XCTAssertEqual(apply(edit, to: text), "1. a\n2. b\n3. c")
        XCTAssertEqual(edit?.selection, range(0))
    }

    func testRenumberKeepsStartSkipsNestedAndStopsAtBlankLine() {
        let text = "intro\n3. a\n   - sub\n7. b\n\n9. other"
        let edit = TextEditing.renumberOrderedList(in: text, around: 23)
        XCTAssertEqual(apply(edit, to: text), "intro\n3. a\n   - sub\n4. b\n\n9. other")
        XCTAssertEqual(edit?.selection, range(23))
    }

    func testRenumberShiftsCaretWhenNumberGrows() {
        let edit = TextEditing.renumberOrderedList(in: "9. a\n9. b", around: 9)
        XCTAssertEqual(apply(edit, to: "9. a\n9. b"), "9. a\n10. b")
        XCTAssertEqual(edit?.selection, range(10))
        XCTAssertNil(TextEditing.renumberOrderedList(in: "1. a\n2. b", around: 0))
    }

    // MARK: Smart typography

    func testSmartDoubleQuotes() {
        let opening = TextEditing.smartTypography(for: "\"", in: "", at: 0)
        XCTAssertEqual(apply(opening, to: ""), "\u{201C}")
        XCTAssertEqual(opening?.selection, range(1))

        let text = "Say \u{201C}hi"
        let closing = TextEditing.smartTypography(for: "\"", in: text, at: 7)
        XCTAssertEqual(apply(closing, to: text), "Say \u{201C}hi\u{201D}")
    }

    func testSmartSingleQuotesAndApostrophe() {
        XCTAssertEqual(apply(TextEditing.smartTypography(for: "'", in: "don", at: 3), to: "don"), "don\u{2019}")
        XCTAssertEqual(apply(TextEditing.smartTypography(for: "'", in: "say ", at: 4), to: "say "), "say \u{2018}")
    }

    func testSmartDashes() {
        let en = TextEditing.smartTypography(for: "-", in: "a-", at: 2)
        XCTAssertEqual(apply(en, to: "a-"), "a\u{2013}")
        XCTAssertEqual(en?.selection, range(2))

        let em = TextEditing.smartTypography(for: "-", in: "a\u{2013}", at: 2)
        XCTAssertEqual(apply(em, to: "a\u{2013}"), "a\u{2014}")

        // "--" at the start of a line (rules, front matter) and table rows stay untouched.
        XCTAssertNil(TextEditing.smartTypography(for: "-", in: "-", at: 1))
        XCTAssertNil(TextEditing.smartTypography(for: "-", in: "| a -", at: 5))
        XCTAssertNil(TextEditing.smartTypography(for: "x", in: "a", at: 1))
    }

    func testSmartEllipsis() {
        let edit = TextEditing.smartTypography(for: ".", in: "wait..", at: 6)
        XCTAssertEqual(apply(edit, to: "wait.."), "wait\u{2026}")
        XCTAssertEqual(edit?.selection, range(5))
    }

    func testNoSmartTypographyInsideCode() {
        XCTAssertNil(TextEditing.smartTypography(for: "\"", in: "use `a", at: 6))
        XCTAssertNil(TextEditing.smartTypography(for: "'", in: "```\nx", at: 5))
        XCTAssertNotNil(TextEditing.smartTypography(for: "'", in: "```\nx\n```\ny", at: 11))
    }

    // MARK: Line operations

    func testJoinLinesCollapsesLeadingWhitespace() {
        let text = "foo\n    bar\nbaz"
        let edit = TextEditing.joinLines(in: text, selection: range(1))
        XCTAssertEqual(apply(edit, to: text), "foo bar\nbaz")
        XCTAssertEqual(edit?.selection, range(3))
        XCTAssertNil(TextEditing.joinLines(in: "a\nb", selection: range(3)))
    }

    func testDeleteLines() {
        let middle = TextEditing.deleteLines(in: "a\nb\nc", selection: range(2))
        XCTAssertEqual(apply(middle, to: "a\nb\nc"), "a\nc")
        XCTAssertEqual(middle.selection, range(2))

        // Selection ending right after a line break does not touch the next line.
        XCTAssertEqual(apply(TextEditing.deleteLines(in: "a\nb\nc", selection: range(0, 2)), to: "a\nb\nc"), "b\nc")
        XCTAssertEqual(apply(TextEditing.deleteLines(in: "abc", selection: range(1)), to: "abc"), "")
    }

    func testDeleteLastLineWithoutTrailingNewline() {
        let edit = TextEditing.deleteLines(in: "a\nb", selection: range(3))
        XCTAssertEqual(apply(edit, to: "a\nb"), "a")
        XCTAssertEqual(edit.selection, range(0))
    }

    // MARK: Occurrences and words

    func testNextOccurrenceWrapsAround() {
        let text = "foo bar foo"
        XCTAssertEqual(TextEditing.nextOccurrence(of: range(0, 3), in: text), range(8, 3))
        XCTAssertEqual(TextEditing.nextOccurrence(of: range(8, 3), in: text), range(0, 3))
        XCTAssertEqual(TextEditing.nextOccurrence(of: range(5), in: text), range(4, 3))
        XCTAssertNil(TextEditing.nextOccurrence(of: range(0, 3), in: "foo bar"))
    }

    func testWordRange() {
        XCTAssertEqual(TextEditing.wordRange(at: 3, in: "hello_world 42"), range(0, 11))
        XCTAssertEqual(TextEditing.wordRange(at: 11, in: "hello_world 42"), range(0, 11))
        XCTAssertEqual(TextEditing.wordRange(at: 12, in: "hello_world 42"), range(12, 2))
        XCTAssertNil(TextEditing.wordRange(at: 0, in: " "))
        XCTAssertNil(TextEditing.wordRange(at: 0, in: ""))
    }
}
