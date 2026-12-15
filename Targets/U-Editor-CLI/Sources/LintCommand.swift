import ArgumentParser
import Foundation
import LanguageKit

/// `u-editor lint <file>…`: runs the linter named in each file's language pack and prints what it found as
/// `file:line:column: severity: message`.
struct LintCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "lint",
        abstract: "Check files with the linter of their language",
        discussion: """
        Runs the linter from the language pack (ruff, eslint, shellcheck, …) and prints its findings as \
        file:line:column: severity: message. Exit code 1 when a file has errors (or any finding with --strict), 2 when \
        the linter is not installed or the language has none.
        """
    )

    @Argument(help: "File(s) to check")
    var files: [String] = []

    @Option(name: .shortAndLong, help: "Language to use instead of detecting it (id, alias or extension)")
    var language: String?

    @Flag(name: .long, help: "Print JSON instead of text")
    var json: Bool = false

    @Flag(name: .long, help: "Fail on warnings too")
    var strict: Bool = false

    mutating func validate() throws {
        guard !files.isEmpty else { throw ValidationError("Give at least one file to check.") }
    }

    mutating func run() throws {
        let workspace = FileManager.default.currentDirectoryPath
        let asJSON = json || CLIRuntime.context.format == .json
        var status: Int32 = 0
        var records: [ToolingCLI.ProblemRecord] = []

        for path in files {
            let file = ToolingCLI.absolute(path, in: workspace)
            guard FileManager.default.fileExists(atPath: file) else {
                printErr("❌ File not found: \(path)")
                status = max(status, 2)
                continue
            }
            do {
                let pack = try ToolingCLI.pack(forFile: file, language: language)
                switch PackTooling.lint(file: file, pack: pack, workspace: workspace) {
                case .noLinter:
                    printErr("❌ No linter is defined for \(pack.name).")
                    status = max(status, 2)
                case .missingTool(_, let hint):
                    printErr("❌ \(hint)")
                    status = max(status, 2)
                case .failed(let tool, let message):
                    printErr("❌ \(tool) failed: \(message)")
                    status = max(status, 2)
                case .finished(let tool, let problems, _, _):
                    records += ToolingCLI.records(for: problems, file: file, tool: (tool as NSString).lastPathComponent)
                    if !asJSON {
                        for problem in problems { print(ToolingCLI.line(for: problem, file: file)) }
                    }
                    status = max(status, ToolingCLI.lintExitCode(for: problems, strict: strict))
                }
            } catch let error as CLIError {
                printErr("❌ \(error.errorDescription ?? "Unknown error")")
                status = max(status, error.exitCode())
            }
        }

        if asJSON {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let data = try? encoder.encode(records), let text = String(data: data, encoding: .utf8) { print(text) }
        }
        if status != 0 { throw ExitCode(status) }
    }
}
