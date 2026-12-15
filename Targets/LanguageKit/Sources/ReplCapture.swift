import Foundation

// REPL output capture (P9): marks the output of one piece of code in a REPL tab with two marker lines, finds it again
// in the terminal text and shows a one-line summary after a notebook cell. Foundation only.

/// Marker-delimited capture of REPL output. The marker statements build the marker at run time (`"<<<UE:" + "…"`),
/// so the terminal's echo of the typed statement never contains the marker itself; only the printed line does.
public enum ReplCapture {
    public static let supportedLanguageIds: [String] = ["python", "r", "julia", "octave", "matlab"]

    public static func isSupported(languageId: String?) -> Bool {
        guard let languageId else { return false }
        return supportedLanguageIds.contains(languageId)
    }

    /// A fresh token for one capture.
    public static func newToken() -> String {
        "UE" + String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(10))
    }

    public static func beginMarker(token: String) -> String { "<<<UE:\(token):begin>>>" }
    public static func endMarker(token: String) -> String { "<<<UE:\(token):end>>>" }

    /// The one-line statement that prints `marker` in `languageId`, or nil for unsupported languages.
    public static func printStatement(languageId: String, marker: String) -> String? {
        let cut = marker.index(marker.startIndex, offsetBy: min(6, marker.count))
        let head = String(marker[..<cut])
        let tail = String(marker[cut...])
        switch languageId {
        case "python": return "print(\"\(head)\" + \"\(tail)\")"
        case "r": return "cat(\"\(head)\", \"\(tail)\\n\", sep = \"\")"
        case "julia": return "println(\"\(head)\" * \"\(tail)\")"
        case "octave", "matlab": return "disp([\"\(head)\" \"\(tail)\"])"
        default: return nil
        }
    }

    /// What to type into the REPL: the begin marker, `code`, the end marker. Nil for unsupported languages.
    public static func payload(code: String, token: String, languageId: String, bracketedPaste: Bool,
                               collapseBlankLines: Bool) -> String? {
        guard let begin = printStatement(languageId: languageId, marker: beginMarker(token: token)),
              let end = printStatement(languageId: languageId, marker: endMarker(token: token)) else { return nil }
        let body = ReplPayload.make(code, bracketedPaste: bracketedPaste, collapseBlankLines: collapseBlankLines)
        guard !body.isEmpty else { return nil }
        return begin + "\n" + body + end + "\n"
    }

    /// True once the end marker was printed.
    public static func isFinished(terminal: String, token: String) -> Bool {
        let end = endMarker(token: token)
        return terminal.components(separatedBy: "\n").contains { $0.contains(end) }
    }

    /// The output of the code between the markers of `token`, with the echo of the typed code, prompts and ANSI
    /// sequences removed. Nil until the end marker appeared.
    public static func extract(terminal: String, token: String, languageId: String, code: String) -> String? {
        let lines = terminal.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        let begin = beginMarker(token: token), end = endMarker(token: token)
        guard let first = lines.lastIndex(where: { $0.contains(begin) }),
              let last = lines[(first + 1)...].firstIndex(where: { $0.contains(end) }) else { return nil }
        let typed = Set(code.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
        let endStatement = printStatement(languageId: languageId, marker: end) ?? ""
        var kept: [String] = []
        for raw in lines[(first + 1)..<last] {
            let line = IpynbDocument.stripANSI(raw).trimmingCharacters(in: CharacterSet(charactersIn: " \t\r"))
            let bare = stripPrompt(line)
            if bare.isEmpty && line != bare { continue }
            if typed.contains(bare) || bare == endStatement { continue }
            kept.append(bare.isEmpty ? "" : (line.hasPrefix("Out[") ? bare : line))
        }
        while let f = kept.first, f.isEmpty { kept.removeFirst() }
        while let l = kept.last, l.isEmpty { kept.removeLast() }
        return kept.joined(separator: "\n")
    }

    /// `line` without a leading REPL prompt (`In [1]: `, `   ...: `, `>>> `, `... `, `julia> `, `octave:3> `, `> `,
    /// `Out[1]: `).
    static func stripPrompt(_ line: String) -> String {
        var s = line
        if (s.hasPrefix("In [") || s.hasPrefix("Out[")), let close = s.range(of: "]:") {
            s = String(s[close.upperBound...])
        } else if s.hasPrefix("...:") {
            s = String(s.dropFirst(4))
        } else if s.hasPrefix("octave:"), let gt = s.range(of: ">") {
            s = String(s[gt.upperBound...])
        } else {
            for prefix in ["julia>", ">>>", "...", ">>", ">", "+"] where s.hasPrefix(prefix) {
                // `...` and `+` only count as prompts when followed by a space.
                let rest = s.dropFirst(prefix.count)
                if (prefix == "..." || prefix == "+"), !rest.hasPrefix(" "), !rest.isEmpty { break }
                s = String(rest)
                break
            }
        }
        return s.trimmingCharacters(in: .whitespaces)
    }
}

/// One-line summaries of cell outputs for the editor, drawn after the last line of the cell.
public enum NotebookInline {
    /// `→ first line (+N lines)`, empty for empty output.
    public static func summary(of output: String, limit: Int = 120) -> String {
        let lines = output.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard var head = lines.first else { return "" }
        if head.count > limit { head = String(head.prefix(limit)) + "…" }
        let more = lines.count - 1
        return "→ " + head + (more > 0 ? " (+\(more) line\(more == 1 ? "" : "s"))" : "")
    }

    /// Summary per 0-based document line: the last non-blank line of each cell in `cells` that has output in
    /// `outputs` (by cell index).
    public static func lines(cells: [NotebookCell], outputs: [Int: String], text: String) -> [Int: String] {
        let doc = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var result: [Int: String] = [:]
        for cell in cells {
            guard let output = outputs[cell.index] else { continue }
            let label = summary(of: output)
            guard !label.isEmpty else { continue }
            var line = min(cell.endLine, doc.count - 1)
            while line > cell.startLine, doc[line].trimmingCharacters(in: .whitespaces).isEmpty { line -= 1 }
            if line >= 0 { result[line] = label }
        }
        return result
    }
}
