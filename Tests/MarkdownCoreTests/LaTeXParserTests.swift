#if canImport(XCTest)
import XCTest
#else
import Foundation
import XCTestShim
#endif
@testable import MarkdownCore

final class LaTeXParserTests: XCTestCase {
    func testConvertsDocumentStructureToMarkdown() {
        let latex = """
        \\documentclass{article}
        \\begin{document}
        \\section{Title}
        \\textbf{Bold} and \\emph{italic}
        \\begin{itemize}
        \\item One
        \\item Two
        \\end{itemize}
        \\begin{verbatim}
        let x = 1
        \\end{verbatim}
        \\end{document}
        """

        let parser = LaTeXParser()
        let markdown = parser.convertToMarkdown(latex)

        XCTAssertTrue(markdown.contains("# Title"))
        XCTAssertTrue(markdown.contains("**Bold** and *italic*"))
        XCTAssertTrue(markdown.contains("- One"))
        XCTAssertTrue(markdown.contains("- Two"))
        XCTAssertTrue(markdown.contains("```"))
        XCTAssertTrue(markdown.contains("let x = 1"))
    }

    func testConvertsLinksImagesAndEscapedCharacters() {
        let latex = """
        \\href{https://example.com}{Example}
        \\includegraphics[width=\\linewidth]{diagram.png}
        Total is 100\\% \\& tax \\#1
        """

        let parser = LaTeXParser()
        let markdown = parser.convertToMarkdown(latex)

        XCTAssertTrue(markdown.contains("[Example](https://example.com)"))
        XCTAssertTrue(markdown.contains("![](diagram.png)"))
        XCTAssertTrue(markdown.contains("100% & tax #1"))
    }

    // MARK: - Phase 2 new tests

    func testStripsPercentComments() {
        let latex = "\\begin{document}\nHello % this is a comment\n\\end{document}"
        let result = LaTeXParser().convertToMarkdown(latex)
        XCTAssertFalse(result.contains("this is a comment"))
        XCTAssertTrue(result.contains("Hello"))
    }

    func testMaketitle() {
        let latex = """
        \\title{My Paper}
        \\author{John}
        \\begin{document}
        \\maketitle
        \\end{document}
        """
        let result = LaTeXParser().convertToMarkdown(latex)
        XCTAssertTrue(result.contains("# My Paper"))
        XCTAssertTrue(result.contains("John"))
    }

    func testChapterHeading() {
        let latex = "\\begin{document}\n\\chapter{Introduction}\n\\end{document}"
        let result = LaTeXParser().convertToMarkdown(latex)
        XCTAssertTrue(result.contains("# Introduction"))
    }

    func testAbstractEnvironment() {
        let latex = "\\begin{document}\n\\begin{abstract}\nSummary text.\n\\end{abstract}\n\\end{document}"
        let result = LaTeXParser().convertToMarkdown(latex)
        XCTAssertTrue(result.contains("Abstract"))
        XCTAssertTrue(result.contains("Summary text."))
    }

    func testNewpageToHorizontalRule() {
        let latex = "\\begin{document}\nPage one.\n\\newpage\nPage two.\n\\end{document}"
        let result = LaTeXParser().convertToMarkdown(latex)
        XCTAssertTrue(result.contains("---"))
    }

    func testTextitItalic() {
        let latex = "\\begin{document}\n\\textit{slanted}\n\\end{document}"
        let result = LaTeXParser().convertToMarkdown(latex)
        XCTAssertTrue(result.contains("*slanted*"))
    }

    func testUnderline() {
        let latex = "\\begin{document}\n\\underline{underlined}\n\\end{document}"
        let result = LaTeXParser().convertToMarkdown(latex)
        XCTAssertTrue(result.contains("<u>underlined</u>"))
    }

    func testUrlCommand() {
        let latex = "\\begin{document}\n\\url{https://example.com}\n\\end{document}"
        let result = LaTeXParser().convertToMarkdown(latex)
        XCTAssertTrue(result.contains("https://example.com"))
    }

    func testLabelRef() {
        let latex = "\\begin{document}\n\\label{eq:1}\nSee \\ref{eq:1}.\n\\end{document}"
        let result = LaTeXParser().convertToMarkdown(latex)
        XCTAssertTrue(result.contains("eq:1"))
    }
}
