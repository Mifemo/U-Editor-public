import Foundation

// MARK: - Regex cache (file-private, thread-safe)
//
// NSRegularExpression compilation is expensive. All patterns used in this file
// are static strings, so we compile each one at most once and reuse it for the
// lifetime of the process.

private let _mpLock = NSLock()
// Guarded by `_mpLock`, so the shared mutable state is safe under Swift 6.
private nonisolated(unsafe) var _mpRegexCache: [String: NSRegularExpression] = [:]

/// Return a cached (or newly compiled) NSRegularExpression for `pattern`.
private func _cachedRegex(_ pattern: String,
                          options: NSRegularExpression.Options = []) -> NSRegularExpression? {
    let key = options.rawValue == 0 ? pattern : "\(options.rawValue):\(pattern)"
    _mpLock.lock()
    defer { _mpLock.unlock() }
    if let cached = _mpRegexCache[key] { return cached }
    guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return nil }
    _mpRegexCache[key] = regex
    return regex
}

// MARK: - Emoji table

private let emojiMap: [String: String] = [
    "smile": "😄", "grinning": "😀", "laughing": "😆", "blush": "😊",
    "heart": "❤️", "thumbsup": "👍", "+1": "👍", "thumbsdown": "👎", "-1": "👎",
    "rocket": "🚀", "fire": "🔥", "star": "⭐", "check_mark": "✅",
    "x": "❌", "warning": "⚠️", "information_source": "ℹ️", "question": "❓",
    "tada": "🎉", "wave": "👋", "eyes": "👀", "thinking": "🤔",
    "clap": "👏", "pray": "🙏", "bug": "🐛", "zap": "⚡",
    "white_check_mark": "✅", "heavy_check_mark": "✔️", "rotating_light": "🚨",
    "memo": "📝", "pencil": "✏️", "book": "📖", "books": "📚",
    "bulb": "💡", "computer": "💻", "hammer": "🔨", "wrench": "🔧",
    "package": "📦", "lock": "🔒", "unlock": "🔓", "key": "🔑",
    "link": "🔗", "globe_with_meridians": "🌐", "email": "📧", "phone": "📱",
    "calendar": "📅", "clock1": "🕐", "hourglass": "⏳", "timer_clock": "⏱️",
    "arrow_up": "⬆️", "arrow_down": "⬇️", "arrow_right": "➡️", "arrow_left": "⬅️",
    "heavy_plus_sign": "➕", "heavy_minus_sign": "➖", "heavy_multiplication_x": "✖️",
    "100": "💯", "ok": "🆗", "no_entry": "⛔", "no_entry_sign": "🚫",
    "recycle": "♻️", "sos": "🆘", "new": "🆕", "free": "🆓",
]

/// Converts Markdown text to HTML.
///
/// Supports CommonMark syntax including headings, paragraphs, emphasis,
/// strong emphasis, inline code, fenced code blocks, lists, blockquotes,
/// links, images, horizontal rules, GFM tables, task lists, nested lists,
/// setext headings, YAML front matter, definition lists, admonitions,
/// inline HTML passthrough, math blocks, footnotes, autolinks, highlight,
/// superscript, subscript, inline math, emoji shortcodes, and escape sequences.
public struct MarkdownParser {

    public init() {}

    // MARK: - Reference & footnote storage (used during a full parse pass)

    struct ParseContext {
        var linkDefs: [String: (url: String, title: String)] = [:]
        var footnotes: [String: String] = [:]   // id -> text
        var footnoteOrder: [String] = []        // insertion order
    }

    /// Parse Markdown text and return HTML.
    public func parse(_ markdown: String) -> String {
        var ctx = ParseContext()
        let stripped = stripYAMLFrontMatter(markdown)
        let (lines, ctx2) = preprocessDefinitionsToLines(stripped)
        ctx.linkDefs = ctx2.linkDefs
        ctx.footnotes = ctx2.footnotes
        ctx.footnoteOrder = ctx2.footnoteOrder
        let html = parseLines(lines, ctx: &ctx)
        if ctx.footnoteOrder.isEmpty {
            return html
        }
        var fnSection = "<section class=\"footnotes\">\n<ol>\n"
        for id in ctx.footnoteOrder {
            let text = ctx.footnotes[id] ?? ""
            fnSection += "<li id=\"fn-\(escapeHTML(id))\">\(parseInlineCtx(text, ctx: &ctx)) <a href=\"#fnref-\(escapeHTML(id))\">↩</a></li>\n"
        }
        fnSection += "</ol>\n</section>\n"
        return html + fnSection
    }

    // MARK: - Pre-processing

    private func stripYAMLFrontMatter(_ text: String) -> String {
        let lines = text.components(separatedBy: "\n")
        guard lines.count >= 2, lines[0].trimmingCharacters(in: .whitespaces) == "---" else { return text }
        for i in 1..<lines.count {
            let t = lines[i].trimmingCharacters(in: .whitespaces)
            if t == "---" || t == "..." {
                return lines[(i + 1)...].joined(separator: "\n")
            }
        }
        return text
    }

    /// First-pass: collect reference link defs and footnote defs; remove those lines from output.
    private func preprocessDefinitions(_ text: String, ctx: inout ParseContext) -> String {
        let (kept, _) = preprocessDefinitionsImpl(text.components(separatedBy: "\n"), ctx: &ctx)
        return kept.joined(separator: "\n")
    }

    /// Combined split + preprocess: splits once and returns the kept lines directly,
    /// avoiding a redundant `joined` + re-split in the main `parse()` path.
    private func preprocessDefinitionsToLines(_ text: String) -> ([String], ParseContext) {
        var ctx = ParseContext()
        let (lines, _) = preprocessDefinitionsImpl(text.components(separatedBy: "\n"), ctx: &ctx)
        return (lines, ctx)
    }

    private func preprocessDefinitionsImpl(_ lines: [String], ctx: inout ParseContext) -> ([String], ParseContext) {
        var kept: [String] = []
        kept.reserveCapacity(lines.count)
        let refPattern = _cachedRegex(#"^\[([^\]]+)\]:\s+(\S+)(?:\s+"([^"]*)")?\s*$"#)
        let fnDefPattern = _cachedRegex(#"^\[\^([^\]]+)\]:\s+(.+)$"#)
        // Lines inside fenced code blocks are code, never definitions.
        var fence: String?
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let open = fence {
                if trimmed.hasPrefix(String(open.prefix(3))) { fence = nil }  // as the block parser closes it
                kept.append(line)
                continue
            }
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~"), let marker = trimmed.first {
                fence = String(trimmed.prefix { $0 == marker })
                kept.append(line)
                continue
            }
            let ns = line as NSString
            let range = NSRange(location: 0, length: ns.length)
            if let m = fnDefPattern?.firstMatch(in: line, range: range),
               let idR = Range(m.range(at: 1), in: line),
               let textR = Range(m.range(at: 2), in: line) {
                let id = String(line[idR])
                let fnText = String(line[textR])
                if ctx.footnotes[id] == nil { ctx.footnoteOrder.append(id) }
                ctx.footnotes[id] = fnText
                continue
            }
            if let m = refPattern?.firstMatch(in: line, range: range),
               let labelR = Range(m.range(at: 1), in: line),
               let urlR = Range(m.range(at: 2), in: line) {
                let label = String(line[labelR]).lowercased()
                let url = String(line[urlR])
                let title = m.range(at: 3).location != NSNotFound
                    ? (Range(m.range(at: 3), in: line).map { String(line[$0]) } ?? "")
                    : ""
                ctx.linkDefs[label] = (url: url, title: title)
                continue
            }
            kept.append(line)
        }
        return (kept, ctx)
    }

    // MARK: - Block parsing loop

    private func parseLines(_ lines: [String], ctx: inout ParseContext) -> String {
        var html = ""
        // Pre-allocate a rough estimate: typical HTML output is ~1.5× the source size.
        html.reserveCapacity(lines.count * 40)
        var index = 0

        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            // Blank line
            if trimmed.isEmpty {
                index += 1
                continue
            }

            // Math block $$
            if trimmed.hasPrefix("$$") && trimmed == "$$" {
                let result = parseMathBlock(lines: lines, startIndex: index)
                html += result.html
                index = result.nextIndex
                continue
            }

            // Fenced code block
            if line.hasPrefix("```") || line.hasPrefix("~~~") {
                let result = parseFencedCodeBlock(lines: lines, startIndex: index)
                html += result.html
                index = result.nextIndex
                continue
            }

            // ATX Heading
            if let heading = parseATXHeading(line, ctx: &ctx) {
                html += heading
                index += 1
                continue
            }

            // Setext heading (check next line)
            if index + 1 < lines.count {
                let next = lines[index + 1].trimmingCharacters(in: .whitespaces)
                if isSetextH1(next) {
                    let anchor = headingAnchor(for: trimmed)
                    html += "<h1 id=\"\(anchor)\">\(parseInlineCtx(trimmed, ctx: &ctx))</h1>\n"
                    index += 2
                    continue
                }
                if isSetextH2(next) && !isTableSeparator(lines[index + 1]) {
                    let anchor = headingAnchor(for: trimmed)
                    html += "<h2 id=\"\(anchor)\">\(parseInlineCtx(trimmed, ctx: &ctx))</h2>\n"
                    index += 2
                    continue
                }
            }

            // Horizontal rule
            if isHorizontalRule(line) {
                html += "<hr />\n"
                index += 1
                continue
            }

            // Blockquote / admonition
            if trimmed.hasPrefix(">") {
                let result = parseBlockquote(lines: lines, startIndex: index, ctx: &ctx)
                html += result.html
                index = result.nextIndex
                continue
            }

            // Table (GFM)
            if index + 1 < lines.count && isTableSeparator(lines[index + 1]) {
                let result = parseTable(lines: lines, startIndex: index, ctx: &ctx)
                html += result.html
                index = result.nextIndex
                continue
            }

            // Inline HTML passthrough
            if isInlineHTMLBlock(trimmed) {
                html += line + "\n"
                index += 1
                continue
            }

            // Unordered list
            if isUnorderedListItem(line) {
                let result = parseList(lines: lines, startIndex: index, ordered: false, depth: 0, ctx: &ctx)
                html += result.html
                index = result.nextIndex
                continue
            }

            // Ordered list
            if isOrderedListItem(line) {
                let result = parseList(lines: lines, startIndex: index, ordered: true, depth: 0, ctx: &ctx)
                html += result.html
                index = result.nextIndex
                continue
            }

            // Definition list: term followed by ": def"
            if index + 1 < lines.count {
                let nextTrimmed = lines[index + 1].trimmingCharacters(in: .whitespaces)
                if nextTrimmed.hasPrefix(": ") {
                    let result = parseDefinitionList(lines: lines, startIndex: index, ctx: &ctx)
                    html += result.html
                    index = result.nextIndex
                    continue
                }
            }

            // Paragraph (default)
            let result = parseParagraph(lines: lines, startIndex: index, ctx: &ctx)
            html += result.html
            index = result.nextIndex
        }

        return html
    }

    // MARK: - Block Parsers

    func parseATXHeading(_ line: String, ctx: inout ParseContext) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        var level = 0
        for ch in trimmed {
            if ch == "#" { level += 1 } else { break }
        }
        guard level >= 1 && level <= 6 else { return nil }
        let rest = String(trimmed.dropFirst(level))
        guard rest.isEmpty || rest.hasPrefix(" ") else { return nil }
        let content = rest.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: #"\s+#+\s*$"#, with: "", options: .regularExpression)
        let anchor = headingAnchor(for: content)
        return "<h\(level) id=\"\(anchor)\">\(parseInlineCtx(content, ctx: &ctx))</h\(level)>\n"
    }

    /// Generate a GitHub-flavoured Markdown anchor slug from a heading title.
    ///
    /// Lowercases the title, replaces whitespace with hyphens, and removes
    /// characters that are neither letters, digits, nor hyphens.
    private func headingAnchor(for text: String) -> String {
        TOCGenerator.headingAnchor(text)
    }

    // Legacy overload used internally (no ref context needed for headings called recursively)
    func parseATXHeading(_ line: String) -> String? {
        var ctx = ParseContext()
        return parseATXHeading(line, ctx: &ctx)
    }

    private func isSetextH1(_ line: String) -> Bool {
        guard !line.isEmpty else { return false }
        return line.allSatisfy { $0 == "=" }
    }

    private func isSetextH2(_ line: String) -> Bool {
        guard !line.isEmpty else { return false }
        return line.allSatisfy { $0 == "-" }
    }

    func isHorizontalRule(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.count >= 3 else { return false }
        let chars = Array(trimmed.filter { $0 != " " })
        guard let first = chars.first, ["-", "*", "_"].contains(first) else { return false }
        return chars.allSatisfy { $0 == first }
    }

    struct BlockResult {
        let html: String
        let nextIndex: Int
    }

    private func parseMathBlock(lines: [String], startIndex: Int) -> BlockResult {
        var content: [String] = []
        var i = startIndex + 1
        while i < lines.count {
            let t = lines[i].trimmingCharacters(in: .whitespaces)
            if t == "$$" { i += 1; break }
            content.append(lines[i])
            i += 1
        }
        let inner = content.joined(separator: "\n")
        // Escaped: in "$$ a<b $$" the "<b" would otherwise open an HTML tag and the formula disappear.
        return BlockResult(html: "<div class=\"math display\">\\[\(escapeHTML(inner))\\]</div>\n", nextIndex: i)
    }

    func parseFencedCodeBlock(lines: [String], startIndex: Int) -> BlockResult {
        let openLine = lines[startIndex]
        let fence = openLine.hasPrefix("~~~") ? "~~~" : "```"
        let language = String(openLine.dropFirst(fence.count)).trimmingCharacters(in: .whitespaces)
        var code = ""
        var i = startIndex + 1
        while i < lines.count {
            if lines[i].hasPrefix(fence) {
                i += 1
                break
            }
            code += escapeHTML(lines[i]) + "\n"
            i += 1
        }
        let langAttr = language.isEmpty ? "" : " class=\"language-\(escapeHTML(language))\""
        return BlockResult(html: "<pre><code\(langAttr)>\(code)</code></pre>\n", nextIndex: i)
    }

    func parseBlockquote(lines: [String], startIndex: Int, ctx: inout ParseContext) -> BlockResult {
        var content: [String] = []
        var i = startIndex
        while i < lines.count {
            let line = lines[i]
            if line.hasPrefix("> ") {
                content.append(String(line.dropFirst(2)))
            } else if line.hasPrefix(">") {
                content.append(String(line.dropFirst(1)))
            } else if line.trimmingCharacters(in: .whitespaces).isEmpty {
                break
            } else {
                break
            }
            i += 1
        }

        // Check for admonition
        if let first = content.first?.trimmingCharacters(in: .whitespaces),
           first.hasPrefix("[!") && first.hasSuffix("]") {
            let keyword = String(first.dropFirst(2).dropLast(1)).uppercased()
            let admonitionClass: String
            let title: String
            switch keyword {
            case "NOTE":      admonitionClass = "admonition-note";      title = "Note"
            case "TIP":       admonitionClass = "admonition-tip";       title = "Tip"
            case "WARNING":   admonitionClass = "admonition-warning";   title = "Warning"
            case "IMPORTANT": admonitionClass = "admonition-important"; title = "Important"
            case "CAUTION":   admonitionClass = "admonition-caution";   title = "Caution"
            default:          admonitionClass = "admonition-note";      title = keyword.capitalized
            }
            let innerLines = Array(content.dropFirst())
            let innerMarkdown = innerLines.joined(separator: "\n")
            let innerParser = MarkdownParser()
            // Inherit the outer link definitions so reference-style links defined at
            // document level are resolved correctly inside the admonition block.
            var innerCtx = ParseContext()
            innerCtx.linkDefs = ctx.linkDefs
            let innerHTML = innerParser.parseLines(innerMarkdown.components(separatedBy: "\n"), ctx: &innerCtx)
            let html = "<div class=\"admonition \(admonitionClass)\">\n<p class=\"admonition-title\">\(title)</p>\n\(innerHTML)</div>\n"
            return BlockResult(html: html, nextIndex: i)
        }

        let innerMarkdown = content.joined(separator: "\n")
        // Inherit the outer link definitions so reference-style links defined at
        // document level are resolved correctly inside the blockquote.
        var innerCtx = ParseContext()
        innerCtx.linkDefs = ctx.linkDefs
        let innerParser = MarkdownParser()
        let innerHTML = innerParser.parseLines(innerMarkdown.components(separatedBy: "\n"), ctx: &innerCtx)
        return BlockResult(html: "<blockquote>\n\(innerHTML)</blockquote>\n", nextIndex: i)
    }

    private static let blockTagSet: Set<String> = [
        "div", "table", "details", "summary", "figure", "figcaption",
        "aside", "section", "article", "header", "footer", "nav", "main",
        "form", "iframe", "blockquote", "pre", "ul", "ol", "dl",
        "script", "style"
    ]

    private func isInlineHTMLBlock(_ trimmed: String) -> Bool {
        guard trimmed.hasPrefix("<") else { return false }
        let lower = trimmed.lowercased()
        // Extract the tag name from the opening "<" (skip optional "/" for closing tags).
        var rest = lower.dropFirst()  // drop "<"
        if rest.hasPrefix("/") { rest = rest.dropFirst() }
        // Tag name ends at space, ">", "/", or end of string.
        let tagName = String(rest.prefix(while: { $0.isLetter }))
        return Self.blockTagSet.contains(tagName)
    }

    func isUnorderedListItem(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("+ ")
    }

    func isOrderedListItem(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard let dotIndex = trimmed.firstIndex(of: ".") else { return false }
        let numberPart = String(trimmed[trimmed.startIndex..<dotIndex])
        guard Int(numberPart) != nil else { return false }
        let afterDot = trimmed.index(after: dotIndex)
        guard afterDot < trimmed.endIndex, trimmed[afterDot] == " " else { return false }
        return true
    }

    /// Unified list parser supporting nesting, task items, and continuation lines.
    private func parseList(lines: [String], startIndex: Int, ordered: Bool, depth: Int, ctx: inout ParseContext) -> BlockResult {
        let tag = ordered ? "ol" : "ul"
        var html = "<\(tag)>\n"
        var i = startIndex

        while i < lines.count {
            let line = lines[i]
            let indent = leadingSpaces(line)
            // Only consume items at the current depth level
            if indent < depth { break }

            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { break }

            let isUL = isUnorderedListItem(line) && indent == depth
            let isOL = isOrderedListItem(line) && indent == depth
            guard isUL || isOL else { break }

            // Get item content
            var itemText: String
            if isUL {
                itemText = String(trimmed.dropFirst(2))
            } else {
                // ordered
                if let dotIndex = trimmed.firstIndex(of: ".") {
                    itemText = String(trimmed[trimmed.index(after: dotIndex)...]).trimmingCharacters(in: .whitespaces)
                } else {
                    itemText = trimmed
                }
            }
            i += 1

            // Collect continuation lines
            while i < lines.count {
                let nextLine = lines[i]
                let nextIndent = leadingSpaces(nextLine)
                let nextTrimmed = nextLine.trimmingCharacters(in: .whitespaces)
                if nextTrimmed.isEmpty { break }
                // Nested list starts here — don't append, handle below
                if nextIndent > depth && (isUnorderedListItem(nextLine) || isOrderedListItem(nextLine)) { break }
                if nextIndent <= depth && (isUnorderedListItem(nextLine) || isOrderedListItem(nextLine)) { break }
                if nextIndent > depth {
                    itemText += " " + nextTrimmed
                    i += 1
                } else {
                    break
                }
            }

            // Task list detection
            var taskPrefix = ""
            var actualItemText = itemText
            if itemText.hasPrefix("[ ] ") {
                taskPrefix = "<input type=\"checkbox\" disabled> "
                actualItemText = String(itemText.dropFirst(4))
            } else if itemText.lowercased().hasPrefix("[x] ") {
                taskPrefix = "<input type=\"checkbox\" checked disabled> "
                actualItemText = String(itemText.dropFirst(4))
            }

            // Check for nested list
            if i < lines.count {
                let nextLine = lines[i]
                let nextIndent = leadingSpaces(nextLine)
                if nextIndent > depth && (isUnorderedListItem(nextLine) || isOrderedListItem(nextLine)) {
                    let isNextOL = isOrderedListItem(nextLine)
                    let nested = parseList(lines: lines, startIndex: i, ordered: isNextOL, depth: nextIndent, ctx: &ctx)
                    html += "<li>\(taskPrefix)\(parseInlineCtx(actualItemText, ctx: &ctx))\n\(nested.html)</li>\n"
                    i = nested.nextIndex
                    continue
                }
            }

            html += "<li>\(taskPrefix)\(parseInlineCtx(actualItemText, ctx: &ctx))</li>\n"
        }
        html += "</\(tag)>\n"
        return BlockResult(html: html, nextIndex: i)
    }

    /// Returns the number of leading spaces (tabs count as 4).
    private func leadingSpaces(_ line: String) -> Int {
        var count = 0
        for ch in line {
            if ch == " " { count += 1 }
            else if ch == "\t" { count += 4 }
            else { break }
        }
        return count
    }

    func parseUnorderedList(lines: [String], startIndex: Int) -> BlockResult {
        var ctx = ParseContext()
        return parseList(lines: lines, startIndex: startIndex, ordered: false, depth: 0, ctx: &ctx)
    }

    func parseOrderedList(lines: [String], startIndex: Int) -> BlockResult {
        var ctx = ParseContext()
        return parseList(lines: lines, startIndex: startIndex, ordered: true, depth: 0, ctx: &ctx)
    }

    private func parseDefinitionList(lines: [String], startIndex: Int, ctx: inout ParseContext) -> BlockResult {
        var html = "<dl>\n"
        var i = startIndex
        while i < lines.count {
            let termLine = lines[i].trimmingCharacters(in: .whitespaces)
            guard !termLine.isEmpty else { i += 1; break }
            // Check if next line is a definition
            guard i + 1 < lines.count else {
                html += "<p>\(parseInlineCtx(termLine, ctx: &ctx))</p>\n"
                i += 1
                break
            }
            let nextLine = lines[i + 1].trimmingCharacters(in: .whitespaces)
            guard nextLine.hasPrefix(": ") else {
                // No definition follows — stop
                break
            }
            html += "<dt>\(parseInlineCtx(termLine, ctx: &ctx))</dt>\n"
            i += 1
            while i < lines.count {
                let defLine = lines[i].trimmingCharacters(in: .whitespaces)
                if defLine.hasPrefix(": ") {
                    html += "<dd>\(parseInlineCtx(String(defLine.dropFirst(2)), ctx: &ctx))</dd>\n"
                    i += 1
                } else {
                    break
                }
            }
            // blank line or next term?
            if i < lines.count && lines[i].trimmingCharacters(in: .whitespaces).isEmpty {
                i += 1; break
            }
        }
        html += "</dl>\n"
        return BlockResult(html: html, nextIndex: i)
    }

    func isTableSeparator(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("|") else { return false }
        let cells = splitTableRow(trimmed)
        return cells.allSatisfy { cell in
            let c = cell.trimmingCharacters(in: .whitespaces)
            guard !c.isEmpty else { return true }
            let stripped = c.replacingOccurrences(of: ":", with: "").replacingOccurrences(of: "-", with: "")
            return stripped.isEmpty && c.contains("-")
        }
    }

    func splitTableRow(_ line: String) -> [String] {
        var trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("|") { trimmed = String(trimmed.dropFirst()) }
        if trimmed.hasSuffix("|") { trimmed = String(trimmed.dropLast()) }
        return trimmed.components(separatedBy: "|")
    }

    func parseTableAlignment(_ separator: String) -> [String] {
        let cells = splitTableRow(separator)
        return cells.map { cell in
            let trimmed = cell.trimmingCharacters(in: .whitespaces)
            let left = trimmed.hasPrefix(":")
            let right = trimmed.hasSuffix(":")
            if left && right { return "center" }
            if right { return "right" }
            return "left"
        }
    }

    func parseTable(lines: [String], startIndex: Int, ctx: inout ParseContext) -> BlockResult {
        let headerLine = lines[startIndex]
        let separatorLine = lines[startIndex + 1]
        let headers = splitTableRow(headerLine)
        let alignments = parseTableAlignment(separatorLine)

        var html = "<table>\n<thead>\n<tr>\n"
        for (idx, header) in headers.enumerated() {
            let align = idx < alignments.count ? alignments[idx] : "left"
            html += "<th style=\"text-align: \(align)\">\(parseInlineCtx(header.trimmingCharacters(in: .whitespaces), ctx: &ctx))</th>\n"
        }
        html += "</tr>\n</thead>\n<tbody>\n"

        var i = startIndex + 2
        while i < lines.count {
            let line = lines[i]
            guard line.contains("|") && !line.trimmingCharacters(in: .whitespaces).isEmpty else { break }
            let cells = splitTableRow(line)
            html += "<tr>\n"
            for (idx, cell) in cells.enumerated() {
                let align = idx < alignments.count ? alignments[idx] : "left"
                html += "<td style=\"text-align: \(align)\">\(parseInlineCtx(cell.trimmingCharacters(in: .whitespaces), ctx: &ctx))</td>\n"
            }
            html += "</tr>\n"
            i += 1
        }
        html += "</tbody>\n</table>\n"
        return BlockResult(html: html, nextIndex: i)
    }

    /// Legacy overload for backward compatibility
    func parseTable(lines: [String], startIndex: Int) -> BlockResult {
        var ctx = ParseContext()
        return parseTable(lines: lines, startIndex: startIndex, ctx: &ctx)
    }

    private func isBlockLevelStart(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        // ATX heading: 1–6 '#' chars followed by a space or end-of-line
        if trimmed.hasPrefix("#") {
            var level = 0
            for ch in trimmed {
                if ch == "#" { level += 1 } else { break }
            }
            if level >= 1 && level <= 6 {
                let rest = String(trimmed.dropFirst(level))
                if rest.isEmpty || rest.hasPrefix(" ") { return true }
            }
        }
        if isHorizontalRule(line) { return true }
        if line.hasPrefix("```") || line.hasPrefix("~~~") { return true }
        if line.hasPrefix(">") { return true }
        if trimmed == "$$" { return true }
        return false
    }

    func parseParagraph(lines: [String], startIndex: Int, ctx: inout ParseContext) -> BlockResult {
        var rawLines: [String] = []
        var i = startIndex
        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { break }
            if isBlockLevelStart(line) { break }
            if !rawLines.isEmpty && (isUnorderedListItem(line) || isOrderedListItem(line)) { break }
            if !rawLines.isEmpty && i + 1 < lines.count {
                let next = lines[i + 1].trimmingCharacters(in: .whitespaces)
                if isSetextH1(next) || (isSetextH2(next) && !isTableSeparator(lines[i + 1])) { break }
            }
            rawLines.append(line)
            i += 1
        }

        // Join lines with hard-break detection
        // Use a placeholder that survives HTML escaping in parseInlineCtx
        let brPlaceholder = "\u{FFFE}BR\u{FFFF}"
        var parts: [String] = []
        for (idx, line) in rawLines.enumerated() {
            if line.hasSuffix("  ") || line.hasSuffix("\t") {
                parts.append(line.trimmingCharacters(in: .whitespaces) + brPlaceholder)
            } else if idx < rawLines.count - 1 {
                parts.append(line.trimmingCharacters(in: .whitespaces))
            } else {
                parts.append(line.trimmingCharacters(in: .whitespaces))
            }
        }
        let text = parts.joined(separator: " ")

        let nextIndex = max(i, startIndex + 1)
        if text.isEmpty {
            return BlockResult(html: "", nextIndex: nextIndex)
        }
        var rendered = parseInlineCtx(text, ctx: &ctx)
        rendered = rendered.replacingOccurrences(of: brPlaceholder, with: "<br />")
        return BlockResult(html: "<p>\(rendered)</p>\n", nextIndex: nextIndex)
    }

    func parseParagraph(lines: [String], startIndex: Int) -> BlockResult {
        var ctx = ParseContext()
        return parseParagraph(lines: lines, startIndex: startIndex, ctx: &ctx)
    }

    // MARK: - Inline Parser

    /// Public entry point (no context — no ref links or footnotes resolved).
    public func parseInline(_ text: String) -> String {
        var ctx = ParseContext()
        return parseInlineCtx(text, ctx: &ctx)
    }

    /// Internal inline parser with full context support.
    func parseInlineCtx(_ text: String, ctx: inout ParseContext) -> String {
        var result = text

        // ---- Code spans and math first, from the raw text: nothing inside them is Markdown (backslashes, *, _,
        //      ^ and braces stay as written; `$x^2$` must not get a <sup>). Only HTML-escaped. ----
        var protected: [String: String] = [:]
        func protect(_ html: String) -> String {
            let key = "\u{FFFE}PROT\(protected.count)\u{FFFF}"
            protected[key] = html
            return key
        }
        result = replacePatternFull(result, pattern: "(`+)(.+?)\\1") { _, groups in
            var code = groups[1]
            if code.count >= 2, code.hasPrefix(" "), code.hasSuffix(" "), code.contains(where: { $0 != " " }) {
                code = String(code.dropFirst().dropLast())
            }
            return protect("<code>\(escapeHTML(code))</code>")
        }
        // \( … \) and $$ … $$ on one line
        result = replacePatternFull(result, pattern: #"\\\((.+?)\\\)"#) { _, groups in
            protect("<span class=\"math inline\">\\(\(escapeHTML(groups[0]))\\)</span>")
        }
        result = replacePatternFull(result, pattern: #"\$\$(.+?)\$\$"#) { _, groups in
            protect("<span class=\"math display\">\\[\(escapeHTML(groups[0]))\\]</span>")
        }
        // $x$: no space just inside the dollars and no digit right after the closing one, so "$5 and $10" stays text.
        result = replacePatternFull(result, pattern: #"(?<![\\$\d])\$(?=[^\s$])([^$\n]*?[^\s$\\])\$(?![\d$])"#) { _, groups in
            protect("<span class=\"math inline\">\\(\(escapeHTML(groups[0]))\\)</span>")
        }

        // ---- Escape sequences: \X → placeholder, then restore after escaping ----
        var escapes: [String: String] = [:]
        // CommonMark: any ASCII punctuation character may be backslash-escaped.
        let escapable = CharacterSet(charactersIn: "!\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~")
        var escaped = ""
        var eIter = result.makeIterator()
        while let ch = eIter.next() {
            if ch == "\\" {
                if let next = eIter.next() {
                    let s = String(next)
                    if escapable.contains(next.unicodeScalars.first!) {
                        let key = "\u{FFFE}ESC\(escapes.count)\u{FFFF}"
                        escapes[key] = escapeHTML(s)
                        escaped += key
                    } else {
                        escaped += "\\" + s
                    }
                } else {
                    escaped += "\\"
                }
            } else {
                escaped.append(ch)
            }
        }
        result = escaped

        // ---- HTML escape (but protect already-escaped placeholders) ----
        result = escapeHTML(result)


        // ---- Autolinks <https://...> and <email@...> ----
        result = replacePatternFull(result, pattern: "&lt;(https?://[^&]+)&gt;") { _, groups in
            let url = groups[0]
            return "<a href=\"\(url)\">\(url)</a>"
        }
        result = replacePatternFull(result, pattern: "&lt;([a-zA-Z0-9._%+\\-]+@[a-zA-Z0-9.\\-]+\\.[a-zA-Z]{2,})&gt;") { _, groups in
            let email = groups[0]
            return "<a href=\"mailto:\(email)\">\(email)</a>"
        }

        // ---- Footnote references [^id] ----
        result = replacePatternFull(result, pattern: "\\[\\^([^\\]]+)\\]") { _, groups in
            let id = groups[0]
            if ctx.footnotes[id] == nil {
                ctx.footnotes[id] = ""
                ctx.footnoteOrder.append(id)
            }
            let n = (ctx.footnoteOrder.firstIndex(of: id) ?? 0) + 1
            return "<sup><a href=\"#fn-\(id)\" id=\"fnref-\(id)\">\(n)</a></sup>"
        }

        // ---- Reference-style links/images ----
        // ![alt][ref]
        result = replacePatternFull(result, pattern: "!\\[([^\\]]*)\\]\\[([^\\]]*)\\]") { _, groups in
            let alt = groups[0]
            let ref = groups[1].isEmpty ? alt.lowercased() : groups[1].lowercased()
            if let def = ctx.linkDefs[ref] {
                let title = def.title.isEmpty ? "" : " \"\(def.title)\""
                return "<img src=\"\(def.url)\" alt=\"\(alt)\"\(title.isEmpty ? "" : " title=\"\(def.title)\"") />"
            }
            return "![\(alt)][\(groups[1])]"
        }
        // [text][ref]
        result = replacePatternFull(result, pattern: "\\[([^\\]]*)\\]\\[([^\\]]*)\\]") { _, groups in
            let text = groups[0]
            let ref = groups[1].isEmpty ? text.lowercased() : groups[1].lowercased()
            if let def = ctx.linkDefs[ref] {
                return "<a href=\"\(def.url)\">\(text)</a>"
            }
            return "[\(text)][\(groups[1])]"
        }

        // ---- Images: ![alt](url) and ![alt](url "title") ----
        result = replacePatternFull(result, pattern: "!\\[([^\\]]*)\\]\\(([^)\"]+)(?:\\s+\"([^\"]*)\")\\)") { _, groups in
            let alt = groups[0], url = groups[1], title = groups[2]
            return "<figure><img src=\"\(url)\" alt=\"\(alt)\" /><figcaption>\(title)</figcaption></figure>"
        }
        result = replacePatternFull(result, pattern: "!\\[([^\\]]*)\\]\\(([^)]+)\\)") { _, groups in
            "<img src=\"\(groups[1])\" alt=\"\(groups[0])\" />"
        }

        // ---- Links: [text](url) ----
        result = replacePatternFull(result, pattern: "\\[([^\\]]*)\\]\\(([^)]+)\\)") { _, groups in
            "<a href=\"\(groups[1])\">\(groups[0])</a>"
        }

        // ---- Bare URLs (after links so we don't double-wrap) ----
        result = replacePatternFull(result, pattern: "(?<![\">=;(])(https?://[\\w\\-._~:/?#\\[\\]@!$&'()*+,;=%]+)") { _, groups in
            let url = groups[0]
            return "<a href=\"\(url)\">\(url)</a>"
        }

        // ---- Highlight ==text== ----
        if result.contains("==") {
            result = replacePatternFull(result, pattern: "==(.+?)==") { _, groups in
                "<mark>\(groups[0])</mark>"
            }
        }

        // ---- Strikethrough ~~text~~ ----
        if result.contains("~~") {
            result = replacePatternFull(result, pattern: "~~(.+?)~~") { _, groups in
                "<del>\(groups[0])</del>"
            }
        }

        // ---- Subscript ~text~ (single, after strikethrough) ----
        if result.contains("~") {
            result = replacePatternFull(result, pattern: "(?<!~)~(?!~)([^~]+?)(?<!~)~(?!~)") { _, groups in
                "<sub>\(groups[0])</sub>"
            }
        }

        // ---- Bold+Italic ***text*** / ___text___ ----
        if result.contains("***") || result.contains("___") {
            result = replacePatternFull(result, pattern: "\\*\\*\\*(.+?)\\*\\*\\*") { _, groups in
                "<strong><em>\(groups[0])</em></strong>"
            }
            result = replacePatternFull(result, pattern: "___(.+?)___") { _, groups in
                "<strong><em>\(groups[0])</em></strong>"
            }
        }

        // ---- Bold **text** / __text__ ----
        if result.contains("**") || result.contains("__") {
            result = replacePatternFull(result, pattern: "\\*\\*(.+?)\\*\\*") { _, groups in
                "<strong>\(groups[0])</strong>"
            }
            result = replacePatternFull(result, pattern: "__(.+?)__") { _, groups in
                "<strong>\(groups[0])</strong>"
            }
        }

        // ---- Italic *text* / _text_ ----
        if result.contains("*") || result.contains("_") {
            result = replacePatternFull(result, pattern: "(?<![\\w\\*])\\*([^\\*]+?)\\*(?![\\w\\*])") { _, groups in
                "<em>\(groups[0])</em>"
            }
            result = replacePatternFull(result, pattern: "(?<![\\w])_([^_]+?)_(?![\\w])") { _, groups in
                "<em>\(groups[0])</em>"
            }
        }

        // ---- Superscript ^text^ ----
        if result.contains("^") {
            result = replacePatternFull(result, pattern: "\\^([^\\^]+?)\\^") { _, groups in
                "<sup>\(groups[0])</sup>"
            }
        }

        // ---- Emoji :shortcode: ----
        if result.contains(":") {
            result = replacePatternFull(result, pattern: ":([a-zA-Z0-9_+\\-]+):") { _, groups in
                if let emoji = emojiMap[groups[0]] { return emoji }
                return ":\(groups[0]):"
            }
        }


        // ---- Restore escape placeholders ----
        for (key, value) in escapes {
            result = result.replacingOccurrences(of: key, with: value)
        }

        // ---- Restore code spans and math ----
        for (key, value) in protected {
            result = result.replacingOccurrences(of: key, with: value)
        }

        return result
    }

    // MARK: - Helpers

    /// Escape HTML special characters in a single pass.
    ///
    /// Uses the UTF-8 view for scanning, which is faster on typical Markdown
    /// content (mostly ASCII) because it avoids decoding full Unicode scalars.
    /// Only falls back to character-level processing for the rare special chars.
    public func escapeHTML(_ text: String) -> String {
        // Fast path: if none of the special characters are present, return as-is.
        let utf8 = text.utf8
        let hasSpecial = utf8.contains(where: { $0 == 0x26 || $0 == 0x3C || $0 == 0x3E || $0 == 0x22 })
        guard hasSpecial else { return text }

        var result = ""
        result.reserveCapacity(text.count + text.count / 8)
        for ch in text {
            switch ch {
            case "&":  result.append("&amp;")
            case "<":  result.append("&lt;")
            case ">":  result.append("&gt;")
            case "\"": result.append("&quot;")
            default:   result.append(ch)
            }
        }
        return result
    }

    /// Apply a regex pattern and use a transform on the captured group.
    func replacePattern(_ input: String, pattern: String, transform: (String) -> String) -> String {
        guard let regex = _cachedRegex(pattern) else {
            return input
        }
        let nsInput = input as NSString
        let matches = regex.matches(in: input, options: [], range: NSRange(location: 0, length: nsInput.length))

        var result = input
        for match in matches.reversed() {
            guard match.numberOfRanges >= 2 else { continue }
            let fullRange = match.range(at: 0)
            let capturedRange = match.range(at: 1)
            guard let fullSwiftRange = Range(fullRange, in: result),
                  let capturedSwiftRange = Range(capturedRange, in: result) else { continue }
            let captured = String(result[capturedSwiftRange])
            let replacement = transform(captured)
            result.replaceSubrange(fullSwiftRange, with: replacement)
        }
        return result
    }

    /// Apply a regex pattern with multiple capture groups and use a transform on all groups.
    func replacePatternMultiGroup(_ input: String, pattern: String, transform: ([String]) -> String) -> String {
        guard let regex = _cachedRegex(pattern) else {
            return input
        }
        let nsInput = input as NSString
        let matches = regex.matches(in: input, options: [], range: NSRange(location: 0, length: nsInput.length))

        var result = input
        for match in matches.reversed() {
            let fullRange = match.range(at: 0)
            guard let fullSwiftRange = Range(fullRange, in: result) else { continue }
            var groups: [String] = []
            for i in 1..<match.numberOfRanges {
                let range = match.range(at: i)
                if let swiftRange = Range(range, in: result) {
                    groups.append(String(result[swiftRange]))
                }
            }
            let replacement = transform(groups)
            result.replaceSubrange(fullSwiftRange, with: replacement)
        }
        return result
    }

    /// Apply regex with full match + groups available.
    private func replacePatternFull(_ input: String, pattern: String, transform: (String, [String]) -> String) -> String {
        guard let regex = _cachedRegex(pattern) else { return input }
        let nsInput = input as NSString
        let matches = regex.matches(in: input, options: [], range: NSRange(location: 0, length: nsInput.length))
        var result = input
        for match in matches.reversed() {
            guard let fullSwiftRange = Range(match.range(at: 0), in: result) else { continue }
            let full = String(result[fullSwiftRange])
            var groups: [String] = []
            for i in 1..<match.numberOfRanges {
                if let r = Range(match.range(at: i), in: result) {
                    groups.append(String(result[r]))
                } else {
                    groups.append("")
                }
            }
            result.replaceSubrange(fullSwiftRange, with: transform(full, groups))
        }
        return result
    }
}
