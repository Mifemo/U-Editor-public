import Foundation

/// Parts of a prose document that Writing Tools (and other prose services) must leave alone: YAML front matter,
/// fenced code blocks, display and inline math, and inline code. Ranges are UTF-16 (`NSRange`) and sorted.
enum ProtectedRanges {
    static func ranges(in text: String) -> [NSRange] {
        let ns = text as NSString
        var result: [NSRange] = []
        var covered = IndexSet()

        func add(_ range: NSRange) {
            guard range.length > 0, !covered.intersects(integersIn: range.location..<NSMaxRange(range)) else { return }
            result.append(range)
            covered.insert(integersIn: range.location..<NSMaxRange(range))
        }

        // Front matter: "---" on the first line up to the next line that is "---" or "...".
        if let match = frontMatter.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) {
            add(match.range)
        }
        // Block-level first so inline patterns never start inside a code block.
        for pattern in [fencedCode, displayMath, inlineCode, inlineMath] {
            for match in pattern.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                add(match.range)
            }
        }
        return result.sorted { $0.location < $1.location }
    }

    private static let frontMatter = try! NSRegularExpression(
        pattern: #"\A---[ \t]*\n[\s\S]*?\n(?:---|\.\.\.)[ \t]*(?:\n|\z)"#)
    /// ``` or ~~~ fences (the closing fence uses the same character), or an unclosed fence to the end.
    private static let fencedCode = try! NSRegularExpression(
        pattern: #"^[ \t]{0,3}(```|~~~)[^\n]*\n[\s\S]*?(?:^[ \t]{0,3}\1[ \t]*$|\z)"#, options: [.anchorsMatchLines])
    private static let displayMath = try! NSRegularExpression(pattern: #"\$\$[\s\S]+?\$\$|\\\[[\s\S]+?\\\]"#)
    private static let inlineCode = try! NSRegularExpression(pattern: #"`[^`\n]+`"#)
    /// `$x$` where the dollars hug the formula (so "$5 and $6" stays prose).
    private static let inlineMath = try! NSRegularExpression(pattern: #"(?<![\\$])\$(?=\S)[^$\n]+?(?<=\S)\$(?!\d)"#)
}
