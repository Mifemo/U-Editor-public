import Foundation
import LanguageKit

/// The parts of `u-editor run | fmt | lint | doctor` that don't touch the terminal: finding the language pack, building
/// the command line to run, and writing problems the way compilers do. Kept apart from the commands so they can be
/// tested.
enum ToolingCLI {
    // MARK: Language packs

    /// The pack named by `name`: an id, an alias or a file extension (`python`, `py`, `.rs`).
    static func pack(named name: String, store: LanguagePackStore = LanguagePackStore.shared) -> LanguagePack? {
        store.pack(forLanguageId: name.trimmingCharacters(in: .whitespaces))
    }

    /// The pack for a file: the one named with `--language`, else the one its name, extension or `#!` line selects.
    static func pack(forFile path: String, language: String?,
                     store: LanguagePackStore = LanguagePackStore.shared) throws -> LanguagePack {
        if let language {
            guard let named = pack(named: language, store: store) else {
                throw CLIError.unsupportedLanguage(language: language)
            }
            return named
        }
        var firstLine: String?
        if let handle = FileHandle(forReadingAtPath: path) {
            let head = handle.readData(ofLength: 200)
            handle.closeFile()
            firstLine = String(decoding: head, as: UTF8.self).components(separatedBy: "\n").first
        }
        guard let detected = store.pack(forPath: path, firstLine: firstLine) else {
            let ext = (path as NSString).pathExtension
            throw CLIError.unsupportedLanguage(language: ext.isEmpty ? (path as NSString).lastPathComponent : ext)
        }
        return detected
    }

    /// `path` made absolute against the current folder.
    static func absolute(_ path: String, in directory: String = FileManager.default.currentDirectoryPath) -> String {
        PackTooling.absolutePath(path, relativeTo: directory)
    }

    // MARK: Doctor

    /// The tool rows for `u-editor doctor`: every language, or the one named with `--language`.
    static func doctorRows(language: String?, doctor: ToolchainDoctor,
                           store: LanguagePackStore = LanguagePackStore.shared) throws -> [ToolchainRow] {
        guard let language else { return doctor.rows(in: store) }
        guard let named = pack(named: language, store: store) else {
            throw CLIError.unsupportedLanguage(language: language)
        }
        return doctor.rows(for: named)
    }

    // MARK: Problems

    /// A problem as compilers print it: `file:line:column: severity: message`.
    static func line(for problem: Problem, file: String? = nil) -> String {
        var text = problem.file ?? file ?? "-"
        text += ":\(problem.line)"
        if let column = problem.column { text += ":\(column)" }
        return text + ": \(problem.severity.rawValue): \(problem.message)"
    }

    /// One problem in the JSON output of `lint`.
    struct ProblemRecord: Encodable, Equatable {
        let file: String
        let line: Int
        let column: Int?
        let severity: String
        let message: String
        let tool: String
    }

    static func records(for problems: [Problem], file: String, tool: String) -> [ProblemRecord] {
        problems.map {
            ProblemRecord(file: $0.file ?? file, line: $0.line, column: $0.column, severity: $0.severity.rawValue,
                          message: $0.message, tool: tool)
        }
    }

    /// The exit status for what the linters found: 1 when a problem is an error (any problem with `strict`), else 0.
    static func lintExitCode(for problems: [Problem], strict: Bool) -> Int32 {
        if problems.contains(where: { $0.severity == .error }) { return 1 }
        return strict && !problems.isEmpty ? 1 : 0
    }

    // MARK: Run, build and test

    /// What `u-editor run` executes: a shell line and the folder to run it in.
    struct ShellPlan: Equatable {
        let command: String
        let directory: String
    }

    /// The command line of the pack's `run`, `build` or `test` for `file`, with `arguments` (quoted) appended for
    /// `run`. A file is run in its own folder with its bare name (as the editor does); build and test run in
    /// `workspace`. Nil when the pack has no such command.
    static func shellPlan(_ action: PackAction, pack: LanguagePack, file: String, workspace: String,
                          arguments: [String]) -> ShellPlan? {
        let variables = TaskVariables(file: file, workspace: workspace)
        let relative = action == .run
        guard var command = PackTooling.shellCommand(action, pack: pack, variables: variables,
                                                     fileRelativeToDirectory: relative) else { return nil }
        if action == .run && !arguments.isEmpty {
            command += " " + arguments.map { TaskVariables.shellQuote($0) }.joined(separator: " ")
        }
        let directory = relative ? (file as NSString).deletingLastPathComponent : workspace
        return ShellPlan(command: command, directory: directory.isEmpty ? workspace : directory)
    }

    /// The message when the program a command starts with is not installed, or nil when it is (or can't be told).
    static func missingRuntimeMessage(for pack: LanguagePack, action: PackAction, probe: ToolProbe = ToolProbe.shared) -> String? {
        guard let tool = ToolchainDoctor.runtimeTool(in: action.template(in: pack)), !probe.isInstalled(tool) else { return nil }
        return "\(tool) is not installed (needed to \(action.rawValue) \(pack.name) files)."
    }
}
