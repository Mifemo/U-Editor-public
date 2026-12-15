import Foundation

/// Finds compiler and test problems in the output of builds, runs and linters without a matcher of their own:
/// gcc/clang/swiftc (`file:line:col: error: message`), the same without a column, tsc/MSBuild
/// (`file(line,col): error TS2322: message`), Go (`./file.go:line:col: message`) and rustc (`error[E0425]: message`
/// followed by ` --> file:line:col`). Foundation only.
public enum BuildOutput {
    /// The one-line formats, tried in order; the first that matches a line wins.
    public static let linePatterns: [String] = [
        #"^(?<file>[^\s:][^:\n]*):(?<line>\d+):(?<col>\d+):\s*(?<sev>fatal error|error|warning|note|remark)\s*:\s*(?<msg>.*)$"#,
        #"^(?<file>[^\s:][^:\n]*):(?<line>\d+):\s*(?<sev>fatal error|error|warning|note)\s*:\s*(?<msg>.*)$"#,
        #"^(?<file>[^\s(][^(\n]*)\((?<line>\d+),(?<col>\d+)\):\s*(?<sev>error|warning|info)\s+(?<msg>.*)$"#,
        #"^(?<file>[^\s:][^:\n]*\.go):(?<line>\d+):(?<col>\d+):\s*(?<msg>.*)$"#,
    ]

    /// The compiled `linePatterns` (a pattern that fails to compile is skipped).
    public static let matchers: [ProblemMatcher] = linePatterns.compactMap {
        try? ProblemMatcher(pattern: $0, caseInsensitive: true)
    }

    private static let rustHeader = try? ProblemMatcher(
        pattern: #"^(?<sev>error|warning)(?:\[[A-Za-z0-9]+\])?:\s*(?<msg>\S.*)$"#)
    private static let rustLocation = try? ProblemMatcher(
        pattern: #"^\s*--> (?<file>[^:\n]+):(?<line>\d+):(?<col>\d+)\s*$"#)

    /// The problems in `output`, in order. `matchers` replaces the built-in one-line formats (a pack's own lint
    /// matcher); rustc's two-line format is always recognized. ANSI color codes are ignored.
    public static func parse(_ output: String, using matchers: [ProblemMatcher]? = nil) -> [Problem] {
        let active = matchers ?? BuildOutput.matchers
        let lines = stripANSI(output).replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var problems: [Problem] = []
        var header: Problem?
        for line in lines where !line.isEmpty {
            if let candidate = rustHeader?.match(line), candidate.file == nil {
                header = candidate
                continue
            }
            if let pending = header, let location = rustLocation?.match(line), location.file != nil {
                problems.append(Problem(file: location.file, line: location.line, column: location.column,
                                        severity: pending.severity, message: pending.message))
                header = nil
                continue
            }
            for matcher in active {
                if let problem = matcher.match(line) {
                    problems.append(problem)
                    break
                }
            }
        }
        return problems
    }

    /// `text` without ANSI escape sequences (colors, cursor movement).
    public static func stripANSI(_ text: String) -> String {
        guard text.contains("\u{1B}") else { return text }
        return text.replacingOccurrences(of: "\u{1B}\\[[0-9;?]*[ -/]*[@-~]", with: "", options: .regularExpression)
    }
}
