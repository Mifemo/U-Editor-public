import XCTest
import LanguageKit
@testable import UEditorKit

// MARK: - Issues panel

final class IssueItemTests: XCTestCase {
    private func diagnostic(_ line: Int, _ severity: DiagnosticSeverity, _ message: String, source: String? = nil) -> Diagnostic {
        let position = LSPPosition(line: line, character: 2)
        return Diagnostic(range: LSPRange(start: position, end: position), severity: severity, code: nil,
                          source: source, message: message, relatedInformation: nil)
    }

    func testDocumentItemsKeepLineAndSource() {
        let items = IssueItem.items(from: [diagnostic(4, .warning, "unused", source: "ruff")])
        XCTAssertEqual(items.count, 1)
        XCTAssertNil(items[0].path)
        XCTAssertEqual(items[0].line, 4)
        XCTAssertEqual(items[0].column, 2)
        XCTAssertEqual(items[0].source, "ruff")
        XCTAssertNil(items[0].fileName)
    }

    func testBuildItemsAreAbsoluteZeroBasedAndUnique() {
        let problems = [
            Problem(file: "src/a.swift", line: 12, column: 5, severity: .error, message: "boom"),
            Problem(file: "src/a.swift", line: 12, column: 5, severity: .error, message: "boom"),
            Problem(file: nil, line: 3, column: nil, severity: .error, message: "no file"),
            Problem(file: "/abs/b.c", line: 1, column: nil, severity: .info, message: "note"),
        ]
        let items = IssueItem.items(from: problems, workingDirectory: "/work", source: "swiftc")
        XCTAssertEqual(items.count, 2, "the duplicate and the problem without a file are left out")
        XCTAssertEqual(items[0].path, PackTooling.absolutePath("src/a.swift", relativeTo: "/work"))
        XCTAssertEqual(items[0].line, 11)
        XCTAssertEqual(items[0].column, 4)
        XCTAssertEqual(items[0].severity, .error)
        XCTAssertEqual(items[0].fileName, "a.swift")
        XCTAssertEqual(items[1].severity, .information)
        XCTAssertEqual(items[1].column, nil)
    }

    func testSeverityMapping() {
        XCTAssertEqual(DiagnosticSeverity(ProblemSeverity.error), .error)
        XCTAssertEqual(DiagnosticSeverity(ProblemSeverity.warning), .warning)
        XCTAssertEqual(DiagnosticSeverity(ProblemSeverity.info), .information)
        XCTAssertEqual(DiagnosticSeverity(ProblemSeverity.hint), .hint)
    }

    func testFilterBySeverityAndText() {
        let items = [
            IssueItem(path: "/w/a.swift", line: 5, column: nil, severity: .warning, message: "unused variable", source: "swiftc"),
            IssueItem(path: "/w/b.swift", line: 1, column: nil, severity: .error, message: "cannot find x", source: "swiftc"),
            IssueItem(path: nil, line: 2, column: nil, severity: .hint, message: "style", source: "ruff"),
        ]
        var filter = IssueFilter()
        XCTAssertTrue(filter.isDefault)
        XCTAssertEqual(filter.apply(items).map { $0.severity }, [.error, .warning, .hint], "most severe first")

        filter.severities = [.error]
        XCTAssertFalse(filter.isDefault)
        XCTAssertEqual(filter.apply(items).map { $0.message }, ["cannot find x"])

        filter = IssueFilter(severities: Set(DiagnosticSeverity.displayOrder), text: "A.SWIFT")
        XCTAssertEqual(filter.apply(items).map { $0.message }, ["unused variable"], "file names match, ignoring case")
        filter.text = "ruff"
        XCTAssertEqual(filter.apply(items).map { $0.message }, ["style"], "the source matches")
        filter.text = "nothing like this"
        XCTAssertTrue(filter.apply(items).isEmpty)
    }

    func testSortingByFileThenLineAndNoRepeatedRows() {
        let items = [
            IssueItem(path: "/w/b.swift", line: 9, column: nil, severity: .error, message: "e", source: nil),
            IssueItem(path: "/w/a.swift", line: 9, column: nil, severity: .error, message: "e", source: nil),
            IssueItem(path: "/w/a.swift", line: 2, column: nil, severity: .error, message: "e", source: nil),
            IssueItem(path: "/w/a.swift", line: 2, column: nil, severity: .error, message: "e", source: nil),
        ]
        let sorted = IssueFilter().apply(items)
        XCTAssertEqual(sorted.map { "\($0.path ?? ""):\($0.line)" }, ["/w/a.swift:2", "/w/a.swift:9", "/w/b.swift:9"])
    }
}

// MARK: - Pack linter

final class PackLintServiceTests: XCTestCase {
    func testDiagnosticsFromProblems() {
        let problems = [
            Problem(file: "/w/a.py", line: 3, column: 5, severity: .warning, message: "unused import"),
            Problem(file: "/w/a.py", line: 7, column: nil, severity: .error, message: "syntax error"),
        ]
        let diagnostics = PackLintService.diagnostics(from: problems, tool: "/opt/homebrew/bin/ruff")
        XCTAssertEqual(diagnostics.count, 2)
        XCTAssertEqual(diagnostics[0].range.start, LSPPosition(line: 2, character: 4))
        XCTAssertEqual(diagnostics[0].range.end, diagnostics[0].range.start, "a point; the editor widens it to the line")
        XCTAssertEqual(diagnostics[0].severity, .warning)
        XCTAssertEqual(diagnostics[0].source, "ruff", "the tool's file name, not its path")
        XCTAssertEqual(diagnostics[1].range.start, LSPPosition(line: 6, character: 0))
        XCTAssertEqual(diagnostics[1].severity, .error)
        XCTAssertEqual(diagnostics[1].message, "syntax error")
    }

    func testOnlyFileLintersWithAMatcherRunByThemselves() {
        var pack = LanguagePack(id: "demo", name: "Demo", extensions: ["demo"])
        XCTAssertFalse(PackLintService.canAutoLint(pack), "no linter")
        pack.lint = LanguagePack.Lint(cmd: "demolint", args: ["${file}"], matcher: nil)
        XCTAssertFalse(PackLintService.canAutoLint(pack), "no matcher")
        pack.lint = LanguagePack.Lint(cmd: "demolint", args: ["--all"], matcher: "^(?<msg>.*)$")
        XCTAssertFalse(PackLintService.canAutoLint(pack), "a project-wide linter doesn't name the file")
        pack.lint = LanguagePack.Lint(cmd: "demolint", args: ["--check", "${file}"], matcher: "^(?<msg>.*)$")
        XCTAssertTrue(PackLintService.canAutoLint(pack))
    }

    func testLintRunsTheLinterOfThePackAndReportsMissingTools() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("packlint-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let tool = directory.appendingPathComponent("demolint")
        try "#!/bin/sh\necho \"$1:2:3: warning: found it\"\n".write(to: tool, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)

        var pack = LanguagePack(id: "demo", name: "Demo", extensions: ["demo"])
        pack.lint = LanguagePack.Lint(cmd: tool.path, args: ["${file}"],
                                      matcher: "^(?<file>[^:\\n]+):(?<line>\\d+):(?<col>\\d+): (?<sev>\\w+): (?<msg>.*)$")
        let store = LanguagePackStore(packs: [pack])
        let probe = ToolProbe(extraDirectories: [], pathOverride: "")
        let file = directory.appendingPathComponent("a.demo").path

        guard case .diagnostics(let found, let name) = PackLintService.lint(file: file, workspace: directory.path, probe: probe, store: store) else {
            return XCTFail("the linter should have run")
        }
        XCTAssertEqual(name, tool.path)
        XCTAssertEqual(found.map { $0.message }, ["found it"])
        XCTAssertEqual(found.first?.range.start, LSPPosition(line: 1, character: 2))

        pack.lint = LanguagePack.Lint(cmd: "no-such-linter-xyz", args: ["${file}"], matcher: "^(?<msg>.*)$")
        guard case .missingTool(let missing, _) = PackLintService.lint(file: file, workspace: nil, probe: probe,
                                                                      store: LanguagePackStore(packs: [pack])) else {
            return XCTFail("the linter is not installed")
        }
        XCTAssertEqual(missing, "no-such-linter-xyz")

        guard case .notApplicable = PackLintService.lint(file: directory.appendingPathComponent("a.unknown").path,
                                                         workspace: nil, probe: probe, store: store) else {
            return XCTFail("a file without a pack is not linted")
        }
    }
}

// MARK: - Missing tools

final class MissingToolsPromptTests: XCTestCase {
    private func store() -> LanguagePackStore {
        var pack = LanguagePack(id: "demo", name: "Demo", extensions: ["demo"])
        var lsp = LanguagePack.LSP(cmd: "demo-ls")
        lsp.install = LanguagePack.Install(mac: "brew install demo-ls", linux: "brew install demo-ls")
        pack.lsp = lsp
        var format = LanguagePack.Format(cmd: "demofmt")
        format.install = LanguagePack.Install(mac: "download from example.org  (see docs)", linux: "download from example.org")
        pack.format = format
        pack.dap = LanguagePack.DAP(cmd: "demo-dap")
        return LanguagePackStore(packs: [pack, LanguagePack(id: "plain", name: "Plain", extensions: ["plain"])])
    }

    private let doctor = ToolchainDoctor(probe: ToolProbe(extraDirectories: [], pathOverride: ""))

    func testPromptListsMissingLanguageServerAndFormatterButNotTheDebugger() throws {
        let prompt = try XCTUnwrap(MissingToolsAdvisor.prompt(forFile: "/w/a.demo", store: store(), doctor: doctor, dismissed: []))
        XCTAssertEqual(prompt.packId, "demo")
        XCTAssertEqual(prompt.tools.map { $0.tool }, ["demo-ls", "demofmt"])
        XCTAssertEqual(prompt.toolList, "demo-ls and demofmt")
        XCTAssertEqual(prompt.message, "Demo works better with demo-ls and demofmt, which are not installed.")
        XCTAssertTrue(prompt.hasInstallCommand)
        XCTAssertEqual(prompt.copyText, "brew install demo-ls\n# demofmt: download from example.org")
    }

    func testSingleToolWording() {
        let row = ToolchainRow(packId: "demo", packName: "Demo", role: .linter, tool: "demolint")
        let prompt = MissingToolsPrompt(packId: "demo", packName: "Demo", tools: [row])
        XCTAssertEqual(prompt.message, "Demo works better with demolint, which is not installed.")
        XCTAssertFalse(prompt.canCopy, "no install hint")
        XCTAssertEqual(prompt.copyText, "")
    }

    func testNoPromptWhenNothingIsMissingOrDismissedOrNoPack() {
        XCTAssertNil(MissingToolsAdvisor.prompt(forFile: "/w/a.plain", store: store(), doctor: doctor, dismissed: []))
        XCTAssertNil(MissingToolsAdvisor.prompt(forFile: "/w/a.unknown", store: store(), doctor: doctor, dismissed: []))
        XCTAssertNil(MissingToolsAdvisor.prompt(forFile: "/w/a.demo", store: store(), doctor: doctor, dismissed: ["demo"]))
    }

    func testNoPromptWhenToolsAreInstalled() throws {
        let bin = FileManager.default.temporaryDirectory.appendingPathComponent("tools-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: bin) }
        for name in ["demo-ls", "demofmt"] {
            let url = bin.appendingPathComponent(name)
            try "#!/bin/sh\n".write(to: url, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        }
        let installed = ToolchainDoctor(probe: ToolProbe(extraDirectories: [], pathOverride: bin.path))
        XCTAssertNil(MissingToolsAdvisor.prompt(forFile: "/w/a.demo", store: store(), doctor: installed, dismissed: []))
    }

    func testNotNowIsRememberedForTheRunOfTheApp() {
        let id = "not-now-\(UUID().uuidString)"
        XCTAssertFalse(MissingToolsPromptStore.dismissedForNow().contains(id))
        MissingToolsPromptStore.dismissForNow(id)
        XCTAssertTrue(MissingToolsPromptStore.dismissedForNow().contains(id))
    }

    func testDismissedLanguagesAreRememberedUntilReset() {
        let defaults = UserDefaults(suiteName: "MissingToolsPromptTests")!
        defaults.removePersistentDomain(forName: "MissingToolsPromptTests")
        defer { defaults.removePersistentDomain(forName: "MissingToolsPromptTests") }
        XCTAssertTrue(MissingToolsPromptStore.dismissed(defaults: defaults).isEmpty)
        MissingToolsPromptStore.dismiss("python", defaults: defaults)
        MissingToolsPromptStore.dismiss("rust", defaults: defaults)
        MissingToolsPromptStore.dismiss("python", defaults: defaults)
        XCTAssertEqual(MissingToolsPromptStore.dismissed(defaults: defaults), ["python", "rust"])
        MissingToolsPromptStore.reset(defaults: defaults)
        XCTAssertTrue(MissingToolsPromptStore.dismissed(defaults: defaults).isEmpty)
    }
}

// MARK: - Languages settings

final class ToolchainFilterTests: XCTestCase {
    private let rows = [
        ToolchainRow(packId: "python", packName: "Python", role: .linter, tool: "ruff", foundName: "ruff", path: "/usr/bin/ruff"),
        ToolchainRow(packId: "python", packName: "Python", role: .languageServer, tool: "basedpyright-langserver"),
        ToolchainRow(packId: "rust", packName: "Rust", role: .formatter, tool: "rustfmt"),
    ]

    func testQueryMatchesLanguageToolAndRole() {
        XCTAssertEqual(ToolchainFilter.apply(rows, query: "", onlyMissing: false).count, 3)
        XCTAssertEqual(ToolchainFilter.apply(rows, query: "python", onlyMissing: false).count, 2)
        XCTAssertEqual(ToolchainFilter.apply(rows, query: "RUSTFMT", onlyMissing: false).map { $0.tool }, ["rustfmt"])
        XCTAssertEqual(ToolchainFilter.apply(rows, query: "language server", onlyMissing: false).map { $0.tool },
                       ["basedpyright-langserver"])
    }

    func testOnlyMissing() {
        XCTAssertEqual(ToolchainFilter.apply(rows, query: "", onlyMissing: true).map { $0.tool },
                       ["basedpyright-langserver", "rustfmt"])
        XCTAssertTrue(ToolchainFilter.apply(rows, query: "ruff", onlyMissing: true).isEmpty)
    }

    func testSummary() {
        XCTAssertEqual(ToolchainFilter.summary(rows), "1 of 3 tools installed")
        XCTAssertEqual(ToolchainFilter.summary([]), "0 of 0 tools installed")
    }

    func testLanguagesPaneKeepsTheOlderPanesRawValues() {
        XCTAssertEqual(SettingsWindow.Pane.accounts.rawValue, 6)
        XCTAssertEqual(SettingsWindow.Pane.languages.rawValue, 7)
    }
}

// MARK: - Test command

final class TestPlanTests: XCTestCase {
    private func project(_ files: [String: String]) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("testplan-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, content) in files {
            try content.write(to: folder.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        return folder
    }

    func testProjectTestRunnerComesFirst() throws {
        let swift = try project(["Package.swift": "// package\n"])
        defer { try? FileManager.default.removeItem(at: swift) }
        XCTAssertEqual(RunPlan.testPlan(workingDirectory: swift.path, activeFile: nil)?.summary, "swift test")
        XCTAssertEqual(RunPlan.testPlan(workingDirectory: swift.path, activeFile: swift.path + "/main.py")?.summary, "swift test")

        let cargo = try project(["Cargo.toml": "[package]\n"])
        defer { try? FileManager.default.removeItem(at: cargo) }
        XCTAssertEqual(RunPlan.testPlan(workingDirectory: cargo.path, activeFile: nil)?.summary, "cargo test")

        let node = try project(["package.json": "{\"scripts\": {\"test\": \"vitest\"}}", "pnpm-lock.yaml": ""])
        defer { try? FileManager.default.removeItem(at: node) }
        XCTAssertEqual(RunPlan.testPlan(workingDirectory: node.path, activeFile: nil)?.summary, "pnpm run test")
    }

    func testLanguagePackTestCommandIsTheFallback() throws {
        let folder = try project(["a.rs": "fn main() {}\n"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let plan = RunPlan.testPlan(workingDirectory: folder.path, activeFile: folder.path + "/a.rs")
        XCTAssertEqual(plan?.summary, "cargo test")
        XCTAssertEqual(plan?.workingDirectory, folder.path)
        XCTAssertNil(RunPlan.testPlan(workingDirectory: folder.path, activeFile: folder.path + "/notes.txt"))
        XCTAssertNil(RunPlan.testPlan(workingDirectory: folder.path, activeFile: nil))
    }

    func testCustomCommandWins() throws {
        let folder = try project(["Package.swift": "// package\n"])
        defer { try? FileManager.default.removeItem(at: folder) }
        XCTAssertEqual(RunPlan.testPlan(workingDirectory: folder.path, activeFile: nil, custom: " make check ")?.summary, "make check")
    }

    func testTestShortcutIsShiftCommandU() {
        XCTAssertEqual(AppShortcuts.test.display, "⇧⌘U")
        XCTAssertTrue(AppShortcuts.all.contains(AppShortcuts.test))
    }
}

// MARK: - Pack formatters

final class ExternalFormatterPackTests: XCTestCase {
    func testInPlacePackFormattersAreOnlyUsedWithoutABuiltInStdinFormatter() {
        XCTAssertEqual(ExternalFormatter.inPlacePack(forLanguage: "php")?.id, "php")
        XCTAssertNil(ExternalFormatter.inPlacePack(forLanguage: "ruby"), "rubocop has a built-in stdin definition")
        XCTAssertNil(ExternalFormatter.inPlacePack(forLanguage: "python"), "ruff reads stdin")
        XCTAssertNil(ExternalFormatter.inPlacePack(forLanguage: "plaintext"))
        XCTAssertNil(ExternalFormatter.inPlacePack(forLanguage: nil))
    }
}

// MARK: - Error Lens

final class ErrorLensTests: XCTestCase {
    private func diagnostic(_ severity: DiagnosticSeverity, _ message: String) -> Diagnostic {
        let position = LSPPosition(line: 0, character: 0)
        return Diagnostic(range: LSPRange(start: position, end: position), severity: severity, code: nil, source: nil,
                          message: message, relatedInformation: nil)
    }

    func testMostSevereProblemWinsAndOnlyItsFirstLineShows() throws {
        let lens = try XCTUnwrap(SyntaxTextView.errorLensText(for: [
            diagnostic(.warning, "unused variable"),
            diagnostic(.error, "  boom  \nsecond line"),
        ]))
        XCTAssertEqual(lens.severity, .error)
        XCTAssertEqual(lens.text, SyntaxTextView.errorLensGlyph(for: .error) + " boom")
    }

    func testNothingToShow() {
        XCTAssertNil(SyntaxTextView.errorLensText(for: []))
        XCTAssertNil(SyntaxTextView.errorLensText(for: [diagnostic(.error, "  \n ")]))
    }

    func testEverySeverityHasItsOwnGlyph() {
        let glyphs = DiagnosticSeverity.displayOrder.map { SyntaxTextView.errorLensGlyph(for: $0) }
        XCTAssertEqual(Set(glyphs).count, glyphs.count, "severity never depends on color alone")
    }
}
