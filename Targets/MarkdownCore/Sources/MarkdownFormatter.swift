import Foundation

/// A conservative, deterministic Markdown tidier.
///
/// Shared by the `markdown-preview format` CLI command and available to the
/// app.  It only makes changes that are safe under CommonMark semantics:
///
/// - normalises line endings to `\n`;
/// - strips trailing whitespace (outside fenced code blocks);
/// - collapses the run of spaces after an ATX heading's `#`s to exactly one
///   (only for lines that are *already* headings — it never turns `#hashtag`
///   into a heading);
/// - rewrites unordered list bullets `*` / `+` to `-` (leaving thematic
///   breaks such as `* * *` untouched);
/// - collapses 3+ consecutive blank lines to a single blank line;
/// - trims leading/trailing blank lines and guarantees exactly one final
///   newline.
///
/// Content inside fenced code blocks (```` ``` ```` or `~~~`) is preserved
/// verbatim.
public struct MarkdownFormatter {

    public init() {}

    /// Returns the formatted version of `markdown`.
    public func format(_ markdown: String) -> String {
        let normalized = markdown
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        var output: [String] = []
        var inFence = false
        var fenceMarker: Character = "`"

        for rawLine in normalized.components(separatedBy: "\n") {
            // Detect fence open/close. A fence is a line whose first
            // non-space run is 3+ backticks or tildes.
            if let marker = Self.fenceMarker(of: rawLine) {
                if inFence {
                    if marker == fenceMarker {
                        inFence = false
                    }
                } else {
                    inFence = true
                    fenceMarker = marker
                }
                output.append(Self.rstrip(rawLine))
                continue
            }

            if inFence {
                // Preserve code lines verbatim.
                output.append(rawLine)
                continue
            }

            var line = Self.rstrip(rawLine)
            line = Self.normalizeHeading(line)
            line = Self.normalizeBullet(line)
            output.append(line)
        }

        return Self.collapseBlankLines(output).joined(separator: "\n") + "\n"
    }

    // MARK: - Line helpers

    private static func rstrip(_ line: String) -> String {
        var end = line.endIndex
        while end > line.startIndex {
            let prev = line.index(before: end)
            let ch = line[prev]
            if ch == " " || ch == "\t" { end = prev } else { break }
        }
        return String(line[line.startIndex..<end])
    }

    /// If `line` opens or closes a fenced code block, returns its marker
    /// character (`` ` `` or `~`); otherwise `nil`.
    private static func fenceMarker(of line: String) -> Character? {
        let trimmed = line.drop(while: { $0 == " " })
        for marker: Character in ["`", "~"] {
            let run = trimmed.prefix(while: { $0 == marker })
            if run.count >= 3 { return marker }
        }
        return nil
    }

    /// Collapses the whitespace after an ATX heading's leading `#`s to a single
    /// space.  Only touches lines that are already valid ATX headings (a run of
    /// 1–6 `#` followed by whitespace), so non-heading lines like `#hashtag`
    /// are left untouched.
    private static func normalizeHeading(_ line: String) -> String {
        var hashes = 0
        var idx = line.startIndex
        while idx < line.endIndex, line[idx] == "#" {
            hashes += 1
            idx = line.index(after: idx)
        }
        guard hashes >= 1, hashes <= 6, idx < line.endIndex,
              line[idx] == " " || line[idx] == "\t" else {
            return line
        }
        let content = line[idx...].drop(while: { $0 == " " || $0 == "\t" })
        if content.isEmpty { return String(repeating: "#", count: hashes) }
        return String(repeating: "#", count: hashes) + " " + content
    }

    /// Rewrites an unordered list bullet (`*` or `+`) to `-`, preserving
    /// indentation.  Thematic breaks (`***`, `* * *`, `---`, `___`) are left
    /// alone.
    private static func normalizeBullet(_ line: String) -> String {
        if isThematicBreak(line) { return line }
        let indent = line.prefix(while: { $0 == " " || $0 == "\t" })
        let rest = line[indent.endIndex...]
        guard let first = rest.first, first == "*" || first == "+" else { return line }
        let afterMarker = rest.dropFirst()
        guard let second = afterMarker.first, second == " " || second == "\t" else { return line }
        return String(indent) + "-" + String(afterMarker)
    }

    /// A thematic break is a line of 3+ `-`, `*`, or `_` (optionally separated
    /// by spaces) and nothing else.
    private static func isThematicBreak(_ line: String) -> Bool {
        let stripped = line.filter { $0 != " " && $0 != "\t" }
        guard stripped.count >= 3 else { return false }
        guard let first = stripped.first, first == "-" || first == "*" || first == "_" else { return false }
        return stripped.allSatisfy { $0 == first }
    }

    /// Collapses runs of 2+ blank lines into a single blank line and trims
    /// leading/trailing blank lines.
    private static func collapseBlankLines(_ lines: [String]) -> [String] {
        var result: [String] = []
        var blankRun = 0
        for line in lines {
            if line.isEmpty {
                blankRun += 1
                if blankRun == 1 { result.append("") }
            } else {
                blankRun = 0
                result.append(line)
            }
        }
        while result.first == "" { result.removeFirst() }
        while result.last == "" { result.removeLast() }
        return result
    }
}
