import XCTest
import ArgumentParser
import LanguageKit
@testable import U_Editor_CLI

final class ToolingCLITests: XCTestCase {
    private let store = LanguagePackStore(embeddedJSON: EmbeddedPacks.all)
    private let noTools = ToolProbe(extraDirectories: [], pathOverride: "")

    // MARK: Language packs

    func testPackNamedByIdAliasOrExtension() {
        XCTAssertEqual(ToolingCLI.pack(named: "python", store: store)?.id, "python")
        XCTAssertEqual(ToolingCLI.pack(named: "py", store: store)?.id, "python")
        XCTAssertEqual(ToolingCLI.pack(named: ".rs", store: store)?.id, "rust")
        XCTAssertEqual(ToolingCLI.pack(named: " go ", store: store)?.id, "go")
        XCTAssertNil(ToolingCLI.pack(named: "no-such-language", store: store))
    }

    func testPackForFileUsesLanguageOptionThenNameThenShebang() throws {
        XCTAssertEqual(try ToolingCLI.pack(forFile: "/tmp/anything.txt", language: "rust", store: store).id, "rust")
        XCTAssertEqual(try ToolingCLI.pack(forFile: "/tmp/x/main.py", language: nil, store: store).id, "python")
        XCTAssertThrowsError(try ToolingCLI.pack(forFile: "/tmp/a.py", language: "klingon", store: store))
        XCTAssertThrowsError(try ToolingCLI.pack(forFile: "/tmp/no-such-extension.zzzzz", language: nil, store: store))

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("cli-pack-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let script = directory.appendingPathComponent("tool")
        try "#!/usr/bin/env python3\nprint('hi')\n".write(to: script, atomically: true, encoding: .utf8)
        XCTAssertEqual(try ToolingCLI.pack(forFile: script.path, language: nil, store: store).id, "python")
    }

    // MARK: Doctor

    func testDoctorRowsForOneLanguageOrAll() throws {
        let doctor = ToolchainDoctor(probe: noTools)
        let python = try ToolingCLI.doctorRows(language: "py", doctor: doctor, store: store)
        XCTAssertFalse(python.isEmpty)
        XCTAssertTrue(python.allSatisfy { $0.packId == "python" })
        let all = try ToolingCLI.doctorRows(language: nil, doctor: doctor, store: store)
        XCTAssertGreaterThan(Set(all.map { $0.packId }).count, 10)
        XCTAssertThrowsError(try ToolingCLI.doctorRows(language: "klingon", doctor: doctor, store: store))
    }

    // MARK: Problems

    func testProblemLinesAndRecords() {
        let withColumn = Problem(file: "/w/a.py", line: 3, column: 5, severity: .warning, message: "unused")
        XCTAssertEqual(ToolingCLI.line(for: withColumn), "/w/a.py:3:5: warning: unused")
        let bare = Problem(file: nil, line: 9, column: nil, severity: .error, message: "bad")
        XCTAssertEqual(ToolingCLI.line(for: bare, file: "/w/b.py"), "/w/b.py:9: error: bad")
        let records = ToolingCLI.records(for: [withColumn, bare], file: "/w/b.py", tool: "ruff")
        XCTAssertEqual(records.map { $0.file }, ["/w/a.py", "/w/b.py"])
        XCTAssertEqual(records.map { $0.severity }, ["warning", "error"])
        XCTAssertEqual(records[0].tool, "ruff")
        XCTAssertNil(records[1].column)
    }

    func testLintExitCode() {
        let warning = Problem(file: nil, line: 1, column: nil, severity: .warning, message: "w")
        let error = Problem(file: nil, line: 1, column: nil, severity: .error, message: "e")
        XCTAssertEqual(ToolingCLI.lintExitCode(for: [], strict: true), 0)
        XCTAssertEqual(ToolingCLI.lintExitCode(for: [warning], strict: false), 0)
        XCTAssertEqual(ToolingCLI.lintExitCode(for: [warning], strict: true), 1)
        XCTAssertEqual(ToolingCLI.lintExitCode(for: [warning, error], strict: false), 1)
    }

    // MARK: Run, build and test

    func testRunPlanQuotesFileAndArgumentsAndRunsInTheFilesFolder() throws {
        let python = try XCTUnwrap(store.pack(id: "python"))
        let plan = try XCTUnwrap(ToolingCLI.shellPlan(.run, pack: python, file: "/tmp/my dir/a.py",
                                                      workspace: "/tmp/my dir", arguments: ["x y", "it's"]))
        XCTAssertEqual(plan.command, "python3 'a.py' 'x y' 'it'\\''s'")
        XCTAssertEqual(plan.directory, "/tmp/my dir")
    }

    func testBuildAndTestRunInTheWorkspaceWithoutProgramArguments() throws {
        let rust = try XCTUnwrap(store.pack(id: "rust"))
        let build = try XCTUnwrap(ToolingCLI.shellPlan(.build, pack: rust, file: "/w/src/main.rs", workspace: "/w", arguments: ["ignored"]))
        XCTAssertEqual(build, ToolingCLI.ShellPlan(command: "cargo build", directory: "/w"))
        let test = try XCTUnwrap(ToolingCLI.shellPlan(.test, pack: rust, file: "/w/src/main.rs", workspace: "/w", arguments: []))
        XCTAssertEqual(test.command, "cargo test")
        let python = try XCTUnwrap(store.pack(id: "python"))
        XCTAssertNil(ToolingCLI.shellPlan(.build, pack: python, file: "/w/a.py", workspace: "/w", arguments: []),
                     "python defines no build command")
    }

    func testMissingRuntimeMessage() throws {
        let python = try XCTUnwrap(store.pack(id: "python"))
        let message = ToolingCLI.missingRuntimeMessage(for: python, action: .run, probe: noTools)
        XCTAssertEqual(message, "python3 is not installed (needed to run Python files).")
        XCTAssertNil(ToolingCLI.missingRuntimeMessage(for: python, action: .build, probe: noTools), "no command, no program")
    }
}

/// How `run`, `fmt`, `lint` and `doctor` read their command lines.
final class ToolingCommandParsingTests: XCTestCase {
    func testRunTakesAFileFlagsAndProgramArgumentsAfterTheSeparator() throws {
        let command = try RunCommand.parse(["script.py", "--test", "--dry-run", "--", "--verbose", "x y"])
        XCTAssertEqual(command.file, "script.py")
        XCTAssertTrue(command.test)
        XCTAssertTrue(command.dryRun)
        XCTAssertFalse(command.build)
        XCTAssertEqual(command.arguments, ["--verbose", "x y"])
        XCTAssertNil(command.language)

        let plain = try RunCommand.parse(["main.rs", "-l", "rust"])
        XCTAssertEqual(plain.language, "rust")
        XCTAssertTrue(plain.arguments.isEmpty)
        XCTAssertThrowsError(try RunCommand.parse([]), "a file is required")
        XCTAssertThrowsError(try RunCommand.parse(["a.py", "--build", "--test"]))
    }

    func testLintTakesFilesAndFlags() throws {
        let command = try LintCommand.parse(["a.py", "b.py", "--strict", "--json", "--language", "python"])
        XCTAssertEqual(command.files, ["a.py", "b.py"])
        XCTAssertTrue(command.strict)
        XCTAssertTrue(command.json)
        XCTAssertEqual(command.language, "python")
        XCTAssertThrowsError(try LintCommand.parse([]), "at least one file")
    }

    func testFmtRules() throws {
        let write = try FmtCommand.parse(["a.go", "b.go", "--write"])
        XCTAssertEqual(write.files, ["a.go", "b.go"])
        XCTAssertTrue(write.write)
        XCTAssertTrue(try FmtCommand.parse(["a.go", "-c"]).check)
        XCTAssertNoThrow(try FmtCommand.parse(["a.go", "b.go", "--check"]))
        XCTAssertNoThrow(try FmtCommand.parse(["--language", "go"]), "stdin needs a language")
        XCTAssertThrowsError(try FmtCommand.parse([]), "neither files nor a language")
        XCTAssertThrowsError(try FmtCommand.parse(["a.go", "b.go"]), "several files need --write or --check")
        XCTAssertThrowsError(try FmtCommand.parse(["a.go", "--write", "--check"]))
        XCTAssertThrowsError(try FmtCommand.parse(["--language", "go", "--write"]), "--write needs files")
    }

    func testDoctorFlags() throws {
        let command = try DoctorCommand.parse(["--language", "py", "--missing", "--json", "--strict"])
        XCTAssertEqual(command.language, "py")
        XCTAssertTrue(command.missing)
        XCTAssertTrue(command.json)
        XCTAssertTrue(command.strict)
        let none = try DoctorCommand.parse([])
        XCTAssertNil(none.language)
        XCTAssertFalse(none.missing)
    }
}
