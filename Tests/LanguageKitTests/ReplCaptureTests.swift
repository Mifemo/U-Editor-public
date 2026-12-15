import XCTest
import LanguageKit

final class ReplCaptureTests: XCTestCase {
    func testMarkerNotInStatement() {
        let marker = ReplCapture.beginMarker(token: "T1")
        for id in ReplCapture.supportedLanguageIds {
            let statement = ReplCapture.printStatement(languageId: id, marker: marker)
            XCTAssertNotNil(statement)
            XCTAssertFalse(statement!.contains(marker), id)
        }
        XCTAssertNil(ReplCapture.printStatement(languageId: "swift", marker: marker))
    }

    func testPayloadWrapsCode() {
        let p = ReplCapture.payload(code: "x = 1\nprint(x)", token: "T1", languageId: "python", bracketedPaste: true,
                                    collapseBlankLines: false)
        XCTAssertNotNil(p)
        XCTAssertTrue(p!.hasPrefix("print(\"<<<UE:\" + \"T1:begin>>>\")\n"))
        XCTAssertTrue(p!.contains(ReplPayload.pasteStart))
        XCTAssertTrue(p!.hasSuffix("\"T1:end>>>\")\n"))
        XCTAssertNil(ReplCapture.payload(code: "  ", token: "T1", languageId: "python", bracketedPaste: false, collapseBlankLines: false))
    }

    func testExtractIPython() {
        let code = "x = 41\nx + 1"
        let begin = ReplCapture.beginMarker(token: "T1"), end = ReplCapture.endMarker(token: "T1")
        let terminal = """
        In [1]: print("<<<UE:" + "T1:begin>>>")
        \(begin)

        In [2]: x = 41
           ...: x + 1
        Out[2]: 42

        In [3]: print("<<<UE:" + "T1:end>>>")
        \(end)

        In [4]:
        """
        XCTAssertFalse(ReplCapture.isFinished(terminal: "In [1]: print(\"<<<UE:\" + \"T1:end>>>\")", token: "T1"))
        XCTAssertTrue(ReplCapture.isFinished(terminal: terminal, token: "T1"))
        XCTAssertEqual(ReplCapture.extract(terminal: terminal, token: "T1", languageId: "python", code: code), "42")
    }

    func testExtractUnfinishedIsNil() {
        let terminal = ReplCapture.beginMarker(token: "T2") + "\nhello"
        XCTAssertNil(ReplCapture.extract(terminal: terminal, token: "T2", languageId: "r", code: "cat('hello')"))
    }

    func testExtractPlainPython() {
        let begin = ReplCapture.beginMarker(token: "T3"), end = ReplCapture.endMarker(token: "T3")
        let terminal = ">>> print(\"x\")\n\(begin)\n>>> for i in range(2):\n...     print(i)\n... \n0\n1\n>>> \(end)\n\(end)\n>>>"
        let out = ReplCapture.extract(terminal: terminal, token: "T3", languageId: "python",
                                      code: "for i in range(2):\n    print(i)")
        XCTAssertEqual(out, "0\n1")
    }

    func testInlineSummaryAndLines() {
        XCTAssertEqual(NotebookInline.summary(of: ""), "")
        XCTAssertEqual(NotebookInline.summary(of: "a\nb\nc"), "→ a (+2 lines)")
        XCTAssertEqual(NotebookInline.summary(of: "a\nb"), "→ a (+1 line)")
        let text = "# %%\nx = 1\n\n# %%\ny = 2\n"
        let cells = NotebookParser.parse(text, format: .percent, defaultLanguageId: "python")
        let lines = NotebookInline.lines(cells: cells, outputs: [0: "1", 1: "2"], text: text)
        XCTAssertEqual(lines[1], "→ 1")
        XCTAssertEqual(lines[4], "→ 2")
        XCTAssertNil(lines[2])
    }
}
