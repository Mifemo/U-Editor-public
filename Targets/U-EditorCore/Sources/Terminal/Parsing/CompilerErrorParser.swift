import Foundation

/// Represents a compiler error or warning
struct CompilerError: Identifiable, Equatable, Sendable {
    let id: UUID
    let file: URL
    let lineNumber: Int
    let columnNumber: Int?
    let message: String
    let severity: ErrorSeverity  // error, warning, note
    let language: String?

    init(
        file: URL,
        lineNumber: Int,
        columnNumber: Int? = nil,
        message: String,
        severity: ErrorSeverity = .error,
        language: String? = nil
    ) {
        self.id = UUID()
        self.file = file
        self.lineNumber = lineNumber
        self.columnNumber = columnNumber
        self.message = message
        self.severity = severity
        self.language = language
    }
}

/// Severity of a build message.
enum ErrorSeverity: String, Hashable, Sendable {
    case error
    case warning
    case note
}

/// Parses compiler output for errors across multiple languages
struct CompilerErrorParser: Sendable {
    private static let patterns: [ErrorPattern] = [
        // GCC/Clang: file.cpp:10:5: error: message
        ErrorPattern(
            regex: try! NSRegularExpression(
                pattern: "^([^:]+):(\\d+):(\\d+)?: ?(error|warning|note): (.+)$",
                options: []
            ),
            fileGroup: 1,
            lineGroup: 2,
            columnGroup: 3,
            severityGroup: 4,
            messageGroup: 5,
            language: nil
        ),

        // MSVC: file.cpp(10,5): error C1234: message
        ErrorPattern(
            regex: try! NSRegularExpression(
                pattern: "^([^(]+)\\((\\d+),(\\d+)\\): (error|warning) ([A-Z]\\d+): (.+)$",
                options: []
            ),
            fileGroup: 1,
            lineGroup: 2,
            columnGroup: 3,
            severityGroup: 4,
            messageGroup: 6,
            language: nil
        ),

        // Rust: error[E0425]: cannot find value in this scope at file.rs:10:5
        ErrorPattern(
            regex: try! NSRegularExpression(
                pattern: "(error|warning)\\[E\\d+\\]: (.+) at (.+):(\\d+):(\\d+)$",
                options: []
            ),
            fileGroup: 3,
            lineGroup: 4,
            columnGroup: 5,
            severityGroup: 1,
            messageGroup: 2,
            language: "rust"
        ),

        // Java: file.java:10: error: message
        ErrorPattern(
            regex: try! NSRegularExpression(
                pattern: "^([^:]+):(\\d+): (error|warning): (.+)$",
                options: []
            ),
            fileGroup: 1,
            lineGroup: 2,
            columnGroup: nil,
            severityGroup: 3,
            messageGroup: 4,
            language: nil
        ),

        // Python: File "file.py", line 10
        ErrorPattern(
            regex: try! NSRegularExpression(
                pattern: "File \"([^\"]+)\", line (\\d+)",
                options: []
            ),
            fileGroup: 1,
            lineGroup: 2,
            columnGroup: nil,
            severityGroup: nil,
            messageGroup: nil,
            language: "python"
        ),

        // Rust (current rustc): `  --> src/main.rs:10:5`. The message is on the preceding `error[E...]` line,
        // which this single-line parser cannot see, so the location is reported as an error without text.
        ErrorPattern(
            regex: try! NSRegularExpression(
                pattern: "^\\s*--> (.+):(\\d+):(\\d+)$",
                options: []
            ),
            fileGroup: 1,
            lineGroup: 2,
            columnGroup: 3,
            severityGroup: nil,
            messageGroup: nil,
            language: "rust"
        ),

        // Go: file.go:10:5: error message. The file must have an extension so that timestamps such as
        // `10:20:30: started` are not mistaken for locations.
        ErrorPattern(
            regex: try! NSRegularExpression(
                pattern: "^([^:\\s]+\\.[A-Za-z0-9]+):(\\d+):(\\d+): (.+)$",
                options: []
            ),
            fileGroup: 1,
            lineGroup: 2,
            columnGroup: 3,
            severityGroup: nil,
            messageGroup: 4,
            language: nil
        ),
    ]

    /// Parses one line of build output into a `CompilerError`, or returns nil if it is not a diagnostic.
    /// ANSI color codes are stripped first (compilers colorize their output when attached to a PTY).
    static func parse(
        line rawLine: String,
        workingDirectory: URL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    ) -> CompilerError? {
        let line = ANSIParser.stripANSI(rawLine)
        for pattern in patterns {
            if let match = pattern.regex.firstMatch(
                in: line,
                range: NSRange(line.startIndex..., in: line)
            ) {
                var fileComponent = ""
                if let fileRange = Range(match.range(at: pattern.fileGroup), in: line) {
                    fileComponent = String(line[fileRange])
                }

                var lineNumber = 1
                if let lineGroup = pattern.lineGroup,
                   let lineRange = Range(match.range(at: lineGroup), in: line),
                   let num = Int(line[lineRange]) {
                    lineNumber = num
                }

                var columnNumber: Int? = nil
                if let columnGroup = pattern.columnGroup,
                   let columnRange = Range(match.range(at: columnGroup), in: line),
                   let num = Int(line[columnRange]) {
                    columnNumber = num
                }

                var severity: ErrorSeverity = .error
                if let severityGroup = pattern.severityGroup,
                   let severityRange = Range(match.range(at: severityGroup), in: line) {
                    let severityStr = String(line[severityRange]).lowercased()
                    if severityStr.contains("warning") {
                        severity = .warning
                    } else if severityStr.contains("note") {
                        severity = .note
                    }
                }

                var message = ""
                if let messageGroup = pattern.messageGroup,
                   let messageRange = Range(match.range(at: messageGroup), in: line) {
                    message = String(line[messageRange])
                }

                // Resolve file path
                let filePath = URL(fileURLWithPath: fileComponent, isDirectory: false)
                let absoluteFile = fileComponent.hasPrefix("/")
                    ? filePath
                    : workingDirectory.appendingPathComponent(fileComponent)

                return CompilerError(
                    file: absoluteFile,
                    lineNumber: lineNumber,
                    columnNumber: columnNumber,
                    message: message,
                    severity: severity,
                    language: pattern.language
                )
            }
        }

        return nil
    }

    static func parseMultiple(
        lines: [String],
        workingDirectory: URL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    ) -> [CompilerError] {
        lines.compactMap { parse(line: $0, workingDirectory: workingDirectory) }
    }
}

/// A regex plus the capture groups that hold file, line, column, severity and message.
private struct ErrorPattern: Sendable {
    let regex: NSRegularExpression
    let fileGroup: Int
    let lineGroup: Int?
    let columnGroup: Int?
    let severityGroup: Int?
    let messageGroup: Int?
    let language: String?
}
