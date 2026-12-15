import ArgumentParser
import Foundation
import LanguageKit

/// `u-editor fmt <file>…`: formats files with the formatter named in their language pack (ruff, prettier, gofmt, …).
/// Not to be confused with `format`, the built-in whitespace formatter.
struct FmtCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "fmt",
        abstract: "Format files with the formatter of their language",
        discussion: """
        Runs the formatter from the language pack. With one file the formatted text is printed; --write rewrites the \
        files and --check only reports files that would change (exit code 1). Without files the text is read from \
        stdin (then --language is required). Exit code 2 when the formatter is not installed or fails.
        """
    )

    @Argument(help: "File(s) to format (reads stdin if none)")
    var files: [String] = []

    @Option(name: .shortAndLong, help: "Language to use instead of detecting it (id, alias or extension)")
    var language: String?

    @Flag(name: .shortAndLong, help: "Rewrite the files")
    var write: Bool = false

    @Flag(name: .shortAndLong, help: "List files that would change and exit with 1; write nothing")
    var check: Bool = false

    mutating func validate() throws {
        if files.isEmpty && language == nil {
            throw ValidationError("Give a file, or --language to format text from stdin.")
        }
        if write && check { throw ValidationError("Use either --write or --check, not both.") }
        if files.isEmpty && write { throw ValidationError("--write needs files.") }
        if files.count > 1 && !write && !check {
            throw ValidationError("With several files, use --write or --check.")
        }
    }

    mutating func run() throws {
        let workspace = FileManager.default.currentDirectoryPath
        var status: Int32 = 0

        if files.isEmpty {
            let data = FileHandle.standardInput.readDataToEndOfFile()
            let text = String(decoding: data, as: UTF8.self)
            do {
                let pack = try ToolingCLI.pack(forFile: "stdin", language: language)
                let name = "stdin." + (pack.extensions.first ?? "txt")
                let outcome = PackTooling.format(text: text, file: ToolingCLI.absolute(name, in: workspace),
                                                 pack: pack, workspace: workspace)
                status = handle(outcome, original: text, label: "stdin", path: nil)
            } catch let error as CLIError {
                printErr("❌ \(error.errorDescription ?? "Unknown error")")
                status = error.exitCode()
            }
        } else {
            for path in files {
                let file = ToolingCLI.absolute(path, in: workspace)
                guard let text = try? String(contentsOfFile: file, encoding: .utf8) else {
                    printErr("❌ Can't read \(path) as UTF-8 text.")
                    status = max(status, 2)
                    continue
                }
                do {
                    let pack = try ToolingCLI.pack(forFile: file, language: language)
                    let outcome = PackTooling.format(text: text, file: file, pack: pack, workspace: workspace)
                    status = max(status, handle(outcome, original: text, label: path, path: file))
                } catch let error as CLIError {
                    printErr("❌ \(error.errorDescription ?? "Unknown error")")
                    status = max(status, error.exitCode())
                }
            }
        }
        if status != 0 { throw ExitCode(status) }
    }

    /// Reports one result and returns the exit status for it.
    private func handle(_ outcome: FormatOutcome, original: String, label: String, path: String?) -> Int32 {
        switch outcome {
        case .noFormatter:
            printErr("❌ No formatter is defined for \(label).")
            return 2
        case .missingTool(_, let hint):
            printErr("❌ \(hint)")
            return 2
        case .failed(let tool, let message):
            printErr("❌ \(tool) failed on \(label): \(message)")
            return 2
        case .formatted(_, let text):
            let changed = text != original
            if check {
                if changed { print("would reformat \(label)") }
                return changed ? 1 : 0
            }
            if write, let path {
                if changed {
                    do {
                        try text.write(toFile: path, atomically: true, encoding: .utf8)
                    } catch {
                        printErr("❌ Can't write \(label): \(error.localizedDescription)")
                        return 2
                    }
                    if !CLIRuntime.context.quiet { print("formatted \(label)") }
                }
                return 0
            }
            print(text, terminator: "")
            return 0
        }
    }
}
