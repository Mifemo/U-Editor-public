import Foundation

/// Picks the piece of a document that "Send to REPL" sends: the selection, the current line or a chunk.
public enum ReplChunker {
    /// A run of lines, 0-based and inclusive on both ends.
    public struct LineSpan: Sendable, Equatable {
        public var start: Int
        public var end: Int

        public init(start: Int, end: Int) {
            self.start = start
            self.end = end
        }
    }

    /// Does `line` start a cell? `# %%` and `#%%` (Python, R, Julia scripts), `%%` (MATLAB, Octave).
    public static func isCellMarker(_ line: String) -> Bool {
        let t = line.trimmingCharacters(in: .whitespaces)
        return t.hasPrefix("# %%") || t.hasPrefix("#%%") || t.hasPrefix("%%")
    }

    private static func isBlank(_ line: String) -> Bool {
        line.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private static func isFence(_ line: String) -> Bool {
        line.trimmingCharacters(in: .whitespaces).hasPrefix("```")
    }

    private static func splitLines(_ text: String) -> [String] {
        text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
    }

    /// The text of 0-based `line`, or nil when it is out of range or blank.
    public static func lineText(in text: String, line: Int) -> String? {
        let lines = splitLines(text)
        guard lines.indices.contains(line), !isBlank(lines[line]) else { return nil }
        return lines[line]
    }

    /// The chunk around 0-based `line`, in this order: the fenced code block (R Markdown, Quarto), the `# %%` cell,
    /// the block of non-blank lines (an indented body after one blank line still belongs to its header). Nil on a
    /// blank line outside fences and cells.
    public static func chunk(in text: String, line: Int) -> LineSpan? {
        let lines = splitLines(text)
        guard lines.indices.contains(line) else { return nil }

        // Fenced block: count the fences above `line`; an odd number means we are inside one.
        var fences: [Int] = []
        for (i, l) in lines.enumerated() where isFence(l) { fences.append(i) }
        let above = fences.filter { $0 <= line }
        if above.count % 2 == 1, let open = above.last {
            let close = fences.first { $0 > line } ?? lines.count
            let first = open + 1, last = close - 1
            if first <= last, line > open, line < close { return LineSpan(start: first, end: last) }
            return nil
        }

        // Cell: between marker lines.
        if lines.contains(where: isCellMarker) {
            var start = 0
            var i = line
            while i >= 0 {
                if isCellMarker(lines[i]) { start = i + 1; break }
                i -= 1
            }
            var end = lines.count - 1
            var j = line + 1
            while j < lines.count {
                if isCellMarker(lines[j]) { end = j - 1; break }
                j += 1
            }
            if isCellMarker(lines[line]) { start = line + 1; end = nextMarker(lines, after: line) - 1 }
            while start <= end, isBlank(lines[start]) { start += 1 }
            while end >= start, isBlank(lines[end]) { end -= 1 }
            return start <= end ? LineSpan(start: start, end: end) : nil
        }

        // Paragraph.
        guard !isBlank(lines[line]) else { return nil }
        var start = line
        while start > 0, !isBlank(lines[start - 1]) { start -= 1 }
        var end = line
        while true {
            if end + 1 < lines.count, !isBlank(lines[end + 1]) { end += 1; continue }
            // One blank line followed by an indented line continues an unindented header (Python `def` bodies).
            if end + 2 < lines.count, isBlank(lines[end + 1]), !isBlank(lines[end + 2]),
               let first = lines[end + 2].first, first == " " || first == "\t",
               let head = lines[start].first, head != " ", head != "\t" {
                end += 2
                continue
            }
            break
        }
        return LineSpan(start: start, end: end)
    }

    private static func nextMarker(_ lines: [String], after line: Int) -> Int {
        var j = line + 1
        while j < lines.count { if isCellMarker(lines[j]) { return j }; j += 1 }
        return lines.count
    }

    /// The text of `span`.
    public static func text(in text: String, span: LineSpan) -> String {
        let lines = splitLines(text)
        guard span.start >= 0, span.start <= span.end, span.end < lines.count else { return "" }
        return lines[span.start...span.end].joined(separator: "\n")
    }
}

/// Turns source text into what is typed into a REPL.
public enum ReplPayload {
    public static let pasteStart = "\u{1B}[200~"
    public static let pasteEnd = "\u{1B}[201~"

    /// `text` ready to send. Common indentation and trailing blank lines are removed. A single line is the line plus a
    /// newline. Several lines are wrapped in bracketed paste when `bracketedPaste` is true (the REPL then takes them
    /// as one input); otherwise they are sent as typed. `collapseBlankLines` drops blank lines, which end a block in
    /// the plain Python REPL, and adds one at the end of an indented last line to close the block.
    public static func make(_ text: String, bracketedPaste: Bool, collapseBlankLines: Bool = false) -> String {
        var lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        while let last = lines.last, last.trimmingCharacters(in: .whitespaces).isEmpty { lines.removeLast() }
        while let first = lines.first, first.trimmingCharacters(in: .whitespaces).isEmpty { lines.removeFirst() }
        guard !lines.isEmpty else { return "" }
        lines = dedent(lines)
        if lines.count == 1 { return lines[0] + "\n" }
        if bracketedPaste { return pasteStart + lines.joined(separator: "\n") + pasteEnd + "\n" }
        if collapseBlankLines { lines.removeAll { $0.trimmingCharacters(in: .whitespaces).isEmpty } }
        var out = lines.joined(separator: "\n") + "\n"
        if collapseBlankLines, let last = lines.last, last.first == " " || last.first == "\t" { out += "\n" }
        return out
    }

    static func dedent(_ lines: [String]) -> [String] {
        let widths = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.map { line in
            line.prefix { $0 == " " || $0 == "\t" }.count
        }
        guard let common = widths.min(), common > 0 else { return lines }
        return lines.map { $0.count >= common ? String($0.dropFirst(common)) : $0.trimmingCharacters(in: .whitespaces) }
    }
}

/// How to start the REPL of a language pack.
public struct ReplLaunch: Sendable, Equatable {
    /// Program name or absolute path.
    public var executable: String
    public var arguments: [String]
    /// Tab title, e.g. "ipython".
    public var title: String
    /// Does the program take multi-line input as bracketed paste?
    public var bracketedPaste: Bool
    /// Plain Python REPL: blank lines inside a block end it.
    public var collapseBlankLines: Bool

    public init(executable: String, arguments: [String] = [], title: String, bracketedPaste: Bool,
                collapseBlankLines: Bool = false) {
        self.executable = executable
        self.arguments = arguments
        self.title = title
        self.bracketedPaste = bracketedPaste
        self.collapseBlankLines = collapseBlankLines
    }
}

public enum ReplLauncher {
    /// REPLs known to read bracketed paste.
    static let bracketedPasteTools: Set<String> = ["ipython", "ipython3", "radian", "julia", "node", "irb", "pry", "bpython", "ptpython"]

    /// The REPL of `pack`: its `repl.cmd`, or `repl.fallback` when that program is not installed. With a Python
    /// `interpreter`, `ipython` next to it (or the interpreter itself) is used. Nil when the pack has no REPL or
    /// neither program is installed. `isInstalled` takes a program name or an absolute path.
    public static func resolve(pack: LanguagePack, interpreter: PythonInterpreter? = nil,
                               isInstalled: (String) -> Bool) -> ReplLaunch? {
        guard let repl = pack.repl else { return nil }
        if pack.id == "python", let interpreter {
            let ipython = interpreter.siblingTool("ipython")
            if let ipython, isInstalled(ipython) {
                let parts = interpreter.launchPrefix(replacingTool: ipython)
                return ReplLaunch(executable: parts.executable, arguments: parts.arguments, title: "ipython", bracketedPaste: true)
            }
            let parts = interpreter.launchPrefix(replacingTool: nil)
            return ReplLaunch(executable: parts.executable, arguments: parts.arguments + ["-q"], title: "python",
                              bracketedPaste: false, collapseBlankLines: true)
        }
        for candidate in [repl.cmd, repl.fallback].compactMap({ $0 }) {
            let words = candidate.split(separator: " ").map(String.init)
            guard let program = words.first, isInstalled(program) else { continue }
            let name = (program as NSString).lastPathComponent
            return ReplLaunch(executable: program, arguments: Array(words.dropFirst()), title: name,
                              bracketedPaste: bracketedPasteTools.contains(name),
                              collapseBlankLines: pack.id == "python")
        }
        return nil
    }

    /// The shell line that starts `launch` with `environment` set, replacing the shell (`exec`).
    public static func shellLine(_ launch: ReplLaunch, environment: [String: String]) -> String {
        let env = environment.keys.sorted().map { "\($0)=\(TaskVariables.shellQuote(environment[$0] ?? ""))" }
        let command = ([launch.executable] + launch.arguments).map { TaskVariables.shellQuote($0) }
        return (env + ["exec"] + command).joined(separator: " ")
    }
}
