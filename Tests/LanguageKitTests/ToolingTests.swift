import XCTest
import LanguageKit

/// A temporary folder removed when the test ends.
private func makeTempDirectory(_ label: String) throws -> URL {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("\(label)-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory
}

/// Writes an executable shell script and returns its path.
@discardableResult
private func makeScript(_ name: String, body: String, in directory: URL) throws -> String {
    let url = directory.appendingPathComponent(name)
    try ("#!/bin/sh\n" + body + "\n").write(to: url, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    return url.path
}

// MARK: - ToolchainDoctor

final class ToolchainDoctorTests: XCTestCase {
    private func samplePack() -> LanguagePack {
        var pack = LanguagePack(id: "demo", name: "Demo", extensions: ["demo"])
        var lsp = LanguagePack.LSP(cmd: "demo-ls")
        lsp.alternatives = ["demo-ls-alt"]
        lsp.install = LanguagePack.Install(mac: "brew install demo-ls", linux: "npm install -g demo-ls")
        pack.lsp = lsp
        var format = LanguagePack.Format(cmd: "demofmt")
        format.install = LanguagePack.Install(mac: "download from example.org/demofmt", linux: "download from example.org/demofmt")
        pack.format = format
        pack.lint = LanguagePack.Lint(cmd: "demolint")
        pack.run = "demorun ${file}"
        pack.test = "demorun --test"
        pack.build = "demobuild --all"
        return pack
    }

    func testRowsListEveryToolWithItsRole() throws {
        let empty = try makeTempDirectory("doctor-empty")
        defer { try? FileManager.default.removeItem(at: empty) }
        let doctor = ToolchainDoctor(probe: ToolProbe(extraDirectories: [], pathOverride: empty.path))
        let rows = doctor.rows(for: samplePack())
        XCTAssertEqual(rows.map { $0.role }, [.languageServer, .formatter, .linter, .runtime, .runtime])
        XCTAssertEqual(rows.map { $0.tool }, ["demo-ls", "demofmt", "demolint", "demorun", "demobuild"])
        XCTAssertTrue(rows.allSatisfy { !$0.isInstalled })
        XCTAssertTrue(rows.allSatisfy { $0.packId == "demo" && $0.packName == "Demo" })
        XCTAssertEqual(Set(rows.map { $0.id }).count, rows.count, "row ids are unique")
    }

    func testFoundToolsAndAlternatives() throws {
        let bin = try makeTempDirectory("doctor-bin")
        defer { try? FileManager.default.removeItem(at: bin) }
        try makeScript("demo-ls-alt", body: "exit 0", in: bin)
        try makeScript("demofmt", body: "exit 0", in: bin)
        let doctor = ToolchainDoctor(probe: ToolProbe(extraDirectories: [], pathOverride: bin.path))
        let rows = doctor.rows(for: samplePack())
        let server = try XCTUnwrap(rows.first { $0.role == .languageServer })
        XCTAssertTrue(server.isInstalled)
        XCTAssertEqual(server.foundName, "demo-ls-alt")
        XCTAssertEqual(server.path, bin.path + "/demo-ls-alt")
        XCTAssertTrue(try XCTUnwrap(rows.first { $0.role == .formatter }).isInstalled)
        XCTAssertFalse(try XCTUnwrap(rows.first { $0.role == .linter }).isInstalled)
        let missing = doctor.missing(for: samplePack())
        XCTAssertEqual(missing.map { $0.role }, [.linter])
        XCTAssertEqual(doctor.missing(for: samplePack(), roles: [.runtime]).count, 2)
    }

    func testRuntimeRowIsSkippedWhenTheToolHasARowAlready() {
        var pack = LanguagePack(id: "py", name: "Py", extensions: ["py"])
        pack.format = LanguagePack.Format(cmd: "python3")
        pack.run = "python3 ${file}"
        let doctor = ToolchainDoctor(probe: ToolProbe(extraDirectories: [], pathOverride: ""))
        XCTAssertEqual(doctor.rows(for: pack).map { $0.role }, [.formatter])
    }

    func testRuntimeToolExtraction() {
        XCTAssertEqual(ToolchainDoctor.runtimeTool(in: "cargo run"), "cargo")
        XCTAssertEqual(ToolchainDoctor.runtimeTool(in: "  python3 ${file}"), "python3")
        XCTAssertEqual(ToolchainDoctor.runtimeTool(in: "PYTHONPATH=src python3 -m pytest"), "python3")
        XCTAssertNil(ToolchainDoctor.runtimeTool(in: "cd ${workspace} && make"))
        XCTAssertNil(ToolchainDoctor.runtimeTool(in: "./gradlew build"))
        XCTAssertNil(ToolchainDoctor.runtimeTool(in: "$HOME/bin/tool"))
        XCTAssertNil(ToolchainDoctor.runtimeTool(in: ""))
        XCTAssertNil(ToolchainDoctor.runtimeTool(in: nil))
    }

    func testInstallAdvice() {
        let command = ToolchainDoctor.advice(fromHint: "pipx install ruff  (or: sudo apt install ruff)")
        XCTAssertEqual(command, InstallAdvice(text: "pipx install ruff", isCommand: true))
        let xcode = ToolchainDoctor.advice(fromHint: "xcode-select --install  (Xcode 16+ ships lldb-dap) or brew install llvm")
        XCTAssertEqual(xcode.text, "xcode-select --install")
        XCTAssertTrue(xcode.isCommand)
        let instruction = ToolchainDoctor.advice(fromHint: "download from github.com/x/y/releases")
        XCTAssertFalse(instruction.isCommand)
        XCTAssertEqual(instruction.text, "download from github.com/x/y/releases")
        XCTAssertFalse(ToolchainDoctor.advice(fromHint: "included with Elixir").isCommand)
    }

    func testRowInstallComesFromTheHintOfThisPlatform() {
        let row = ToolchainRow(packId: "demo", packName: "Demo", role: .formatter, tool: "demofmt",
                               installHint: "brew install demofmt  (or: apt install demofmt)")
        XCTAssertEqual(row.install?.text, "brew install demofmt")
        XCTAssertNil(ToolchainRow(packId: "d", packName: "D", role: .linter, tool: "x").install)
        XCTAssertNil(ToolchainRow(packId: "d", packName: "D", role: .linter, tool: "x", installHint: "  ").install)
    }

    func testReportAndJSON() {
        let rows = [
            ToolchainRow(packId: "demo", packName: "Demo", role: .languageServer, tool: "demo-ls",
                         foundName: "demo-ls", path: "/usr/bin/demo-ls"),
            ToolchainRow(packId: "demo", packName: "Demo", role: .formatter, tool: "demofmt",
                         installHint: "brew install demofmt"),
        ]
        let report = ToolchainDoctor.report(rows: rows)
        XCTAssertTrue(report.contains("found    /usr/bin/demo-ls"))
        XCTAssertTrue(report.contains("missing  brew install demofmt"))
        XCTAssertTrue(report.contains("1 of 2 tools installed."))
        let onlyMissing = ToolchainDoctor.report(rows: rows, onlyMissing: true)
        XCTAssertFalse(onlyMissing.contains("/usr/bin/demo-ls"))
        XCTAssertTrue(onlyMissing.contains("0 of 1 tools installed."))
        XCTAssertEqual(ToolchainDoctor.report(rows: [], onlyMissing: true), "All tools are installed.")
        let json = ToolchainDoctor.json(rows: rows)
        XCTAssertTrue(json.contains("\"packId\""))
        XCTAssertTrue(json.contains("\"languageServer\""))
        XCTAssertEqual(ToolchainDoctor.json(rows: []).filter { !$0.isWhitespace }, "[]")
    }

    func testEmbeddedPacksProduceRowsAndNothingIsFoundWithoutAPath() throws {
        let empty = try makeTempDirectory("doctor-none")
        defer { try? FileManager.default.removeItem(at: empty) }
        let store = LanguagePackStore(embeddedJSON: EmbeddedPacks.all)
        let doctor = ToolchainDoctor(probe: ToolProbe(extraDirectories: [], pathOverride: empty.path))
        let rows = doctor.rows(in: store)
        XCTAssertFalse(rows.isEmpty)
        XCTAssertTrue(rows.allSatisfy { !$0.isInstalled })
        XCTAssertTrue(zip(rows, rows.dropFirst()).allSatisfy {
            $0.packName.caseInsensitiveCompare($1.packName) != .orderedDescending
        }, "rows are sorted by language name")
        let python = rows.filter { $0.packId == "python" }
        XCTAssertTrue(python.contains { $0.role == .languageServer })
        XCTAssertTrue(python.contains { $0.role == .linter && $0.tool == "ruff" })
        XCTAssertEqual(Set(rows.map { $0.id }).count, rows.count, "row ids are unique across packs")
    }
}

// MARK: - BuildOutput

final class BuildOutputTests: XCTestCase {
    func testCompilerLines() {
        let output = """
        [1/3] Compiling App main.swift
        /src/App/main.swift:12:5: error: cannot find 'x' in scope
        /src/App/main.swift:14:1: warning: unused variable 'y'
        /src/App/main.swift:3:8: note: did you mean 'z'?
        main.c:7: error: expected ';' before '}' token
        Build complete.
        """
        let problems = BuildOutput.parse(output)
        XCTAssertEqual(problems.count, 4)
        XCTAssertEqual(problems[0], Problem(file: "/src/App/main.swift", line: 12, column: 5, severity: .error,
                                            message: "cannot find 'x' in scope"))
        XCTAssertEqual(problems[1].severity, .warning)
        XCTAssertEqual(problems[2].severity, .info)
        XCTAssertEqual(problems[3].file, "main.c")
        XCTAssertNil(problems[3].column)
    }

    func testTypeScriptAndGo() {
        let output = "src/a.ts(3,5): error TS2322: Type 'string' is not assignable.\n./main.go:5:2: undefined: foo\n"
        let problems = BuildOutput.parse(output)
        XCTAssertEqual(problems.count, 2)
        XCTAssertEqual(problems[0].file, "src/a.ts")
        XCTAssertEqual(problems[0].line, 3)
        XCTAssertEqual(problems[0].column, 5)
        XCTAssertTrue(problems[0].message.hasPrefix("TS2322"))
        XCTAssertEqual(problems[1].file, "./main.go")
        XCTAssertEqual(problems[1].message, "undefined: foo")
        XCTAssertEqual(problems[1].severity, .error)
    }

    func testRustTwoLineFormat() {
        let output = """
           Compiling demo v0.1.0
        error[E0425]: cannot find value `x` in this scope
         --> src/main.rs:3:5
          |
        3 |     x
          |     ^ not found

        warning: unused variable: `y`
          --> src/lib.rs:10:9
        """
        let problems = BuildOutput.parse(output)
        XCTAssertEqual(problems.count, 2)
        XCTAssertEqual(problems[0], Problem(file: "src/main.rs", line: 3, column: 5, severity: .error,
                                            message: "cannot find value `x` in this scope"))
        XCTAssertEqual(problems[1].severity, .warning)
        XCTAssertEqual(problems[1].file, "src/lib.rs")
        XCTAssertEqual(problems[1].line, 10)
    }

    func testAnsiColorsAreIgnoredAndOwnMatchersReplaceTheBuiltIns() throws {
        let colored = "\u{1B}[1m/a.c:1:2: \u{1B}[31merror:\u{1B}[0m boom"
        XCTAssertEqual(BuildOutput.stripANSI(colored), "/a.c:1:2: error: boom")
        XCTAssertEqual(BuildOutput.parse(colored).first?.message, "boom")

        let custom = try ProblemMatcher(pattern: "^LINT (?<file>\\S+) (?<line>\\d+) (?<msg>.*)$")
        let problems = BuildOutput.parse("LINT a.txt 4 too long\n/a.c:1:2: error: ignored", using: [custom])
        XCTAssertEqual(problems.count, 1)
        XCTAssertEqual(problems[0].file, "a.txt")
        XCTAssertEqual(problems[0].line, 4)
    }

    func testPlainOutputHasNoProblems() {
        XCTAssertTrue(BuildOutput.parse("Hello\nBuild complete! (0.5s)\n").isEmpty)
        XCTAssertTrue(BuildOutput.parse("").isEmpty)
    }
}

// MARK: - PackTooling

final class PackToolingTests: XCTestCase {
    func testShellCommandQuotesVariables() {
        var pack = LanguagePack(id: "demo", name: "Demo", extensions: ["demo"])
        pack.run = "demorun ${file}"
        pack.test = "  "
        let variables = TaskVariables(file: "/tmp/my dir/it's.demo", workspace: "/tmp/my dir")
        XCTAssertEqual(PackTooling.shellCommand(.run, pack: pack, variables: variables),
                       "demorun '/tmp/my dir/it'\\''s.demo'")
        XCTAssertEqual(PackTooling.shellCommand(.run, pack: pack, variables: variables, fileRelativeToDirectory: true),
                       "demorun 'it'\\''s.demo'")
        XCTAssertNil(PackTooling.shellCommand(.test, pack: pack, variables: variables), "blank command")
        XCTAssertNil(PackTooling.shellCommand(.build, pack: pack, variables: variables), "no command")
    }

    func testAbsolutePathAndAttribution() {
        XCTAssertEqual(PackTooling.absolutePath("src/../a.py", relativeTo: "/work"), PackTooling.absolutePath("/work/a.py", relativeTo: "/"))
        let problems = [
            Problem(file: nil, line: 1, column: nil, severity: .error, message: "no file"),
            Problem(file: "a.py", line: 2, column: 1, severity: .warning, message: "relative"),
            Problem(file: "/elsewhere/b.py", line: 3, column: 1, severity: .error, message: "other file"),
        ]
        let only = PackTooling.attribute(problems, to: "/work/a.py", workingDirectory: "/work", onlyThisFile: true)
        XCTAssertEqual(only.map { $0.message }, ["no file", "relative"])
        XCTAssertTrue(only.allSatisfy { $0.file == PackTooling.absolutePath("/work/a.py", relativeTo: "/") })
        let all = PackTooling.attribute(problems, to: "/work/a.py", workingDirectory: "/work", onlyThisFile: false)
        XCTAssertEqual(all.count, 3)
    }

    func testToolRunnerCapturesOutputAndExitCode() throws {
        let directory = try makeTempDirectory("runner")
        defer { try? FileManager.default.removeItem(at: directory) }
        let script = try makeScript("tool", body: "echo out; echo err 1>&2; pwd; exit 3", in: directory)
        let result = ToolRunner.run(executable: script, arguments: [], workingDirectory: directory.path)
        XCTAssertEqual(result.exitCode, 3)
        XCTAssertTrue(result.stdout.hasPrefix("out\n"))
        XCTAssertEqual(result.stderr, "err\n")
        XCTAssertFalse(result.timedOut)
        XCTAssertNil(result.launchError)
        XCTAssertTrue(result.combinedOutput.contains("err"))

        let missing = ToolRunner.run(executable: directory.path + "/nope", arguments: [])
        XCTAssertNotNil(missing.launchError)
    }

    func testToolRunnerTimesOut() {
        let started = Date()
        let result = ToolRunner.run(executable: "/bin/sleep", arguments: ["20"], timeout: 0.5)
        XCTAssertTrue(result.timedOut)
        XCTAssertLessThan(Date().timeIntervalSince(started), 10)
    }

    private func lintPack(tool: String, matcher: String?) -> LanguagePack {
        var pack = LanguagePack(id: "fake", name: "Fake", extensions: ["fk"])
        pack.lint = LanguagePack.Lint(cmd: tool, args: ["--check", "${file}"], matcher: matcher)
        return pack
    }

    func testLintRunsThePackToolAndParsesItsOutput() throws {
        let directory = try makeTempDirectory("lint")
        defer { try? FileManager.default.removeItem(at: directory) }
        let tool = try makeScript("fakelint", body: """
        echo "$2:3:5: error: bad thing"
        echo "$2:9:1: warning: meh"
        echo "other.fk:1:1: error: in another file" 1>&2
        exit 1
        """, in: directory)
        let file = directory.appendingPathComponent("a.fk").path
        let pack = lintPack(tool: tool, matcher: "^(?<file>[^:\\n]+):(?<line>\\d+):(?<col>\\d+): (?<sev>\\w+): (?<msg>.*)$")
        let probe = ToolProbe(extraDirectories: [], pathOverride: "")

        guard case .finished(let name, let problems, let exitCode, _) =
                PackTooling.lint(file: file, pack: pack, workspace: directory.path, probe: probe) else {
            return XCTFail("the linter should have run")
        }
        XCTAssertEqual(name, tool)
        XCTAssertEqual(exitCode, 1)
        XCTAssertEqual(problems.map { $0.line }, [3, 9])
        XCTAssertEqual(problems.map { $0.severity }, [.error, .warning])
        XCTAssertEqual(problems.first?.column, 5)
        XCTAssertEqual(problems.first?.file, PackTooling.absolutePath(file, relativeTo: "/"))

        let everything = PackTooling.lint(file: file, pack: pack, workspace: directory.path, probe: probe, onlyThisFile: false)
        XCTAssertEqual(everything.problems.count, 3)
    }

    func testLintWithoutMatcherUsesTheCompilerFormats() throws {
        let directory = try makeTempDirectory("lint-default")
        defer { try? FileManager.default.removeItem(at: directory) }
        let tool = try makeScript("fakelint", body: "echo \"$2:4:2: warning: from default\"", in: directory)
        let file = directory.appendingPathComponent("b.fk").path
        let outcome = PackTooling.lint(file: file, pack: lintPack(tool: tool, matcher: nil), workspace: nil,
                                       probe: ToolProbe(extraDirectories: [], pathOverride: ""))
        XCTAssertEqual(outcome.problems.map { $0.message }, ["from default"])
    }

    func testLintOutcomesForMissingToolNoLinterAndTimeout() throws {
        let probe = ToolProbe(extraDirectories: [], pathOverride: "")
        var pack = lintPack(tool: "definitely-not-installed-lint", matcher: nil)
        pack.lint?.install = LanguagePack.Install(mac: "brew install fakelint", linux: "apt install fakelint")
        guard case .missingTool(let tool, let hint) = PackTooling.lint(file: "/tmp/a.fk", pack: pack, workspace: nil, probe: probe) else {
            return XCTFail("the tool is not installed")
        }
        XCTAssertEqual(tool, "definitely-not-installed-lint")
        XCTAssertTrue(hint.contains("install fakelint"))

        XCTAssertEqual(PackTooling.lint(file: "/tmp/a.fk", pack: LanguagePack(id: "x", name: "X", extensions: ["x"]),
                                        workspace: nil, probe: probe), .noLinter)

        let directory = try makeTempDirectory("lint-slow")
        defer { try? FileManager.default.removeItem(at: directory) }
        let slow = try makeScript("slowlint", body: "sleep 20", in: directory)
        guard case .failed(_, let message) = PackTooling.lint(file: "/tmp/a.fk", pack: lintPack(tool: slow, matcher: nil),
                                                              workspace: nil, probe: probe, timeout: 0.5) else {
            return XCTFail("the linter should time out")
        }
        XCTAssertTrue(message.contains("did not finish"))
    }

    func testEveryEmbeddedLintSetupResolvesArguments() {
        let store = LanguagePackStore(embeddedJSON: EmbeddedPacks.all)
        let probe = ToolProbe(extraDirectories: [], pathOverride: "")
        for pack in store.packs where pack.lint != nil {
            guard case .missingTool(let tool, _) = PackTooling.lintSetup(pack: pack, file: "/w/a.x", workspace: "/w", probe: probe) else {
                return XCTFail("\(pack.id): nothing is installed on an empty path")
            }
            XCTAssertEqual(tool, pack.lint?.cmd)
        }
    }
}

// MARK: - Formatting

final class PackFormatTests: XCTestCase {
    private let probe = ToolProbe(extraDirectories: [], pathOverride: "")

    private func pack(tool: String, args: [String] = [], inPlace: Bool = false) -> LanguagePack {
        var pack = LanguagePack(id: "fake", name: "Fake", extensions: ["fk"])
        pack.format = LanguagePack.Format(cmd: tool, args: args, inPlace: inPlace)
        return pack
    }

    func testStdinFormatterGetsTheTextAndReturnsStdout() throws {
        let directory = try makeTempDirectory("format-stdin")
        defer { try? FileManager.default.removeItem(at: directory) }
        let tool = try makeScript("upper", body: "tr a-z A-Z", in: directory)
        let outcome = PackTooling.format(text: "hello\nworld\n", file: "/tmp/a.fk", pack: pack(tool: tool),
                                         workspace: nil, probe: probe)
        XCTAssertEqual(outcome, .formatted(tool: tool, text: "HELLO\nWORLD\n"))
    }

    func testArgumentsGetTheRealFilePath() throws {
        let directory = try makeTempDirectory("format-args")
        defer { try? FileManager.default.removeItem(at: directory) }
        // Prints its first argument, so the test sees which path the pack's ${file} became.
        let tool = try makeScript("echoarg", body: "cat > /dev/null; echo \"$1\"", in: directory)
        let file = directory.path + "/a.fk"
        let outcome = PackTooling.format(text: "x\n", file: file, pack: pack(tool: tool, args: ["${file}"]),
                                         workspace: directory.path, probe: probe)
        XCTAssertEqual(outcome, .formatted(tool: tool, text: file + "\n"))
    }

    func testInPlaceFormatterWorksOnACopyAndLeavesTheFileAlone() throws {
        let directory = try makeTempDirectory("format-inplace")
        defer { try? FileManager.default.removeItem(at: directory) }
        let tool = try makeScript("upperfile", body: "tr a-z A-Z < \"$1\" > \"$1.out\" && mv \"$1.out\" \"$1\"", in: directory)
        let original = directory.appendingPathComponent("a.fk")
        try "hello\n".write(to: original, atomically: true, encoding: .utf8)
        let outcome = PackTooling.format(text: "changed in the editor\n", file: original.path,
                                         pack: pack(tool: tool, args: ["${file}"], inPlace: true),
                                         workspace: directory.path, probe: probe)
        XCTAssertEqual(outcome, .formatted(tool: tool, text: "CHANGED IN THE EDITOR\n"))
        XCTAssertEqual(try String(contentsOf: original, encoding: .utf8), "hello\n", "the real file is not touched")
    }

    func testInPlaceFormatterThatExitsWithOneAfterFixing() throws {
        let directory = try makeTempDirectory("format-exit1")
        defer { try? FileManager.default.removeItem(at: directory) }
        let tool = try makeScript("fixes", body: "echo fixed > \"$1\"; exit 1", in: directory)
        let outcome = PackTooling.format(text: "broken\n", file: "/tmp/a.fk", pack: pack(tool: tool, args: ["${file}"], inPlace: true),
                                         workspace: nil, probe: probe)
        XCTAssertEqual(outcome, .formatted(tool: tool, text: "fixed\n"))
    }

    func testFailuresAreReportedNotThrown() throws {
        let directory = try makeTempDirectory("format-fail")
        defer { try? FileManager.default.removeItem(at: directory) }
        let failing = try makeScript("failing", body: "echo 'syntax error on line 3' 1>&2; exit 2", in: directory)
        XCTAssertEqual(PackTooling.format(text: "x", file: "/tmp/a.fk", pack: pack(tool: failing), workspace: nil, probe: probe),
                       .failed(tool: failing, message: "syntax error on line 3"))

        let empty = try makeScript("empty", body: "cat > /dev/null", in: directory)
        XCTAssertEqual(PackTooling.format(text: "keep me", file: "/tmp/a.fk", pack: pack(tool: empty), workspace: nil, probe: probe),
                       .failed(tool: empty, message: "\(empty) returned no text."))
        XCTAssertEqual(PackTooling.format(text: "", file: "/tmp/a.fk", pack: pack(tool: empty), workspace: nil, probe: probe),
                       .formatted(tool: empty, text: ""), "an empty file may stay empty")

        guard case .missingTool(let name, let hint) = PackTooling.format(
            text: "x", file: "/tmp/a.fk", pack: pack(tool: "definitely-not-installed-fmt"), workspace: nil, probe: probe) else {
            return XCTFail("the formatter is not installed")
        }
        XCTAssertEqual(name, "definitely-not-installed-fmt")
        XCTAssertTrue(hint.contains("not installed"))

        XCTAssertEqual(PackTooling.format(text: "x", file: "/tmp/a.fk", pack: LanguagePack(id: "x", name: "X", extensions: ["x"]),
                                          workspace: nil, probe: probe), .noFormatter)
    }
}

// MARK: - Matchers of the embedded packs

/// The pack matchers against what the real tools print.
final class EmbeddedLintMatcherTests: XCTestCase {
    private let store = LanguagePackStore(embeddedJSON: EmbeddedPacks.all)

    private func problems(_ packId: String, _ output: String) -> [Problem] {
        let matchers = ProblemMatcher(lint: store.pack(id: packId)?.lint).map { [$0] }
        XCTAssertNotNil(matchers, "\(packId) has a lint matcher")
        return BuildOutput.parse(output, using: matchers)
    }

    func testRuff() {
        let found = problems("python", """
        /w/a.py:1:8: F401 [*] `os` imported but unused
        /w/a.py:3:1: E402 Module level import not at top of file
        Found 2 errors.
        """)
        XCTAssertEqual(found.map { $0.line }, [1, 3])
        XCTAssertEqual(found.first?.column, 8)
        XCTAssertTrue(found.first?.message.hasPrefix("F401") ?? false)
        XCTAssertEqual(found.first?.file, "/w/a.py")
    }

    func testShellcheckInGccFormat() {
        let found = problems("shell", "/w/s.sh:3:8: warning: Double quote to prevent globbing and word splitting. [SC2086]\n"
                             + "/w/s.sh:5:1: error: Parsing stopped here. [SC1072]\n")
        XCTAssertEqual(found.map { $0.severity }, [.warning, .error])
        XCTAssertEqual(found.map { $0.line }, [3, 5])
    }

    func testEslintUnixFormat() {
        let found = problems("javascript", """
        /w/a.js:1:7: 'x' is assigned a value but never used. [Error/no-unused-vars]
        /w/a.js:2:1: Missing semicolon. [Warning/semi]

        2 problems
        """)
        XCTAssertEqual(found.map { $0.severity }, [.error, .warning])
        XCTAssertEqual(found.first?.message, "'x' is assigned a value but never used.")
    }

    func testYamllintLuacheckAndHadolint() {
        let yaml = problems("yaml", "/w/a.yml:3:1: [error] too many blank lines (3 > 2) (empty-lines)\n"
                            + "/w/a.yml:1:1: [warning] missing document start \"---\" (document-start)\n")
        XCTAssertEqual(yaml.map { $0.severity }, [.error, .warning])

        let lua = problems("lua", "/w/a.lua:1:7: (W211) unused variable 'x'\n/w/a.lua:2:1: (E011) expected expression\n")
        XCTAssertEqual(lua.map { $0.severity }, [.warning, .error])

        let docker = problems("dockerfile", "/w/Dockerfile:1 DL3006 warning: Always tag the version of an image explicitly\n")
        XCTAssertEqual(docker.first?.severity, .warning)
        XCTAssertEqual(docker.first?.line, 1)
    }

    func testPhpParseError() {
        let found = problems("php", "PHP Parse error:  syntax error, unexpected '}' in /w/a.php on line 3\n")
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(found.first?.file, "/w/a.php")
        XCTAssertEqual(found.first?.line, 3)
    }
}
