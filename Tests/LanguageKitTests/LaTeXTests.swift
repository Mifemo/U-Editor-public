import XCTest
import LanguageKit

final class LaTeXMagicTests: XCTestCase {
    func testReadsProgramAndRoot() {
        let m = LaTeXMagicComments.parse("% !TEX program = XeLaTeX\n%!TeX root=../main.tex\n\\documentclass{article}")
        XCTAssertEqual(m.program, "xelatex")
        XCTAssertEqual(m.root, "../main.tex")
    }

    func testIgnoresLateAndPlainComments() {
        let late = String(repeating: "\n", count: 30) + "% !TEX root = x.tex"
        XCTAssertNil(LaTeXMagicComments.parse(late).root)
        XCTAssertNil(LaTeXMagicComments.parse("% just a comment\n% program = x").program)
    }

    func testRootFromMagicComment() {
        let root = LaTeXRoot.detect(path: "/p/ch/a.tex", source: "% !TEX root = ../main.tex\nText", candidates: [])
        XCTAssertEqual(root, "/p/main.tex")
    }

    func testRootIsSelfWithDocumentclass() {
        XCTAssertEqual(LaTeXRoot.detect(path: "/p/a.tex", source: "\\documentclass{article}", candidates: []), "/p/a.tex")
    }

    func testRootFoundByInclude() {
        let main = LaTeXRoot.Candidate(path: "/p/main.tex", text: "\\documentclass{book}\n\\input{ch/intro}")
        let other = LaTeXRoot.Candidate(path: "/p/other.tex", text: "\\documentclass{article}")
        XCTAssertEqual(LaTeXRoot.detect(path: "/p/ch/intro.tex", source: "Hi", candidates: [other, main]), "/p/main.tex")
        XCTAssertEqual(LaTeXRoot.detect(path: "/p/lonely.tex", source: "Hi", candidates: [main]), "/p/lonely.tex")
    }
}

final class LaTeXLogTests: XCTestCase {
    func testFileLineError() {
        let p = LaTeXLog.parse("./main.tex:12: Undefined control sequence.\nl.12 \\foo\n", mainFile: "/p/main.tex")
        XCTAssertEqual(p.count, 1)
        XCTAssertEqual(p.first?.file, "./main.tex")
        XCTAssertEqual(p.first?.line, 12)
        XCTAssertEqual(p.first?.severity, .error)
    }

    func testClassicErrorUsesContextLine() {
        let p = LaTeXLog.parse("(./main.tex\n! Missing $ inserted.\n<inserted text>\n  $\nl.7 a_b\n)", mainFile: "/p/main.tex")
        XCTAssertEqual(p.first?.line, 7)
        XCTAssertEqual(p.first?.file, "./main.tex")
    }

    func testWarningsAndBadBoxes() {
        let log = """
        (./main.tex
        LaTeX Warning: Reference `fig:a' on page 1 undefined on input line 20.
        Overfull \\hbox (12.0pt too wide) in paragraph at lines 30--31
        Package hyperref Warning: Token not allowed on input line 5.
        )
        """
        let p = LaTeXLog.parse(log)
        XCTAssertEqual(p.map { $0.line }, [20, 30, 5])
        XCTAssertTrue(p.allSatisfy { $0.severity == .warning && $0.file == "./main.tex" })
    }

    func testFileStackPops() {
        let log = "(./main.tex (./ch/a.tex\nLaTeX Warning: x on input line 3.\n)\nLaTeX Warning: y on input line 4.\n)"
        let p = LaTeXLog.parse(log)
        XCTAssertEqual(p.map { $0.file }, ["./ch/a.tex", "./main.tex"])
    }

    func testWrappedLineJoined() {
        let long = "LaTeX Warning: " + String(repeating: "a", count: 64)
        XCTAssertEqual(long.count, 79)
        let p = LaTeXLog.parse(long + "\n on input line 9.", mainFile: "m.tex")
        XCTAssertEqual(p.first?.line, 9)
    }

    func testSummary() {
        let p = LaTeXLog.parse("./a.tex:1: Boom.\nLaTeX Warning: w on input line 2.", mainFile: "a.tex")
        XCTAssertEqual(LaTeXLog.summary(p).errors, 1)
        XCTAssertEqual(LaTeXLog.summary(p).warnings, 1)
    }
}

final class SyncTeXTests: XCTestCase {
    func testArguments() {
        XCTAssertEqual(SyncTeX.forwardArguments(line: 5, column: 2, file: "a.tex", pdf: "o.pdf"), ["view", "-i", "5:2:a.tex", "-o", "o.pdf"])
        XCTAssertEqual(SyncTeX.inverseArguments(page: 2, x: 10.5, y: 20, pdf: "o.pdf"), ["edit", "-o", "2:10.5:20.0:o.pdf"])
    }

    func testParseForward() {
        let out = "This is SyncTeX command line utility\nSyncTeX result begin\nOutput:/t/o.pdf\nPage:3\nx:133.5\ny:134.25\nh:133.5\nv:140.0\nW:300.0\nH:11.0\nbefore:\noffset:0\nmiddle:\nafter:\nSyncTeX result end\n"
        let pos = SyncTeX.parseForward(out)
        XCTAssertEqual(pos, SyncTeXPosition(page: 3, x: 133.5, y: 134.25, width: 300, height: 11))
        XCTAssertNil(SyncTeX.parseForward("SyncTeX result begin\nSyncTeX result end"))
    }

    func testParseInverse() {
        let out = "SyncTeX result begin\nInput:/p/main.tex\nLine:42\nColumn:-1\nOffset:0\nContext:\nSyncTeX result end\n"
        XCTAssertEqual(SyncTeX.parseInverse(out), SyncTeXSource(file: "/p/main.tex", line: 42, column: nil))
        XCTAssertNil(SyncTeX.parseInverse("nothing"))
    }
}

final class LaTeXToolsTests: XCTestCase {
    func testWordCountSkipsMarkup() {
        let src = "\\documentclass{article}\n\\usepackage{amsmath}\n\\begin{document}\nHello \\textbf{big} world $x+y$ % hidden words\n\\begin{equation}a=b\\end{equation}\nIt's fine.\n\\end{document}"
        XCTAssertEqual(LaTeXTools.wordCount(src), 5)
    }

    func testTexcount() {
        XCTAssertEqual(LaTeXTools.parseTexcount("12+3+1 (1/0/0/0) File: x.tex\n"), 16)
        XCTAssertNil(LaTeXTools.parseTexcount("garbage"))
    }

    func testMarkupAndPackages() {
        XCTAssertEqual(LaTeXTools.wrap("new", as: .added), "\\added{new}")
        XCTAssertTrue(LaTeXTools.loadsPackage("changes", in: "\\usepackage[draft]{changes, todonotes}"))
        XCTAssertFalse(LaTeXTools.loadsPackage("soul", in: "\\usepackage{amsmath}"))
    }

    func testSymbolsAreUnique() {
        let all = LaTeXTools.symbolGroups.flatMap { $0.symbols.map { $0.command } }
        XCTAssertEqual(all.count, Set(all).count)
        XCTAssertTrue(all.allSatisfy { $0.hasPrefix("\\") })
    }
}
