/// Immutable snapshot of the global CLI options (`--verbose`, `--quiet`, `--format`, `--enable-batch`,
/// `--batch-concurrency`) given *before* the subcommand name.
struct CLIContext: Sendable {
    let verbose: Bool
    let quiet: Bool
    let format: OutputFormat
    /// The `--format` value as written (also `tree` / `debug`, which only `parse` understands).
    var formatName: String = "plaintext"
    let enableBatch: Bool
    let batchConcurrency: Int

    /// Context used when no global option was parsed (e.g. in unit tests).
    static let `default` = CLIContext(verbose: false, quiet: false, format: .plaintext, formatName: "plaintext",
                                       enableBatch: false, batchConcurrency: 4)
}

/// Process-wide access to the global options.
///
/// ArgumentParser does not hand a parent command's options to its subcommands. `UEditorCLI.validate()`
/// runs before the selected subcommand and stores the parsed options here; subcommands combine them with
/// their own local flags. The CLI is a short-lived single-threaded entry point, so a plain static is safe.
enum CLIRuntime {
    static var context = CLIContext.default

    /// Verbose if either the global or the local flag is set, unless `--quiet` is active.
    static func isVerbose(local: Bool) -> Bool {
        (local || context.verbose) && !context.quiet
    }
}
