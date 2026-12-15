import Foundation

/// How serious a problem is.
public enum ProblemSeverity: String, Sendable, Equatable {
    case error, warning, info, hint

    /// Maps the text a tool prints (`error`, `E`, `warning`, `W`, `note`, `fatal error`, `style`…) to a severity.
    /// Anything unknown counts as an error.
    public init(tool text: String) {
        let value = text.trimmingCharacters(in: .whitespaces).lowercased()
        if value.hasPrefix("warn") || value == "w" {
            self = .warning
        } else if value.hasPrefix("info") || value.hasPrefix("note") || value == "i" || value == "n" {
            self = .info
        } else if value.hasPrefix("hint") || value.hasPrefix("style") || value.hasPrefix("refactor")
                    || value.hasPrefix("convention") || value.hasPrefix("suggest") || value == "c" || value == "r" {
            self = .hint
        } else {
            self = .error
        }
    }
}

/// One finding of a compiler or linter.
public struct Problem: Sendable, Equatable {
    public var file: String?
    /// 1-based.
    public var line: Int
    /// 1-based.
    public var column: Int?
    public var severity: ProblemSeverity
    public var message: String

    public init(file: String?, line: Int, column: Int?, severity: ProblemSeverity, message: String) {
        self.file = file
        self.line = line
        self.column = column
        self.severity = severity
        self.message = message
    }
}

/// Turns tool output into `Problem`s with a regular expression that has the named groups `file`, `line`, `col`,
/// `sev` and `msg` (all optional). The expression is applied to every line of the output on its own.
public struct ProblemMatcher: Sendable {
    public let pattern: String

    private let box: RegexBox
    private let groups: Set<String>

    /// Compiles `pattern`; throws when it is not a valid regular expression.
    public init(pattern: String, caseInsensitive: Bool = false) throws {
        let options: NSRegularExpression.Options = caseInsensitive ? [.caseInsensitive] : []
        let regex = try NSRegularExpression(pattern: pattern, options: options)
        self.pattern = pattern
        self.box = RegexBox(regex)
        self.groups = ProblemMatcher.groupNames(in: pattern)
    }

    /// The matcher of a pack's lint section; nil when there is no pattern or it does not compile.
    public init?(lint: LanguagePack.Lint?) {
        guard let pattern = lint?.matcher, let matcher = try? ProblemMatcher(pattern: pattern) else { return nil }
        self = matcher
    }

    /// The problems in `output`, in order. Lines that do not match are skipped.
    public func parse(_ output: String) -> [Problem] {
        var problems: [Problem] = []
        let lines = output.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        for line in lines where !line.isEmpty {
            if let problem = match(line) { problems.append(problem) }
        }
        return problems
    }

    /// The problem described by a single output line, or nil.
    public func match(_ line: String) -> Problem? {
        let text = NSString(string: line)
        let full = NSRange(location: 0, length: text.length)
        guard let result = box.regex.firstMatch(in: line, options: [], range: full) else { return nil }

        func capture(_ name: String) -> String? {
            guard groups.contains(name) else { return nil }
            let range = result.range(withName: name)
            guard range.location != NSNotFound else { return nil }
            return text.substring(with: range)
        }

        let file = capture("file")
        let lineNumber = capture("line").flatMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        let column = capture("col").flatMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        let severity = capture("sev").map { ProblemSeverity(tool: $0) } ?? .error
        let message = (capture("msg") ?? line).trimmingCharacters(in: .whitespaces)
        // A line that names neither a place nor a message is noise.
        if file == nil && lineNumber == nil && capture("msg") == nil { return nil }
        return Problem(file: file, line: max(lineNumber ?? 1, 1), column: column, severity: severity, message: message)
    }

    /// The names of the named capture groups (`(?<name>…)`) in a pattern, not counting look-behinds.
    static func groupNames(in pattern: String) -> Set<String> {
        var names = Set<String>()
        let chars = Array(pattern)
        var i = 0
        while i < chars.count {
            if chars[i] == "\\" {
                i += 2
                continue
            }
            if chars[i] == "(", i + 3 < chars.count, chars[i + 1] == "?", chars[i + 2] == "<",
               chars[i + 3] != "=", chars[i + 3] != "!" {
                var j = i + 3
                var name = ""
                while j < chars.count, chars[j] != ">" {
                    name.append(chars[j])
                    j += 1
                }
                if j < chars.count, !name.isEmpty { names.insert(name) }
                i = j
            }
            i += 1
        }
        return names
    }
}

/// Holds the compiled expression so the matcher is `Sendable` on every Foundation (a compiled
/// `NSRegularExpression` is immutable and safe to use from several threads).
private final class RegexBox: @unchecked Sendable {
    let regex: NSRegularExpression

    init(_ regex: NSRegularExpression) {
        self.regex = regex
    }
}
