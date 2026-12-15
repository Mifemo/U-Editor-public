import ArgumentParser
import Foundation
import LanguageKit

/// `u-editor doctor`: which of the tools the language packs use are installed.
struct DoctorCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "doctor",
        abstract: "Check which language tools are installed",
        discussion: """
        Lists the language servers, formatters, linters, debuggers and run commands the language packs use, with the \
        path where each was found or the command that installs it. Exit code 0 unless --strict is given and a tool is \
        missing (then 1).
        """
    )

    @Option(name: .shortAndLong, help: "Only this language (id, alias or file extension, e.g. python, py)")
    var language: String?

    @Flag(name: .long, help: "Only tools that are not installed")
    var missing: Bool = false

    @Flag(name: .long, help: "Print JSON instead of a table")
    var json: Bool = false

    @Flag(name: .long, help: "Exit with 1 when a tool is missing")
    var strict: Bool = false

    mutating func run() throws {
        do {
            let rows = try ToolingCLI.doctorRows(language: language, doctor: ToolchainDoctor())
            let shown = missing ? rows.filter { !$0.isInstalled } : rows
            if json || CLIRuntime.context.format == .json {
                print(ToolchainDoctor.json(rows: shown))
            } else {
                print(ToolchainDoctor.report(rows: rows, onlyMissing: missing))
            }
            if strict && rows.contains(where: { !$0.isInstalled }) { throw ExitCode(1) }
        } catch let error as CLIError {
            printErr("❌ \(error.errorDescription ?? "Unknown error")")
            if let suggestion = error.recoverySuggestion { printErr("   \(suggestion)") }
            throw ExitCode(error.exitCode())
        }
    }
}
