import Foundation
import LanguageKit

/// Runs the linter named in a language pack on the saved file and turns what it prints into editor diagnostics
/// (underlines, gutter, status bar, Issues). Only linters that take the file name run by themselves; a project-wide
/// linter (clippy, golangci-lint) would check the whole project after every save.
enum PackLintService {
    /// A linter that takes too long is stopped.
    static let timeout: TimeInterval = 20

    /// True when the pack's linter can run on one file after each save: it names the file and has a matcher.
    static func canAutoLint(_ pack: LanguagePack) -> Bool {
        guard let lint = pack.lint, !lint.cmd.isEmpty, lint.matcher != nil else { return false }
        return lint.args.contains { $0.contains("${file}") }
    }

    /// What a lint run produced for the editor.
    enum Outcome {
        case diagnostics([Diagnostic], tool: String)
        case missingTool(tool: String, hint: String)
        case failed(tool: String, message: String)
        case notApplicable
    }

    /// Lints `file` with the linter of its language pack. Blocks until the tool ends: call it off the main thread.
    static func lint(file: String, workspace: String?, probe: ToolProbe,
                     store: LanguagePackStore = LanguagePackStore.shared) -> Outcome {
        guard let pack = store.pack(forPath: file), canAutoLint(pack) else { return .notApplicable }
        switch PackTooling.lint(file: file, pack: pack, workspace: workspace, probe: probe, timeout: timeout) {
        case .noLinter:
            return .notApplicable
        case .missingTool(let tool, let hint):
            return .missingTool(tool: tool, hint: hint)
        case .failed(let tool, let message):
            return .failed(tool: tool, message: message)
        case .finished(let tool, let problems, _, _):
            return .diagnostics(diagnostics(from: problems, tool: tool), tool: tool)
        }
    }

    /// The problems as editor diagnostics. A problem with a column gets a point range there (the editor widens it
    /// to the end of the line); `tool` becomes the diagnostic's source.
    static func diagnostics(from problems: [Problem], tool: String) -> [Diagnostic] {
        let source = (tool as NSString).lastPathComponent
        return problems.map { problem in
            let line = max(problem.line - 1, 0)
            let character = max((problem.column ?? 1) - 1, 0)
            let position = LSPPosition(line: line, character: character)
            return Diagnostic(range: LSPRange(start: position, end: position),
                              severity: DiagnosticSeverity(problem.severity),
                              code: nil,
                              source: source,
                              message: problem.message,
                              relatedInformation: nil)
        }
    }
}
