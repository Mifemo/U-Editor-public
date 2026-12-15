#if canImport(XCTest)
import XCTest
#else
import Foundation
import XCTestShim
#endif
@testable import MarkdownCore

final class LaTeXExporterTests: XCTestCase {

    func testExportWrapsInLatexDocument() {
        let exporter = LaTeXExporter()
        let output = exporter.export(markdown: "# Title")

        XCTAssertTrue(output.contains("\\documentclass{article}"))
        XCTAssertTrue(output.contains("\\begin{document}"))
        XCTAssertTrue(output.contains("\\end{document}"))
    }

    func testHeadingConvertsToSection() {
        let exporter = LaTeXExporter()
        let output = exporter.export(markdown: "# My Heading")

        XCTAssertTrue(output.contains("\\section{My Heading}"))
    }

    func testListConvertsToItemize() {
        let exporter = LaTeXExporter()
        let output = exporter.export(markdown: "- one\n- two")

        XCTAssertTrue(output.contains("\\begin{itemize}"))
        XCTAssertTrue(output.contains("\\item one"))
        XCTAssertTrue(output.contains("\\item two"))
        XCTAssertTrue(output.contains("\\end{itemize}"))
    }

    func testCodeFenceConvertsToVerbatim() {
        let markdown = """
        ```swift
        let x = 1
        ```
        """
        let exporter = LaTeXExporter()
        let output = exporter.export(markdown: markdown)

        XCTAssertTrue(output.contains("\\begin{verbatim}"))
        XCTAssertTrue(output.contains("let x = 1"))
        XCTAssertTrue(output.contains("\\end{verbatim}"))
    }

    func testEscapesSpecialCharactersInText() {
        let exporter = LaTeXExporter()
        let output = exporter.export(markdown: "Total is 100% & tax #1")

        XCTAssertTrue(output.contains("100\\%"))
        XCTAssertTrue(output.contains("\\&"))
        XCTAssertTrue(output.contains("\\#1"))
    }

    func testStrikethroughConvertsToSout() {
        let exporter = LaTeXExporter()
        let output = exporter.export(markdown: "This is ~~removed~~")

        XCTAssertTrue(output.contains("\\sout{removed}"))
    }

    func testImageConvertsToIncludeGraphics() {
        let exporter = LaTeXExporter()
        let output = exporter.export(markdown: "![diagram](diagram.png)")

        XCTAssertTrue(output.contains("\\includegraphics[width=\\linewidth]{diagram.png}"))
    }

    // MARK: - Phase 3 new tests

    func testMathPassthrough() {
        let exporter = LaTeXExporter()
        let output = exporter.export(markdown: "Inline $E=mc^2$ and display.")
        // Math should be passed through, not escaped
        XCTAssertTrue(output.contains("$E=mc^2$"))
        XCTAssertTrue(output.contains("\\usepackage{amsmath}"))
    }

    func testMathBlockPassthrough() {
        let exporter = LaTeXExporter()
        let output = exporter.export(markdown: "$$\nE=mc^2\n$$")
        XCTAssertTrue(output.contains("\\["))
        XCTAssertTrue(output.contains("E=mc^2"))
        XCTAssertTrue(output.contains("\\]"))
    }

    func testTaskListUnchecked() {
        let exporter = LaTeXExporter()
        let output = exporter.export(markdown: "- [ ] Buy milk")
        XCTAssertTrue(output.contains("\\square"))
        XCTAssertTrue(output.contains("\\usepackage{amssymb}"))
    }

    func testTaskListChecked() {
        let exporter = LaTeXExporter()
        let output = exporter.export(markdown: "- [x] Done")
        XCTAssertTrue(output.contains("\\boxtimes"))
    }

    func testHighlightConverts() {
        let exporter = LaTeXExporter()
        let output = exporter.export(markdown: "==highlighted==")
        XCTAssertTrue(output.contains("\\colorbox{yellow}"))
        XCTAssertTrue(output.contains("\\usepackage{xcolor}"))
    }

    func testSuperscriptConverts() {
        let exporter = LaTeXExporter()
        let output = exporter.export(markdown: "^sup^")
        XCTAssertTrue(output.contains("\\textsuperscript{sup}"))
    }

    func testSubscriptConverts() {
        let exporter = LaTeXExporter()
        let output = exporter.export(markdown: "~sub~")
        XCTAssertTrue(output.contains("\\textsubscript{sub}"))
    }

    func testGFMTableConverts() {
        let exporter = LaTeXExporter()
        let md = "| A | B |\n|---|---|\n| 1 | 2 |"
        let output = exporter.export(markdown: md)
        XCTAssertTrue(output.contains("\\begin{tabular}"))
        XCTAssertTrue(output.contains("\\hline"))
        XCTAssertTrue(output.contains("A & B"))
    }

    func testFootnoteConverts() {
        let exporter = LaTeXExporter()
        let md = "[^1]: This is a footnote.\n\nSee [^1]."
        let output = exporter.export(markdown: md)
        XCTAssertTrue(output.contains("\\footnote{This is a footnote.}"))
    }

    func testAdmonitionUsesTcolorbox() {
        let exporter = LaTeXExporter()
        let md = "> [!WARNING]\n> Be careful."
        let output = exporter.export(markdown: md)
        XCTAssertTrue(output.contains("\\usepackage{tcolorbox}"))
        XCTAssertTrue(output.contains("\\begin{tcolorbox}"))
    }

    // MARK: - Unicode Support Tests

    func testDefaultModeUsesXeTeX() {
        let exporter = LaTeXExporter()
        let output = exporter.export(markdown: "# Test")
        XCTAssertTrue(output.contains("\\usepackage{fontspec}"))
        XCTAssertTrue(output.contains("\\defaultfontfeatures{Ligatures=TeX}"))
    }

    func testPdfLaTeXModeUsesInputenc() {
        let exporter = LaTeXExporter(unicodeMode: .pdflatex)
        let output = exporter.export(markdown: "# Test")
        XCTAssertTrue(output.contains("\\usepackage[utf8]{inputenc}"))
        XCTAssertTrue(output.contains("\\usepackage[T1]{fontenc}"))
        XCTAssertFalse(output.contains("\\usepackage{fontspec}"))
    }

    func testXeTeXModeUsesFontspec() {
        let exporter = LaTeXExporter(unicodeMode: .xetex)
        let output = exporter.export(markdown: "# Test")
        XCTAssertTrue(output.contains("\\usepackage{fontspec}"))
        XCTAssertTrue(output.contains("\\defaultfontfeatures{Ligatures=TeX}"))
    }

    func testLuaTeXModeUsesFontspec() {
        let exporter = LaTeXExporter(unicodeMode: .luatex)
        let output = exporter.export(markdown: "# Test")
        XCTAssertTrue(output.contains("\\usepackage{fontspec}"))
        XCTAssertTrue(output.contains("\\defaultfontfeatures{Ligatures=TeX}"))
    }

    func testUnicodeCharactersPreserved() {
        let exporter = LaTeXExporter(unicodeMode: .xetex)
        let markdown = "Testing Unicode: café, naïve, 中文, 日本語, Ελληνικά, Русский"
        let output = exporter.export(markdown: markdown)
        XCTAssertTrue(output.contains("café"))
        XCTAssertTrue(output.contains("中文"))
        XCTAssertTrue(output.contains("日本語"))
    }

    func testUnicodeInHeadings() {
        let exporter = LaTeXExporter(unicodeMode: .xetex)
        let markdown = "# Über mich"
        let output = exporter.export(markdown: markdown)
        XCTAssertTrue(output.contains("Über"))
        XCTAssertTrue(output.contains("\\section{Über mich}"))
    }

    func testUnicodeInListItems() {
        let exporter = LaTeXExporter(unicodeMode: .xetex)
        let markdown = "- Français\n- Español\n- Português"
        let output = exporter.export(markdown: markdown)
        XCTAssertTrue(output.contains("Français"))
        XCTAssertTrue(output.contains("Español"))
        XCTAssertTrue(output.contains("Português"))
    }

    func testMathWithUnicode() {
        let exporter = LaTeXExporter(unicodeMode: .xetex)
        let markdown = "Let α = 2π, then β ∈ ℝ"
        let output = exporter.export(markdown: markdown)
        XCTAssertTrue(output.contains("α"))
        XCTAssertTrue(output.contains("π"))
        XCTAssertTrue(output.contains("β"))
        XCTAssertTrue(output.contains("∈"))
    }

    // MARK: - Code, math, paths and URLs

    func testInlineCodeWithDollarSignsIsNotMath() {
        let output = LaTeXExporter().export(markdown: "Run `echo $HOME $PATH` now.")
        XCTAssertTrue(output.contains("\\texttt{echo \\$HOME \\$PATH}"), output)
        XCTAssertFalse(output.contains("$HOME $"))
    }

    func testPricesAreNotMath() {
        let output = LaTeXExporter().export(markdown: "It costs $5 and $10.")
        XCTAssertTrue(output.contains("\\$5 and \\$10"), output)
    }

    func testImagePathIsNotEscaped() {
        let output = LaTeXExporter().export(markdown: "![chart](images/my_chart.png \"Sales\")")
        XCTAssertTrue(output.contains("\\includegraphics[width=\\linewidth]{images/my_chart.png}"), output)
    }

    func testLinkURLKeepsUnderscoresAndEscapesHash() {
        let output = LaTeXExporter().export(markdown: "[docs](https://example.com/a_b#top)")
        XCTAssertTrue(output.contains("\\href{https://example.com/a_b\\#top}{docs}"), output)
    }

    func testLinkTargetStripsTitleAndAngleBrackets() {
        XCTAssertEqual(LaTeXExporter.linkTarget("img.png \"Logo\""), "img.png")
        XCTAssertEqual(LaTeXExporter.linkTarget("<my file.png>"), "my file.png")
        XCTAssertEqual(LaTeXExporter.linkTarget("plain.png"), "plain.png")
    }

    func testCodeInsideLinkTextIsRestored() {
        let output = LaTeXExporter().export(markdown: "See [`run()`](https://example.com).")
        XCTAssertTrue(output.contains("\\href{https://example.com}{\\texttt{run()}}"), output)
        XCTAssertFalse(output.contains("LATEX"))
    }
}
