import XCTest
import LanguageKit

final class ReplHelpTests: XCTestCase {
    func testTopicValidation() {
        XCTAssertTrue(ReplHelp.isSafeTopic("os.path"))
        XCTAssertTrue(ReplHelp.isSafeTopic("data_frame2"))
        XCTAssertFalse(ReplHelp.isSafeTopic(""))
        XCTAssertFalse(ReplHelp.isSafeTopic("x\"); system(\"rm"))
        XCTAssertFalse(ReplHelp.isSafeTopic("a b"))
        XCTAssertNil(ReplHelp.helpCommand(languageId: "python", topic: "a;b"))
        XCTAssertNil(ReplHelp.helpCommand(languageId: "ruby", topic: "puts"))
    }

    func testHelpCommands() {
        let python = ReplHelp.helpCommand(languageId: "python", topic: "os.path")
        XCTAssertEqual(python?.arguments, ["python3", "-m", "pydoc", "os.path"])
        let venv = PythonInterpreter(kind: .venv, path: "/p/.venv/bin/python", label: "venv")
        XCTAssertEqual(ReplHelp.helpCommand(languageId: "python", topic: "re", interpreter: venv)?.arguments.first, "/p/.venv/bin/python")
        let uv = PythonInterpreter(kind: .uv, path: "/p", label: "uv")
        XCTAssertEqual(ReplHelp.helpCommand(languageId: "python", topic: "re", interpreter: uv)?.arguments.prefix(3), ["uv", "run", "python"])
        XCTAssertEqual(ReplHelp.helpCommand(languageId: "r", topic: "paste")?.tool, "Rscript")
        XCTAssertTrue(ReplHelp.helpCommand(languageId: "julia", topic: "Base.sum")?.arguments.last?.contains("@doc Base.sum") ?? false)
        XCTAssertEqual(ReplHelp.helpCommand(languageId: "octave", topic: "sin")?.arguments.last, "help sin")
    }

    func testDocsURL() {
        XCTAssertEqual(ReplHelp.docsURL(languageId: "python", topic: "os path")?.absoluteString,
                       "https://docs.python.org/3/search.html?q=os%20path")
        XCTAssertEqual(ReplHelp.docsURL(languageId: "julia", topic: "")?.absoluteString, "https://docs.julialang.org/en/v1/")
        XCTAssertNil(ReplHelp.docsURL(languageId: "ruby", topic: "x"))
    }

    func testPackageCommands() {
        XCTAssertEqual(ReplHelp.packagesCommand(languageId: "python")?.arguments.suffix(4),
                       ["pip", "list", "--format=json", "--disable-pip-version-check"])
        for id in ReplHelp.languageIds { XCTAssertNotNil(ReplHelp.packagesCommand(languageId: id)) }
        XCTAssertNil(ReplHelp.packagesCommand(languageId: "lua"))
    }

    func testParsePipJSON() {
        let json = #"[{"name": "numpy", "version": "1.26.0"}, {"name": "Black", "version": "24.1"}]"#
        XCTAssertEqual(ReplHelp.parsePackages(json), [ReplPackage(name: "Black", version: "24.1"),
                                                      ReplPackage(name: "numpy", version: "1.26.0")])
    }

    func testParseTabSeparated() {
        let output = "warning: something\nzoo\t1.8\nbase\t4.3.1\nJSON\tnothing\n"
        XCTAssertEqual(ReplHelp.parsePackages(output).map(\.name), ["base", "JSON", "zoo"])
        XCTAssertEqual(ReplHelp.parsePackages(output)[1].version, "")
        XCTAssertTrue(ReplHelp.parsePackages("").isEmpty)
    }

    func testCleanHelpText() {
        XCTAssertEqual(ReplHelp.cleanHelpText("N\u{8}NA\u{8}AM\u{8}ME\u{8}E\n  \n"), "NAME")
    }

    func testJuliaAndOctaveHelpers() {
        XCTAssertEqual(ReplBridgeLayout.startupArguments(languageId: "julia", scriptPath: "/d/ue_repl.jl").suffix(2), ["-L", "/d/ue_repl.jl"])
        XCTAssertEqual(ReplBridgeLayout.startupArguments(languageId: "octave", scriptPath: "/d/ue_repl.m"), ["--persist", "/d/ue_repl.m"])
        XCTAssertTrue(ReplBridgeLayout.startupArguments(languageId: "python", scriptPath: "/d/x").isEmpty)
        XCTAssertTrue(ReplBridgeLayout.helperScript(languageId: "julia")?.source.contains("env.json") ?? false)
        XCTAssertTrue(ReplBridgeLayout.helperScript(languageId: "octave")?.source.hasPrefix("1;") ?? false)
    }
}
