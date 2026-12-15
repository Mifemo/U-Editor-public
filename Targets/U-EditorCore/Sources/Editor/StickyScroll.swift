import Foundation

/// Sticky scroll: the lines that open the scopes around the first visible line (a class and function header in code,
/// the headings in Markdown) stay pinned at the top of the editor.
enum StickyScroll {
    /// 0-based header lines for `firstVisible`, outermost first, at most `limit`.
    static func headerLines(in lines: [String], firstVisible: Int, isMarkdown: Bool, tabWidth: Int = 4,
                            limit: Int = 3) -> [Int] {
        guard firstVisible > 0, firstVisible < lines.count else { return [] }
        var result: [Int] = []
        if isMarkdown {
            var level = Int.max
            var index = firstVisible - 1
            while index >= 0, level > 1 {
                if let headingLevel = headingLevel(lines[index]), headingLevel < level {
                    result.append(index)
                    level = headingLevel
                }
                index -= 1
            }
        } else {
            // The indentation of the first non-blank line at or after the top.
            var probe = firstVisible
            while probe < lines.count, EditorGuides.indentColumns(of: lines[probe], tabWidth: tabWidth) == nil { probe += 1 }
            var indent = probe < lines.count ? (EditorGuides.indentColumns(of: lines[probe], tabWidth: tabWidth) ?? 0) : 0
            var index = firstVisible - 1
            while index >= 0, indent > 0 {
                if let lineIndent = EditorGuides.indentColumns(of: lines[index], tabWidth: tabWidth), lineIndent < indent {
                    if opensScope(lines[index]) { result.append(index) }
                    indent = lineIndent
                }
                index -= 1
            }
        }
        return Array(result.reversed().suffix(limit))
    }

    /// `#`…`######` followed by a space (outside code fences is the caller's concern).
    static func headingLevel(_ line: String) -> Int? {
        let hashes = line.prefix(while: { $0 == "#" }).count
        guard (1...6).contains(hashes), line.dropFirst(hashes).first == " " else { return nil }
        return hashes
    }

    /// A line that starts a block: ends with `{`, `:` (Python, YAML) or is a `func`/`class`/… header line.
    static func opensScope(_ line: String) -> Bool {
        var trimmed = line.trimmingCharacters(in: .whitespaces)
        if let comment = trimmed.range(of: " //") { trimmed = String(trimmed[..<comment.lowerBound]) }
        trimmed = trimmed.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("//"), !trimmed.hasPrefix("#"), !trimmed.hasPrefix("*") else {
            return false
        }
        if trimmed.hasSuffix("{") || trimmed.hasSuffix(":") || trimmed.hasSuffix("(") { return true }
        let keywords = ["func ", "class ", "struct ", "enum ", "extension ", "protocol ", "def ", "fn ", "impl ",
                        "interface ", "public ", "private ", "internal ", "fileprivate ", "static ", "if ", "for ",
                        "while ", "switch ", "case ", "do ", "else"]
        return keywords.contains { trimmed.hasPrefix($0) }
    }
}
