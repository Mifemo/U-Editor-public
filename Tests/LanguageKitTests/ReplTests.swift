import XCTest
import LanguageKit

final class ReplChunkerTests: XCTestCase {
    func testLineTextSkipsBlankLines() {
        XCTAssertEqual(ReplChunker.lineText(in: "a\n\nb", line: 2), "b")
        XCTAssertNil(ReplChunker.lineText(in: "a\n\nb", line: 1))
        XCTAssertNil(ReplChunker.lineText(in: "a", line: 5))
    }

    func testParagraphChunk() {
        let text = "x = 1\ny = 2\n\nz = 3"
        XCTAssertEqual(ReplChunker.chunk(in: text, line: 1), ReplChunker.LineSpan(start: 0, end: 1))
        XCTAssertEqual(ReplChunker.chunk(in: text, line: 3), ReplChunker.LineSpan(start: 3, end: 3))
        XCTAssertNil(ReplChunker.chunk(in: text, line: 2))
    }

    func testIndentedBodyAfterBlankLineStaysInBlock() {
        let text = "def f():\n    a = 1\n\n    return a\n\nf()"
        XCTAssertEqual(ReplChunker.chunk(in: text, line: 0), ReplChunker.LineSpan(start: 0, end: 3))
    }

    func testCellChunk() {
        let text = "# %%\na = 1\nb = 2\n\n# %%\nc = 3\n"
        XCTAssertEqual(ReplChunker.chunk(in: text, line: 2), ReplChunker.LineSpan(start: 1, end: 2))
        XCTAssertEqual(ReplChunker.chunk(in: text, line: 5), ReplChunker.LineSpan(start: 5, end: 5))
        XCTAssertEqual(ReplChunker.chunk(in: text, line: 0), ReplChunker.LineSpan(start: 1, end: 2))
    }

    func testFencedChunk() {
        let text = "Text\n\n```{r}\nx <- 1\nplot(x)\n```\n\nMore"
        XCTAssertEqual(ReplChunker.chunk(in: text, line: 3), ReplChunker.LineSpan(start: 3, end: 4))
        XCTAssertNil(ReplChunker.chunk(in: text, line: 2))
        XCTAssertEqual(ReplChunker.chunk(in: text, line: 7), ReplChunker.LineSpan(start: 7, end: 7))
    }

    func testTextOfSpan() {
        XCTAssertEqual(ReplChunker.text(in: "a\nb\nc", span: .init(start: 1, end: 2)), "b\nc")
        XCTAssertEqual(ReplChunker.text(in: "a", span: .init(start: 3, end: 4)), "")
    }
}

final class ReplPayloadTests: XCTestCase {
    func testSingleLineGetsNewline() {
        XCTAssertEqual(ReplPayload.make("  x = 1  \n\n", bracketedPaste: true), "x = 1  \n")
    }

    func testMultiLineBracketedPaste() {
        XCTAssertEqual(ReplPayload.make("    a\n      b", bracketedPaste: true),
                       ReplPayload.pasteStart + "a\n  b" + ReplPayload.pasteEnd + "\n")
    }

    func testPlainPythonCollapsesBlankLinesAndClosesBlock() {
        let text = "for i in range(2):\n    print(i)\n\n    print(i)"
        XCTAssertEqual(ReplPayload.make(text, bracketedPaste: false, collapseBlankLines: true),
                       "for i in range(2):\n    print(i)\n    print(i)\n\n")
    }

    func testEmptyInputGivesEmptyPayload() {
        XCTAssertEqual(ReplPayload.make(" \n\n", bracketedPaste: false), "")
    }
}

final class ReplLauncherTests: XCTestCase {
    private func pack(_ id: String, cmd: String, fallback: String?) -> LanguagePack {
        var pack = LanguagePack(id: id, name: id, extensions: [id])
        pack.repl = LanguagePack.Repl(cmd: cmd, fallback: fallback)
        return pack
    }

    func testUsesPreferredProgramWhenInstalled() {
        let launch = ReplLauncher.resolve(pack: pack("r", cmd: "radian", fallback: "R"), isInstalled: { _ in true })
        XCTAssertEqual(launch?.executable, "radian")
        XCTAssertEqual(launch?.bracketedPaste, true)
    }

    func testFallsBackAndNilWhenNothingInstalled() {
        let p = pack("r", cmd: "radian", fallback: "R")
        XCTAssertEqual(ReplLauncher.resolve(pack: p, isInstalled: { $0 == "R" })?.executable, "R")
        XCTAssertEqual(ReplLauncher.resolve(pack: p, isInstalled: { $0 == "R" })?.bracketedPaste, false)
        XCTAssertNil(ReplLauncher.resolve(pack: p, isInstalled: { _ in false }))
        XCTAssertNil(ReplLauncher.resolve(pack: LanguagePack(id: "x", name: "x", extensions: ["x"]), isInstalled: { _ in true }))
    }

    func testArgumentsInCommandAreSplit() {
        let launch = ReplLauncher.resolve(pack: pack("lua", cmd: "lua -i", fallback: nil), isInstalled: { _ in true })
        XCTAssertEqual(launch?.arguments, ["-i"])
    }

    func testPythonVenvPrefersItsIPython() {
        let venv = PythonInterpreter(kind: .venv, path: "/p/.venv/bin/python", label: ".venv")
        let p = pack("python", cmd: "ipython", fallback: "python3")
        let withIPython = ReplLauncher.resolve(pack: p, interpreter: venv, isInstalled: { $0 == "/p/.venv/bin/ipython" })
        XCTAssertEqual(withIPython?.executable, "/p/.venv/bin/ipython")
        XCTAssertEqual(withIPython?.bracketedPaste, true)
        let plain = ReplLauncher.resolve(pack: p, interpreter: venv, isInstalled: { _ in false })
        XCTAssertEqual(plain?.executable, "/p/.venv/bin/python")
        XCTAssertEqual(plain?.collapseBlankLines, true)
    }

    func testUvRunsPythonThroughUv() {
        let uv = PythonInterpreter(kind: .uv, path: "", label: "uv Project")
        let launch = ReplLauncher.resolve(pack: pack("python", cmd: "ipython", fallback: "python3"), interpreter: uv, isInstalled: { _ in true })
        XCTAssertEqual(launch?.executable, "uv")
        XCTAssertEqual(launch?.arguments, ["run", "python", "-q"])
    }

    func testShellLineSetsEnvironmentAndExecs() {
        let launch = ReplLaunch(executable: "radian", title: "radian", bracketedPaste: true)
        XCTAssertEqual(ReplLauncher.shellLine(launch, environment: ["B": "2", "A": "x y"]),
                       "A='x y' B='2' exec 'radian'")
    }
}

final class PythonInterpreterTests: XCTestCase {
    func testDetectsProjectEnvironmentsAndSystem() {
        let files: Set<String> = ["/p/.venv/bin/python", "/p/uv.lock", "/p/poetry.lock", "/h/miniconda3/envs/ds/bin/python"]
        let found = PythonInterpreterDetector.detect(
            projectRoot: "/p", environment: ["CONDA_PREFIX": "/h/miniconda3/envs/ds"], home: "/h",
            fileExists: { files.contains($0) },
            listDirectory: { $0 == "/h/miniconda3/envs" ? ["ds", "old"] : [] })
        XCTAssertEqual(found.map(\.kind), [.venv, .uv, .poetry, .conda, .system])
        XCTAssertEqual(found.filter { $0.kind == .conda }.count, 1)
    }

    func testNoProjectGivesOnlySystem() {
        let found = PythonInterpreterDetector.detect(projectRoot: nil, environment: [:], home: "/h",
                                                     fileExists: { _ in false }, listDirectory: { _ in [] })
        XCTAssertEqual(found.map(\.kind), [.system])
    }

    func testRewritesRunCommand() {
        let venv = PythonInterpreter(kind: .venv, path: "/p/.venv/bin/python", label: "v")
        XCTAssertEqual(venv.rewriting(runCommand: "python3 'a.py'"), "'/p/.venv/bin/python' 'a.py'")
        XCTAssertEqual(PythonInterpreter(kind: .poetry, path: "", label: "p").rewriting(runCommand: "python3 'a.py'"),
                       "'poetry' 'run' 'python' 'a.py'")
        XCTAssertEqual(venv.rewriting(runCommand: "pytest"), "pytest")
    }
}

final class ReplBridgeLayoutTests: XCTestCase {
    func testDecodesEnvironment() {
        let json = #"{"language":"python","variables":[{"name":"df","type":"DataFrame","summary":"DataFrame (3, 2)","table":true},{"name":"x"}]}"#
        let snapshot = ReplBridgeLayout.decodeEnvironment(Data(json.utf8))
        XCTAssertEqual(snapshot?.variables.count, 2)
        XCTAssertEqual(snapshot?.variables.first?.hasTable, true)
        XCTAssertEqual(snapshot?.variables.last?.type, "")
        XCTAssertNil(ReplBridgeLayout.decodeEnvironment(Data("{".utf8)))
    }

    func testDecodesTable() {
        let json = #"{"name":"df","columns":["a","b"],"rows":[["1","2"]],"totalRows":500}"#
        let table = ReplBridgeLayout.decodeTable(Data(json.utf8))
        XCTAssertEqual(table?.columns, ["a", "b"])
        XCTAssertEqual(table?.totalRows, 500)
    }

    func testSortsPlotsAndIgnoresTempFiles() {
        XCTAssertEqual(ReplBridgeLayout.sortedPlots(["plot-0002.png", "plot-0001.png", "plot-0003.png.tmp.png", "x.png", ".DS_Store"]),
                       ["plot-0001.png", "plot-0002.png"])
    }

    func testEnvironmentAndHelpers() {
        XCTAssertEqual(ReplBridgeLayout.environment(languageId: "python", directory: "/d", scriptPath: "/d/ue_repl.py")["PYTHONSTARTUP"], "/d/ue_repl.py")
        XCTAssertEqual(ReplBridgeLayout.environment(languageId: "r", directory: "/d", scriptPath: "/d/ue_repl.R")["R_PROFILE_USER"], "/d/ue_repl.R")
        XCTAssertEqual(ReplBridgeLayout.environment(languageId: "julia", directory: "/d", scriptPath: "")["UE_REPL_DIR"], "/d")
        XCTAssertTrue(ReplBridgeLayout.environment(languageId: "ruby", directory: "/d", scriptPath: "").isEmpty)
        XCTAssertNotNil(ReplBridgeLayout.helperScript(languageId: "python"))
        XCTAssertEqual(ReplBridgeLayout.helperScript(languageId: "julia")?.fileName, "ue_repl.jl")
        XCTAssertEqual(ReplBridgeLayout.helperScript(languageId: "octave")?.fileName, "ue_repl.m")
        XCTAssertEqual(ReplBridgeLayout.helperScript(languageId: "matlab")?.fileName, "ue_repl.m")
        XCTAssertEqual(ReplBridgeLayout.environment(languageId: "matlab", directory: "/d", scriptPath: "")["UE_REPL_DIR"], "/d")
        XCTAssertEqual(ReplBridgeLayout.startupArguments(languageId: "matlab", scriptPath: "/d/it's/ue_repl.m"),
                       ["-r", "addpath('/d/it''s'); ue_repl('start')"])
        XCTAssertNil(ReplBridgeLayout.helperScript(languageId: "ruby"))
    }

    func testScratchFileNames() {
        XCTAssertEqual(ScratchFile.fileName(fileExtension: "py", existing: []), "scratch.py")
        XCTAssertEqual(ScratchFile.fileName(fileExtension: ".py", existing: ["scratch.py", "scratch-2.py"]), "scratch-3.py")
    }
}
