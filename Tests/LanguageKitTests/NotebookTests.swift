import XCTest
import LanguageKit

final class NotebookParserTests: XCTestCase {
    func testDetectFormats() {
        XCTAssertEqual(NotebookFormat.detect(path: "/a/b.ipynb", text: ""), .ipynb)
        XCTAssertEqual(NotebookFormat.detect(path: "/a/b.Rmd", text: ""), .rmarkdown)
        XCTAssertEqual(NotebookFormat.detect(path: "/a/b.qmd", text: ""), .quarto)
        XCTAssertEqual(NotebookFormat.detect(path: "/a/b.py", text: "# %%\nx = 1"), .percent)
        XCTAssertNil(NotebookFormat.detect(path: "/a/b.py", text: "x = 1"))
        XCTAssertNil(NotebookFormat.detect(path: "/a/b.txt", text: "# %%"))
    }

    func testPercentCells() {
        let text = "import os\n\n# %% Load\nx = 1\ny = 2\n\n# %% [markdown]\n# # Title\n# text\n# %%\nprint(x)"
        let cells = NotebookParser.parse(text, format: .percent, defaultLanguageId: "python")
        XCTAssertEqual(cells.count, 4)
        XCTAssertEqual(cells[0].source, "import os")
        XCTAssertEqual(cells[1].title, "Load")
        XCTAssertEqual(cells[1].source, "x = 1\ny = 2")
        XCTAssertEqual(cells[1].startLine, 2)
        XCTAssertEqual(cells[2].kind, .markdown)
        XCTAssertEqual(cells[2].source, "# Title\ntext")
        XCTAssertNil(cells[2].languageId)
        XCTAssertEqual(cells[3].source, "print(x)")
        XCTAssertEqual(NotebookParser.cell(at: 4, in: cells)?.index, 1)
    }

    func testFencedChunks() {
        let text = "---\ntitle: T\n---\n\nHello\n\n```{r setup, echo=FALSE}\nx <- 1\n```\n\n```python\nnot run\n```\n\n```{python}\nprint(2)\n```\n"
        let cells = NotebookParser.parse(text, format: .rmarkdown, defaultLanguageId: nil)
        let code = cells.filter { $0.kind == .code }
        XCTAssertEqual(code.count, 2)
        XCTAssertEqual(code[0].languageId, "r")
        XCTAssertEqual(code[0].title, "setup")
        XCTAssertEqual(code[0].source, "x <- 1")
        XCTAssertEqual(code[0].startLine, 6)
        XCTAssertEqual(code[0].endLine, 8)
        XCTAssertEqual(code[1].languageId, "python")
        XCTAssertTrue(cells.filter { $0.kind == .markdown }.contains { $0.source.contains("not run") })
    }
}

final class NotebookRunnerTests: XCTestCase {
    func testScriptAndSplit() {
        let script = NotebookRunner.script(languageId: "python", cells: [(0, "a = 1\nprint(a)"), (2, "%matplotlib inline\nprint(a + 1)")], token: "T")
        XCTAssertTrue(script.contains("print(\"<<<T:0>>>\", flush=True)"))
        XCTAssertTrue(script.contains("# %matplotlib inline"))
        let out = "<<<T:0>>>\n1\n<<<T:2>>>\n2\n"
        let split = NotebookRunner.splitOutput(stdout: out, stderr: "Traceback", token: "T", indices: [0, 2])
        XCTAssertEqual(split[0], "1")
        XCTAssertEqual(split[2], "2\nTraceback")
    }

    func testRScriptAndCommand() {
        let script = NotebookRunner.script(languageId: "r", cells: [(1, "x <- 1")], token: "T")
        XCTAssertTrue(script.hasPrefix("cat(\"<<<T:1>>>\\n\")"))
        XCTAssertEqual(NotebookRunner.command(languageId: "r", scriptPath: "/t/s.R")?.executable, "Rscript")
        XCTAssertEqual(NotebookRunner.command(languageId: "python", scriptPath: "/t/s.py", pythonExecutable: "/v/bin/python")?.executable, "/v/bin/python")
        XCTAssertNil(NotebookRunner.command(languageId: "ruby", scriptPath: "/t/s.rb"))
    }

    func testRenderCommands() {
        XCTAssertEqual(NotebookRender.command(format: .rmarkdown, path: "/a/\"b\".Rmd")?.arguments,
                       ["-e", "rmarkdown::render(\"/a/\\\"b\\\".Rmd\")"])
        XCTAssertEqual(NotebookRender.command(format: .quarto, path: "/a/b.qmd")?.arguments, ["render", "/a/b.qmd"])
        XCTAssertNil(NotebookRender.command(format: .ipynb, path: "/a/b.ipynb"))
        let out = "processing\nOutput created: b.html\n"
        XCTAssertEqual(NotebookRender.outputPath(source: "/a/b.Rmd", toolOutput: out, exists: { $0 == "/a/b.html" }), "/a/b.html")
        XCTAssertEqual(NotebookRender.outputPath(source: "/a/b.Rmd", toolOutput: "", exists: { $0 == "/a/b.html" }), "/a/b.html")
        XCTAssertNil(NotebookRender.outputPath(source: "/a/b.Rmd", toolOutput: "", exists: { _ in false }))
    }
}

final class IpynbTests: XCTestCase {
    private let sample = """
    {
     "cells": [
      {"cell_type": "markdown", "id": "m1", "metadata": {}, "source": ["# Hi\\n", "text"]},
      {"cell_type": "code", "id": "c1", "execution_count": 3, "metadata": {"tags": ["x"]},
       "source": "print(1)\\nprint(2)",
       "outputs": [
        {"output_type": "stream", "name": "stdout", "text": ["1\\n", "2\\n"]},
        {"output_type": "execute_result", "execution_count": 3, "metadata": {},
         "data": {"text/plain": ["<Fig>"], "image/png": "AAAA"}},
        {"output_type": "error", "ename": "ValueError", "evalue": "bad", "traceback": ["\\u001b[0;31mValueError\\u001b[0m"]}
       ]}
     ],
     "metadata": {"kernelspec": {"name": "ir", "display_name": "R", "language": "R"}, "custom": 1},
     "nbformat": 4,
     "nbformat_minor": 5
    }
    """

    func testParse() throws {
        let doc = try XCTUnwrap(IpynbDocument.parse(Data(sample.utf8)))
        XCTAssertEqual(doc.cells.count, 2)
        XCTAssertEqual(doc.cells[0].kind, .markdown)
        XCTAssertEqual(doc.cells[0].source, "# Hi\ntext")
        XCTAssertEqual(doc.cells[1].executionCount, 3)
        XCTAssertEqual(doc.cells[1].outputs.count, 3)
        XCTAssertEqual(doc.cells[1].outputs[0].text, "1\n2\n")
        XCTAssertEqual(doc.cells[1].outputs[1].pngBase64, "AAAA")
        XCTAssertEqual(doc.cells[1].outputs[2].text, "ValueError: bad\nValueError")
        XCTAssertEqual(doc.languageId, "r")
    }

    func testRoundTripKeepsContent() throws {
        let doc = try XCTUnwrap(IpynbDocument.parse(Data(sample.utf8)))
        let data = doc.serialized()
        XCTAssertEqual(data.last, 0x0A)
        let again = try XCTUnwrap(IpynbDocument.parse(data))
        XCTAssertEqual(again, doc)
        XCTAssertEqual(again.serialized(), data)
        let root = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(root["nbformat"] as? Int, 4)
        XCTAssertEqual((root["metadata"] as? [String: Any])?["custom"] as? Int, 1)
        let cells = try XCTUnwrap(root["cells"] as? [[String: Any]])
        XCTAssertEqual(cells[0]["source"] as? [String], ["# Hi\n", "text"])
        XCTAssertEqual(cells[1]["metadata"] as? [String: [String]], ["tags": ["x"]])
    }

    func testEditAndNewOutput() throws {
        var doc = IpynbDocument.empty(languageId: "python")
        XCTAssertEqual(doc.languageId, "python")
        doc.cells[0].source = "print(1)"
        doc.cells[0].outputs = [.stream(name: "stdout", text: "1\n")]
        doc.cells[0].executionCount = 1
        let again = try XCTUnwrap(IpynbDocument.parse(doc.serialized()))
        XCTAssertEqual(again.cells[0].source, "print(1)")
        XCTAssertEqual(again.cells[0].outputs.first?.text, "1\n")
        XCTAssertEqual(again.cells[0].executionCount, 1)
    }

    func testRejectsInvalid() {
        XCTAssertNil(IpynbDocument.parse(Data("nope".utf8)))
        XCTAssertNil(IpynbDocument.parse(Data("{\"nbformat\": 3}".utf8)))
    }

    func testRunnableCells() throws {
        let doc = try XCTUnwrap(IpynbDocument.parse(Data(sample.utf8)))
        XCTAssertEqual(doc.runnableCells().map { $0.index }, [1])
        XCTAssertTrue(doc.runnableCells(onlyIndex: 0).isEmpty)
    }
}
