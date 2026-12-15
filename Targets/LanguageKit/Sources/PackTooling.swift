import Foundation

// MARK: - Run, build and test

/// The commands a language pack can define for a file or project.
public enum PackAction: String, Sendable, CaseIterable, Equatable {
    case run, build, test

    /// The pack's command line template for this action (task variables allowed).
    public func template(in pack: LanguagePack) -> String? {
        switch self {
        case .run: return pack.run
        case .build: return pack.build
        case .test: return pack.test
        }
    }
}

// MARK: - Lint

/// A resolved external command: the executable's absolute path, its arguments with the task variables expanded,
/// and the folder to run in.
public struct ToolInvocation: Sendable, Equatable {
    /// The tool's name as the pack gives it.
    public var tool: String
    public var executable: String
    public var arguments: [String]
    public var workingDirectory: String

    public init(tool: String, executable: String, arguments: [String], workingDirectory: String) {
        self.tool = tool
        self.executable = executable
        self.arguments = arguments
        self.workingDirectory = workingDirectory
    }
}

/// Whether a pack's linter can run for a file.
public enum LintSetup: Sendable, Equatable {
    case ready(ToolInvocation)
    case missingTool(tool: String, hint: String)
    /// The pack has no linter.
    case noLinter
}

/// What running a pack's linter produced.
public enum LintOutcome: Sendable, Equatable {
    case noLinter
    case missingTool(tool: String, hint: String)
    /// The tool could not be started, or ran out of time.
    case failed(tool: String, message: String)
    /// The tool ran. A non-zero exit code is normal when it found problems.
    case finished(tool: String, problems: [Problem], exitCode: Int32, output: String)

    /// The problems found; empty unless the tool ran.
    public var problems: [Problem] {
        if case .finished(_, let problems, _, _) = self { return problems }
        return []
    }
}

/// Builds and runs the commands of language packs (shared by the app and the `u-editor` command line).
public enum PackTooling {
    /// The `run`, `build` or `test` line of `pack` with the task variables expanded and quoted for a POSIX shell, or
    /// nil when the pack defines none. With `fileRelativeToDirectory`, `${file}` is the bare file name, for commands
    /// run in the file's folder.
    public static func shellCommand(_ action: PackAction, pack: LanguagePack, variables: TaskVariables,
                                    fileRelativeToDirectory: Bool = false) -> String? {
        guard let template = action.template(in: pack)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !template.isEmpty else { return nil }
        return variables.expandForShell(template, fileRelativeToDirectory: fileRelativeToDirectory)
    }

    /// The linter of `pack` for `file`: its executable (searched with `probe`), arguments and working folder (the
    /// workspace, else the file's folder).
    public static func lintSetup(pack: LanguagePack, file: String, workspace: String?,
                                 probe: ToolProbe = ToolProbe.shared) -> LintSetup {
        guard let lint = pack.lint, !lint.cmd.isEmpty else { return .noLinter }
        guard let executable = probe.find(lint.cmd) else {
            return .missingTool(tool: lint.cmd, hint: ToolProbe.installHint(tool: lint.cmd, install: lint.install))
        }
        let variables = TaskVariables(file: file, workspace: workspace)
        let folder = (workspace?.isEmpty == false ? workspace : nil) ?? TaskVariables.directory(of: file)
        return .ready(ToolInvocation(tool: lint.cmd, executable: executable, arguments: variables.expand(lint.args),
                                     workingDirectory: folder))
    }

    /// Runs the pack's linter on `file` and returns the problems it reports. Output is read with the pack's
    /// `matcher` (the built-in compiler formats when it has none). Problem files are made absolute; with
    /// `onlyThisFile`, problems in other files (a project-wide linter such as clippy) are dropped. Blocks until the
    /// tool ends or `timeout` passes, so call it off the main thread.
    public static func lint(file: String, pack: LanguagePack, workspace: String?,
                            probe: ToolProbe = ToolProbe.shared, timeout: TimeInterval = 30,
                            onlyThisFile: Bool = true) -> LintOutcome {
        switch lintSetup(pack: pack, file: file, workspace: workspace, probe: probe) {
        case .noLinter:
            return .noLinter
        case .missingTool(let tool, let hint):
            return .missingTool(tool: tool, hint: hint)
        case .ready(let invocation):
            let result = ToolRunner.run(executable: invocation.executable, arguments: invocation.arguments,
                                        workingDirectory: invocation.workingDirectory, timeout: timeout)
            if let message = result.launchError { return .failed(tool: invocation.tool, message: message) }
            if result.timedOut {
                return .failed(tool: invocation.tool, message: "\(invocation.tool) did not finish in \(Int(timeout)) seconds.")
            }
            let matchers = ProblemMatcher(lint: pack.lint).map { [$0] }
            let parsed = BuildOutput.parse(result.combinedOutput, using: matchers)
            let problems = attribute(parsed, to: file, workingDirectory: invocation.workingDirectory,
                                     onlyThisFile: onlyThisFile)
            return .finished(tool: invocation.tool, problems: problems, exitCode: result.exitCode,
                             output: result.combinedOutput)
        }
    }

    /// Gives every problem an absolute file (a problem without one belongs to `target`); with `onlyTarget`, keeps
    /// only the problems in `target`.
    public static func attribute(_ problems: [Problem], to target: String, workingDirectory: String,
                                 onlyThisFile onlyTarget: Bool) -> [Problem] {
        let targetPath = absolutePath(target, relativeTo: workingDirectory)
        let targetFolder = TaskVariables.directory(of: targetPath)
        var result: [Problem] = []
        for var problem in problems {
            guard let file = problem.file, !file.isEmpty else {
                problem.file = targetPath
                result.append(problem)
                continue
            }
            var path = absolutePath(file, relativeTo: workingDirectory)
            // Some tools print names relative to the checked file's folder.
            if path != targetPath, !file.hasPrefix("/"), absolutePath(file, relativeTo: targetFolder) == targetPath {
                path = targetPath
            }
            if onlyTarget && path != targetPath { continue }
            problem.file = path
            result.append(problem)
        }
        return result
    }

    /// `path` made absolute against `directory`, with `~`, `.` and `..` resolved.
    public static func absolutePath(_ path: String, relativeTo directory: String) -> String {
        var expanded = path
        if expanded.hasPrefix("~") { expanded = NSHomeDirectory() + String(expanded.dropFirst()) }
        if !expanded.hasPrefix("/") {
            expanded = (directory.hasSuffix("/") ? directory : directory + "/") + expanded
        }
        return URL(fileURLWithPath: expanded).standardizedFileURL.resolvingSymlinksInPath().path
    }
}

// MARK: - Format

/// What running a pack's formatter produced.
public enum FormatOutcome: Sendable, Equatable {
    case noFormatter
    case missingTool(tool: String, hint: String)
    /// The tool could not be started, ran out of time, failed, or returned no text for a non-empty file.
    case failed(tool: String, message: String)
    case formatted(tool: String, text: String)
}

extension PackTooling {
    /// Formats `text` (the content of `file`) with the formatter of `pack`. A formatter that reads stdin and writes
    /// stdout gets the text on stdin; one that rewrites files (`inPlace`) gets a copy of the text in a temporary
    /// folder, and the rewritten copy is read back, so the real file is never touched. `${file}` is the real path for
    /// the first kind (tools look up their configuration from it) and the copy's for the second. Blocks until the tool
    /// ends or `timeout` passes: call it off the main thread.
    public static func format(text: String, file: String, pack: LanguagePack, workspace: String?,
                              probe: ToolProbe = ToolProbe.shared, timeout: TimeInterval = 30) -> FormatOutcome {
        runFormatter(pack.format, text: text, file: file, workspace: workspace, probe: probe, timeout: timeout)
    }

    /// Applies the pack's optional `fix` command (auto-fixer, e.g. `ruff check --fix`) to `text` the same way
    /// `format` runs a formatter. `.noFormatter` means the pack has no fixer. Call off the main thread.
    public static func fix(text: String, file: String, pack: LanguagePack, workspace: String?,
                           probe: ToolProbe = ToolProbe.shared, timeout: TimeInterval = 30) -> FormatOutcome {
        runFormatter(pack.fix, text: text, file: file, workspace: workspace, probe: probe, timeout: timeout)
    }

    private static func runFormatter(_ tool: LanguagePack.Format?, text: String, file: String, workspace: String?,
                                     probe: ToolProbe, timeout: TimeInterval) -> FormatOutcome {
        guard let format = tool, !format.cmd.isEmpty else { return .noFormatter }
        guard let executable = probe.find(format.cmd) else {
            return .missingTool(tool: format.cmd, hint: ToolProbe.installHint(tool: format.cmd, install: format.install))
        }
        let folder = (workspace?.isEmpty == false ? workspace : nil) ?? TaskVariables.directory(of: file)
        if format.inPlace {
            return formatInPlace(text: text, file: file, format: format, executable: executable, workspace: workspace,
                                 timeout: timeout)
        }
        let variables = TaskVariables(file: file, workspace: workspace)
        let result = ToolRunner.run(executable: executable, arguments: variables.expand(format.args),
                                    workingDirectory: folder, input: text, timeout: timeout)
        if let failure = failure(of: result, tool: format.cmd, timeout: timeout) { return failure }
        if result.exitCode != 0 {
            return .failed(tool: format.cmd, message: errorMessage(of: result))
        }
        return resultText(result.stdout, original: text, tool: format.cmd)
    }

    private static func formatInPlace(text: String, file: String, format: LanguagePack.Format, executable: String,
                                      workspace: String?, timeout: TimeInterval) -> FormatOutcome {
        let directory = NSTemporaryDirectory() + "u-editor-format-" + UUID().uuidString
        let copy = directory + "/" + TaskVariables.lastComponent(file)
        do {
            try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
            try text.write(toFile: copy, atomically: false, encoding: .utf8)
        } catch {
            return .failed(tool: format.cmd, message: "Could not prepare a temporary copy: \(error.localizedDescription)")
        }
        defer { try? FileManager.default.removeItem(atPath: directory) }
        let variables = TaskVariables(file: copy, workspace: workspace)
        let folder = (workspace?.isEmpty == false ? workspace : nil) ?? directory
        let result = ToolRunner.run(executable: executable, arguments: variables.expand(format.args),
                                    workingDirectory: folder, timeout: timeout)
        if let failure = failure(of: result, tool: format.cmd, timeout: timeout) { return failure }
        guard let rewritten = try? String(contentsOfFile: copy, encoding: .utf8) else {
            return .failed(tool: format.cmd, message: "The formatted file could not be read back.")
        }
        // Exit 1 with a changed file means "fixed, but problems remain" (rubocop).
        if result.exitCode != 0 && !(result.exitCode == 1 && rewritten != text) {
            return .failed(tool: format.cmd, message: errorMessage(of: result))
        }
        return resultText(rewritten, original: text, tool: format.cmd)
    }

    /// Start errors and timeouts as a failed outcome; nil when the tool ran to the end.
    private static func failure(of result: ToolResult, tool: String, timeout: TimeInterval) -> FormatOutcome? {
        if let message = result.launchError { return .failed(tool: tool, message: message) }
        if result.timedOut { return .failed(tool: tool, message: "\(tool) did not finish in \(Int(timeout)) seconds.") }
        return nil
    }

    private static func errorMessage(of result: ToolResult) -> String {
        let message = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        return message.isEmpty ? "exit code \(result.exitCode)" : message
    }

    /// An empty answer for a non-empty file would wipe the document.
    private static func resultText(_ output: String, original: String, tool: String) -> FormatOutcome {
        if output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           !original.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .failed(tool: tool, message: "\(tool) returned no text.")
        }
        return .formatted(tool: tool, text: output)
    }
}
