import ArgumentParser
import Foundation
import LanguageKit

/// `u-editor run <file> [-- args]`: runs a file with the command from its language pack. `--build` and `--test`
/// run the pack's build and test commands instead.
struct RunCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "run",
        abstract: "Run, build or test a file with the command of its language",
        discussion: """
        Runs the pack's run command (python3 file.py, cargo run, …) in the file's folder. --build and --test run the \
        pack's build and test commands in the current folder. Arguments after -- are passed to the program. The exit \
        code is the program's; 2 when the language has no such command or its program is not installed.
        """
    )

    @Argument(help: "File to run")
    var file: String

    @Argument(help: "Arguments for the program (put them after --)")
    var arguments: [String] = []

    @Option(name: .shortAndLong, help: "Language to use instead of detecting it (id, alias or extension)")
    var language: String?

    @Flag(name: .long, help: "Run the build command instead")
    var build: Bool = false

    @Flag(name: .long, help: "Run the test command instead")
    var test: Bool = false

    @Flag(name: .long, help: "Print the command without running it")
    var dryRun: Bool = false

    mutating func validate() throws {
        if build && test { throw ValidationError("Use either --build or --test, not both.") }
    }

    mutating func run() throws {
        let workspace = FileManager.default.currentDirectoryPath
        let path = ToolingCLI.absolute(file, in: workspace)
        guard FileManager.default.fileExists(atPath: path) else {
            printErr("❌ File not found: \(file)")
            throw ExitCode(2)
        }
        let action: PackAction = build ? .build : (test ? .test : .run)
        let pack: LanguagePack
        do {
            pack = try ToolingCLI.pack(forFile: path, language: language)
        } catch let error as CLIError {
            printErr("❌ \(error.errorDescription ?? "Unknown error")")
            throw ExitCode(error.exitCode())
        }
        guard let plan = ToolingCLI.shellPlan(action, pack: pack, file: path, workspace: workspace, arguments: arguments) else {
            printErr("❌ \(pack.name) has no \(action.rawValue) command.")
            throw ExitCode(2)
        }
        if dryRun {
            print(plan.command)
            return
        }
        if let message = ToolingCLI.missingRuntimeMessage(for: pack, action: action) {
            printErr("❌ \(message)")
            throw ExitCode(2)
        }
        if CLIRuntime.isVerbose(local: false) { printErr("▶️ \(plan.command)") }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", plan.command]
        process.currentDirectoryURL = URL(fileURLWithPath: plan.directory, isDirectory: true)
        do {
            try process.run()
        } catch {
            printErr("❌ Couldn't start the program: \(error.localizedDescription)")
            throw ExitCode(2)
        }
        process.waitUntilExit()
        if process.terminationStatus != 0 { throw ExitCode(process.terminationStatus) }
    }
}
