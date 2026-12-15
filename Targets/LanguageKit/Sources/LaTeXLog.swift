import Foundation

/// Reads a TeX engine log (`.log` file or console output) into problems: errors, warnings and bad boxes with file and line.
public enum LaTeXLog {
    /// The problems in `log`. `mainFile` names the place of messages the log does not attach to a file.
    public static func parse(_ log: String, mainFile: String? = nil) -> [Problem] {
        let lines = unwrap(log.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n"))
        var problems: [Problem] = []
        var stack: [String?] = []
        var index = 0

        func current() -> String? { stack.compactMap { $0 }.last ?? mainFile }
        func add(_ file: String?, _ line: Int, _ severity: ProblemSeverity, _ message: String) {
            let problem = Problem(file: file ?? current(), line: max(line, 1), column: nil, severity: severity,
                                  message: message.trimmingCharacters(in: .whitespaces))
            if !problems.contains(problem) { problems.append(problem) }
        }

        while index < lines.count {
            let line = lines[index]
            index += 1
            // -file-line-error: ./main.tex:12: Undefined control sequence.
            if let hit = fileLineError(line) {
                add(hit.file, hit.line, .error, hit.message)
                continue
            }
            // Classic error: "! Message." then "l.12 context".
            if line.hasPrefix("! ") {
                let message = String(line.dropFirst(2))
                var number = 1
                var look = index
                while look < lines.count, look < index + 8 {
                    if lines[look].hasPrefix("l."), let n = leadingInt(lines[look].dropFirst(2)) { number = n; break }
                    look += 1
                }
                add(nil, number, .error, message)
                continue
            }
            if let box = badBox(line) {
                add(nil, box.line, .warning, box.message)
                continue
            }
            if let warning = warning(line) {
                add(nil, warning.line, .warning, warning.message)
                continue
            }
            track(line, &stack)
        }
        return problems
    }

    /// Counts of each severity, for a status line.
    public static func summary(_ problems: [Problem]) -> (errors: Int, warnings: Int) {
        (problems.filter { $0.severity == .error }.count, problems.filter { $0.severity == .warning }.count)
    }

    // MARK: Pieces

    /// TeX breaks console lines at 79 characters; joins a broken line with the next one.
    static func unwrap(_ lines: [String]) -> [String] {
        var result: [String] = []
        var i = 0
        while i < lines.count {
            var line = lines[i]
            while line.count == 79, i + 1 < lines.count {
                i += 1
                line += lines[i]
            }
            result.append(line)
            i += 1
        }
        return result
    }

    static func fileLineError(_ line: String) -> (file: String, line: Int, message: String)? {
        // "<file>:<n>: <message>" where file ends in .tex/.sty/.cls/.bbl/.ltx
        guard let colon = line.range(of: ":") else { return nil }
        let file = String(line[..<colon.lowerBound])
        let ext = (file as NSString).pathExtension.lowercased()
        guard ["tex", "sty", "cls", "bbl", "ltx", "def", "cfg"].contains(ext), !file.contains(" ") else { return nil }
        let rest = line[colon.upperBound...]
        guard let number = leadingInt(rest) else { return nil }
        let afterNumber = rest.drop(while: { $0.isNumber })
        guard afterNumber.hasPrefix(":") else { return nil }
        let message = afterNumber.dropFirst().trimmingCharacters(in: .whitespaces)
        return (file, number, message)
    }

    static func badBox(_ line: String) -> (line: Int, message: String)? {
        guard line.hasPrefix("Overfull \\") || line.hasPrefix("Underfull \\") else { return nil }
        let number = lineNumber(in: line, markers: ["at lines ", "at line ", "in paragraph at lines ", "while \\output is active"]) ?? 1
        return (number, line)
    }

    static func warning(_ line: String) -> (line: Int, message: String)? {
        let isWarning = (line.hasPrefix("LaTeX Warning:") || line.hasPrefix("LaTeX Font Warning:")
            || (line.hasPrefix("Package ") && line.contains(" Warning:"))
            || (line.hasPrefix("Class ") && line.contains(" Warning:")))
        guard isWarning else { return nil }
        let number = lineNumber(in: line, markers: ["on input line "]) ?? 1
        return (number, line)
    }

    /// The number after the first of `markers` found in `line` (`lines 10--12` gives 10).
    static func lineNumber(in line: String, markers: [String]) -> Int? {
        for marker in markers {
            if let r = line.range(of: marker), let n = leadingInt(line[r.upperBound...]) { return n }
        }
        return nil
    }

    static func leadingInt<S: StringProtocol>(_ text: S) -> Int? {
        let digits = text.drop(while: { $0 == " " }).prefix(while: { $0.isNumber })
        return digits.isEmpty ? nil : Int(digits)
    }

    /// Follows the `(file … )` nesting the engine prints, to know which file a message belongs to.
    static func track(_ line: String, _ stack: inout [String?]) {
        let chars = Array(line)
        var i = 0
        while i < chars.count {
            if chars[i] == "(" {
                var j = i + 1
                var name = ""
                while j < chars.count, !chars[j].isWhitespace, chars[j] != ")", chars[j] != "(" {
                    name.append(chars[j])
                    j += 1
                }
                let isFile = name.hasPrefix("./") || name.hasPrefix("/")
                stack.append(isFile && name.contains(".") ? name : nil)
                i = j
                continue
            }
            if chars[i] == ")" , !stack.isEmpty { stack.removeLast() }
            i += 1
        }
    }
}
