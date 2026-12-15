import XCTest
import LanguageKit

final class LaTeXCitationsTests: XCTestCase {
    func testParsesBibEntries() {
        let bib = """
        @string{foo = "bar"}
        @article{knuth84, author = {Donald {Knuth}}, title = "The \\TeX book", year = 1984,}
        @book(lamport94,
          title={LaTeX},
          date = {1994-01-01}
        )
        """
        let entries = LaTeXCitations.parseBib(bib)
        XCTAssertEqual(entries.map(\.key), ["knuth84", "lamport94"])
        XCTAssertEqual(entries[0].author, "Donald Knuth")
        XCTAssertEqual(entries[0].year, "1984")
        XCTAssertEqual(entries[1].year, "1994")
        XCTAssertEqual(entries[1].type, "book")
    }

    func testLabelsSkipComments() {
        let tex = "\\label{a}\n% \\label{b}\n\\section{X}\\label{c} 50\\% \\label{d}\n\\label{a}"
        XCTAssertEqual(LaTeXCitations.labels(in: tex), ["a", "c", "d"])
    }

    func testBibResources() {
        let tex = "\\bibliography{refs, more.bib}\n\\addbibresource[location=remote]{x}\n\\addbibresource{y.bib}"
        XCTAssertEqual(LaTeXCitations.bibResources(in: tex), ["refs.bib", "more.bib", "x.bib", "y.bib"])
    }

    func testContext() {
        let a = "See \\citep[p.~3]{knu, lam"
        XCTAssertEqual(LaTeXCitations.context(in: a, caret: (a as NSString).length), LaTeXCitations.Context(kind: .cite, prefix: "lam"))
        let b = "\\ref{"
        XCTAssertEqual(LaTeXCitations.context(in: b, caret: 5), LaTeXCitations.Context(kind: .ref, prefix: ""))
        let c = "\\textbf{x"
        XCTAssertNil(LaTeXCitations.context(in: c, caret: 9))
        let d = "\\cite{a} text"
        XCTAssertNil(LaTeXCitations.context(in: d, caret: 13))
    }

    func testLatexmkArguments() {
        let args = LaTeXCitations.latexmkArguments(program: "xelatex", outputDirectory: "/o", jobName: "document", source: "/o/document.tex")
        XCTAssertEqual(args.first, "-xelatex")
        XCTAssertEqual(args.last, "/o/document.tex")
        XCTAssertTrue(args.contains("-outdir=/o"))
    }
}
