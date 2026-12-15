import ArgumentParser

/// Root command of the `u-editor` CLI.
///
/// Subcommands: `build`, `format`, `scaffold`, `export` (the default when none is given), `parse`, and the
/// language-pack tools `run`, `fmt`, `lint` and `doctor`.
///
/// Global options (`--verbose`, `--format`, `--quiet`, `--enable-batch`, `--batch-concurrency`) are parsed
/// when written *before* the subcommand. `validate()` publishes them via `CLIRuntime`, and each subcommand
/// merges them with its own local flags (`--quiet` wins over `--verbose`; `--format json` switches `parse`
/// and `build` to JSON output).
///
/// The type is the `@main` entry point (this file must not be called `main.swift`): only then does ArgumentParser
/// run the async `main()`, which `format` and `export` need. Called from top-level code in `main.swift`, the
/// synchronous `main()` was chosen and refused to run an async root command.
@main
struct UEditorCLI: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: CLIConstants.NAME,
        abstract: "U-Editor Command-Line Interface - Advanced text editing and document processing",
        version: CLIConstants.VERSION,
        subcommands: [
            BuildCommand.self,
            FormatCommand.self,
            ScaffoldCommand.self,
            ExportCommand.self,
            ConvertCommand.self,
            ParseCommand.self,
            RunCommand.self,
            FmtCommand.self,
            LintCommand.self,
            DoctorCommand.self,
        ], defaultSubcommand: ExportCommand.self
    )
    
    // MARK: - Global Options
    
    @Flag(name: .long, help: "Enable verbose output")
    var verbose: Bool = false
    
    // A plain string: `parse` has its own `--format tree|json|debug`, and ArgumentParser also offers this
    // parent option after the subcommand name, so an enum here rejected `parse file.md --format tree`.
    @Option(
        name: .long,
        help: "Output format: json, plaintext, or ansi (parse also accepts tree and debug)"
    )
    var format: String = "plaintext"
    
    @Flag(name: .long, help: "Suppress non-error output")
    var quiet: Bool = false
    
    @Flag(name: .long, help: "Enable batch operations mode for processing multiple files concurrently")
    var enableBatch: Bool = false
    
    @Option(
        name: .long,
        help: "Maximum concurrent batch operations (1-16, default: 4)"
    )
    var batchConcurrency: Int = 4
    
    /// Publishes the parsed global options to subcommands (called by ArgumentParser before `run()`).
    mutating func validate() throws {
        let allowed = ["json", "plaintext", "ansi", "tree", "debug"]
        guard allowed.contains(format.lowercased()) else {
            throw ValidationError("Unknown format '\(format)'. Use one of: \(allowed.joined(separator: ", ")).")
        }
        CLIRuntime.context = makeContext()
    }

    /// Builds a `CLIContext` from the parsed global options, clamping batch concurrency to 1...16.
    func makeContext() -> CLIContext {
        CLIContext(
            verbose: verbose,
            quiet: quiet,
            format: OutputFormat(rawValue: format.lowercased()) ?? .plaintext,
            formatName: format.lowercased(),
            enableBatch: enableBatch,
            batchConcurrency: max(1, min(16, batchConcurrency))
        )
    }
}
