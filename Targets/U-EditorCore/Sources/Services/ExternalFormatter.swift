import Foundation
import LanguageKit

/// Language-aware formatting with the formatter installed for a language (ported from Xcode-Markdown's
/// CodeFormatter): swift-format / swiftformat, prettier, black / ruff, gofmt, rustfmt, clang-format, shfmt,
/// rubocop… The text goes in on stdin and comes back on stdout; nothing is written to disk.
enum ExternalFormatter {
    struct Tool {
        /// Candidate executables in order of preference, each with its arguments (`{file}` = the file name).
        let candidates: [(name: String, arguments: [String])]
    }

    /// The formatter of the language: the one in its language pack (`format` in the JSON, when it works on stdin and
    /// stdout) first, then the built-in definitions.
    static func tool(forLanguage languageId: String?) -> Tool? {
        let builtIn = builtInTool(forLanguage: languageId)
        guard let languageId,
              let format = LanguagePackStore.shared.pack(forLanguageId: languageId)?.format,
              !format.inPlace, !format.cmd.isEmpty else { return builtIn }
        // Pack arguments use task variables; `{file}` is this file's placeholder for the file name.
        let arguments = format.args.map {
            $0.replacingOccurrences(of: "${fileBase}", with: "{file}").replacingOccurrences(of: "${file}", with: "{file}")
        }
        var candidates: [(name: String, arguments: [String])] = [(name: format.cmd, arguments: arguments)]
        candidates.append(contentsOf: (builtIn?.candidates ?? []).filter { $0.name != format.cmd })
        return Tool(candidates: candidates)
    }

    /// The language pack whose formatter rewrites files instead of reading stdin (`inPlace` in its JSON: php, julia,
    /// nim, …) for a language without a built-in stdin formatter (those keep using it: it sees the project's config).
    /// `format` runs the pack's tool on a temporary copy of the text, see `PackTooling.format`.
    static func inPlacePack(forLanguage languageId: String?) -> LanguagePack? {
        guard let languageId, builtInTool(forLanguage: languageId) == nil,
              let pack = LanguagePackStore.shared.pack(forLanguageId: languageId),
              let format = pack.format, format.inPlace, !format.cmd.isEmpty else { return nil }
        return pack
    }

    /// The built-in formatter definitions per language id.
    private static func builtInTool(forLanguage languageId: String?) -> Tool? {
        switch languageId?.lowercased() ?? "" {
        case "swift":
            return Tool(candidates: [("swift-format", ["format"]), ("swiftformat", ["stdin", "--quiet"])])
        case "javascript", "js", "jsx", "typescript", "ts", "tsx", "json", "css", "scss", "less", "html", "htm",
             "markdown", "md", "yaml", "yml", "vue", "graphql":
            return Tool(candidates: [("prettier", ["--stdin-filepath", "{file}"])])
        case "python", "py":
            return Tool(candidates: [("ruff", ["format", "--stdin-filename", "{file}", "-"]), ("black", ["-q", "-"])])
        case "go":
            return Tool(candidates: [("gofmt", [])])
        case "rust", "rs":
            return Tool(candidates: [("rustfmt", ["--emit", "stdout", "--edition", "2021"])])
        case "c", "cpp", "c++", "objc", "objective-c", "objective-cpp", "h", "hpp", "java", "csharp", "cs", "proto":
            return Tool(candidates: [("clang-format", ["--assume-filename={file}"])])
        case "shell", "bash", "sh", "zsh":
            return Tool(candidates: [("shfmt", ["-"])])
        case "ruby", "rb":
            return Tool(candidates: [("rubocop", ["-a", "--stdin", "{file}", "--stderr", "--format", "quiet"])])
        case "kotlin", "kt":
            return Tool(candidates: [("ktlint", ["--format", "--stdin", "--log-level=none"])])
        case "lua":
            return Tool(candidates: [("stylua", ["-"])])
        case "dart":
            return Tool(candidates: [("dart", ["format", "--output=show"])])
        case "elixir", "ex", "exs":
            return Tool(candidates: [("mix", ["format", "-"])])
        case "sql":
            return Tool(candidates: [("sql-formatter", [])])
        case "toml":
            return Tool(candidates: [("taplo", ["format", "-"])])
        case "terraform", "tf":
            return Tool(candidates: [("terraform", ["fmt", "-"])])
        default:
            return nil
        }
    }

    /// Folders searched besides PATH (apps started from the Finder get a minimal PATH).
    static let extraSearchPaths = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin",
                                   NSHomeDirectory() + "/.cargo/bin", NSHomeDirectory() + "/go/bin",
                                   NSHomeDirectory() + "/.local/bin", NSHomeDirectory() + "/.npm-global/bin",
                                   "/opt/local/bin"]

    static func locate(_ name: String) -> String? {
        let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
        let folders = path.split(separator: ":").map(String.init) + extraSearchPaths
        for folder in folders {
            let candidate = (folder as NSString).appendingPathComponent(name)
            if FileManager.default.isExecutableFile(atPath: candidate) { return candidate }
        }
        return nil
    }

    /// The installed formatter for the language: (display name, executable, arguments).
    static func installedFormatter(forLanguage languageId: String?, fileName: String) -> (name: String, path: String, arguments: [String])? {
        if let format = inPlacePack(forLanguage: languageId)?.format, let path = ToolProbe.shared.find(format.cmd) {
            return (format.cmd, path, format.args)
        }
        guard let tool = tool(forLanguage: languageId) else { return nil }
        for candidate in tool.candidates {
            if let path = locate(candidate.name) {
                let arguments = candidate.arguments.map { $0.replacingOccurrences(of: "{file}", with: fileName) }
                return (candidate.name, path, arguments)
            }
        }
        return nil
    }

    enum FormatterError: LocalizedError {
        case failed(tool: String, message: String)
        var errorDescription: String? {
            switch self {
            case .failed(let tool, let message): return "\(tool) failed: \(message)"
            }
        }
    }

    /// Formats `text` with the installed formatter. Returns nil when no formatter is installed for the language.
    /// `directory` is the working directory (so project config files like .prettierrc / .swift-format apply).
    static func format(_ text: String, languageId: String?, fileName: String, directory: String?) async throws -> (tool: String, text: String)? {
        // A pack formatter that rewrites files works on a temporary copy, so the document is never touched on disk.
        if let pack = inPlacePack(forLanguage: languageId), let command = pack.format?.cmd,
           ToolProbe.shared.isInstalled(command) {
            let path = (directory ?? NSTemporaryDirectory()) + "/" + fileName
            let outcome = await Task.detached(priority: .userInitiated) {
                PackTooling.format(text: text, file: path, pack: pack, workspace: directory)
            }.value
            switch outcome {
            case .formatted(let tool, let formatted): return (tool, formatted)
            case .failed(let tool, let message): throw FormatterError.failed(tool: tool, message: message)
            case .noFormatter, .missingTool: return nil
            }
        }
        guard let formatter = installedFormatter(forLanguage: languageId, fileName: fileName) else { return nil }
        let output = try await run(formatter.path, arguments: formatter.arguments, input: text, directory: directory, tool: formatter.name)
        return (formatter.name, output)
    }

    /// Formatters whose exit code 1 means "formatted, but unfixable issues remain".
    static let remainingIssuesExitOne: Set<String> = ["rubocop", "ktlint"]

    /// Writing to a pipe whose reader has exited must fail with EPIPE instead of killing the app.
    private static let ignoreBrokenPipes: Void = {
        _ = signal(SIGPIPE, SIG_IGN)
    }()

    /// Runs a process with `input` on stdin; stdout is the result. Pipes are serviced on separate threads, so large
    /// texts cannot deadlock.
    static func run(_ executable: String, arguments: [String], input: String, directory: String?, tool: String,
                    timeout: TimeInterval = 20) async throws -> String {
        _ = ignoreBrokenPipes
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: executable)
                process.arguments = arguments
                if let directory { process.currentDirectoryURL = URL(fileURLWithPath: directory) }
                var environment = ProcessInfo.processInfo.environment
                environment["PATH"] = ((environment["PATH"] ?? "") + ":" + extraSearchPaths.joined(separator: ":"))
                process.environment = environment
                let stdin = Pipe()
                let stdout = Pipe()
                let stderr = Pipe()
                process.standardInput = stdin
                process.standardOutput = stdout
                process.standardError = stderr
                do {
                    try process.run()
                } catch {
                    continuation.resume(throwing: FormatterError.failed(tool: tool, message: error.localizedDescription))
                    return
                }
                let group = DispatchGroup()
                var outputData = Data()
                var errorData = Data()
                group.enter()
                DispatchQueue.global().async {
                    outputData = stdout.fileHandleForReading.readDataToEndOfFile()
                    group.leave()
                }
                group.enter()
                DispatchQueue.global().async {
                    errorData = stderr.fileHandleForReading.readDataToEndOfFile()
                    group.leave()
                }
                DispatchQueue.global().async {
                    // A formatter that exits without reading its input must not take the app down: SIGPIPE is
                    // ignored and the throwing write reports EPIPE as an error instead of raising an exception.
                    try? stdin.fileHandleForWriting.write(contentsOf: Data(input.utf8))
                    try? stdin.fileHandleForWriting.close()
                }
                if group.wait(timeout: .now() + timeout) == .timedOut {
                    process.terminate()
                    continuation.resume(throwing: FormatterError.failed(tool: tool, message: "timed out"))
                    return
                }
                process.waitUntilExit()
                let output = String(decoding: outputData, as: UTF8.self)
                let status = process.terminationStatus
                // rubocop and ktlint exit with 1 when issues they cannot fix remain, but still print the fixed text.
                let fixedWithRemainingIssues = status == 1 && remainingIssuesExitOne.contains(tool) && !output.isEmpty
                guard status == 0 || fixedWithRemainingIssues else {
                    let message = String(decoding: errorData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                    continuation.resume(throwing: FormatterError.failed(
                        tool: tool, message: message.isEmpty ? "exit code \(status)" : message))
                    return
                }
                // An empty answer for a non-empty text would replace the whole document with nothing.
                if output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                   !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    continuation.resume(throwing: FormatterError.failed(tool: tool, message: "returned no text"))
                    return
                }
                continuation.resume(returning: output)
            }
        }
    }
}
