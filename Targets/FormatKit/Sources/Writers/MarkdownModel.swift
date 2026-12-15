import Foundation

/// A styled piece of inline text produced by `MarkdownModel.inline`.
struct InlineRun: Equatable, Sendable {
    var text: String
    var bold = false
    var italic = false
    var strike = false
    var code = false
    var link: String?
}

/// One list entry (depth 0 = top level).
struct ListEntry: Equatable, Sendable {
    var depth: Int
    var runs: [InlineRun]
}

/// Block-level Markdown structure shared by the docx, odt and epub writers.
enum MarkdownBlock: Equatable, Sendable {
    case heading(Int, [InlineRun])
    case paragraph([InlineRun])
    case list(ordered: Bool, items: [ListEntry])
    case quote([InlineRun])
    case code(String)
    case table(header: [[InlineRun]], rows: [[[InlineRun]]])
    case rule
}

/// A small, forgiving Markdown parser (CommonMark subset: headings, paragraphs, nested lists, quotes, fences,
/// pipe tables, rules, bold/italic/strike/code/links). Pure Foundation.
enum MarkdownModel {
    static func parse(_ markdown: String) -> [MarkdownBlock] {
        let lines = markdown.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
        var blocks: [MarkdownBlock] = []
        var paragraph: [String] = []
        var quote: [String] = []
        var listItems: [ListEntry] = []
        var listOrdered = false
        var indentStack: [Int] = []
        var index = 0

        func flushParagraph() {
            if !paragraph.isEmpty { blocks.append(.paragraph(inline(paragraph.joined(separator: " ")))) }
            paragraph = []
        }
        func flushQuote() {
            if !quote.isEmpty { blocks.append(.quote(inline(quote.joined(separator: " ")))) }
            quote = []
        }
        func flushList() {
            if !listItems.isEmpty { blocks.append(.list(ordered: listOrdered, items: listItems)) }
            listItems = []
            indentStack = []
        }
        func flushAll() { flushParagraph(); flushQuote(); flushList() }

        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            index += 1
            if trimmed.isEmpty { flushAll(); continue }

            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                flushAll()
                let fence = String(trimmed.prefix(3))
                var body: [String] = []
                while index < lines.count, !lines[index].trimmingCharacters(in: .whitespaces).hasPrefix(fence) {
                    body.append(lines[index])
                    index += 1
                }
                index += 1
                blocks.append(.code(body.joined(separator: "\n")))
                continue
            }
            if let (level, text) = heading(trimmed) {
                flushAll()
                blocks.append(.heading(level, inline(text)))
                continue
            }
            if isRule(trimmed) { flushAll(); blocks.append(.rule); continue }
            if trimmed.contains("|"), index < lines.count, isTableSeparator(lines[index]) {
                flushAll()
                let header = cells(trimmed)
                index += 1
                var rows: [[String]] = []
                while index < lines.count {
                    let next = lines[index].trimmingCharacters(in: .whitespaces)
                    guard !next.isEmpty, next.contains("|") else { break }
                    rows.append(cells(next))
                    index += 1
                }
                blocks.append(.table(header: header.map { inline($0) }, rows: rows.map { $0.map { inline($0) } }))
                continue
            }
            if trimmed.hasPrefix(">") {
                flushParagraph(); flushList()
                quote.append(String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces))
                continue
            }
            if let marker = listMarker(line) {
                flushParagraph(); flushQuote()
                if listItems.isEmpty { listOrdered = marker.ordered }
                while let last = indentStack.last, last > marker.indent { indentStack.removeLast() }
                if indentStack.last ?? -1 < marker.indent { indentStack.append(marker.indent) }
                listItems.append(ListEntry(depth: max(indentStack.count - 1, 0), runs: inline(marker.text)))
                continue
            }
            let leading = line.prefix { $0 == " " || $0 == "\t" }.count
            if leading > 0, !listItems.isEmpty, paragraph.isEmpty {
                // Continuation of the previous list entry.
                var last = listItems.removeLast()
                last.runs += inline(" " + trimmed)
                listItems.append(last)
                continue
            }
            flushQuote(); flushList()
            paragraph.append(trimmed)
        }
        flushAll()
        return blocks
    }

    static func heading(_ line: String) -> (Int, String)? {
        var level = 0
        for ch in line { if ch == "#" { level += 1 } else { break } }
        guard (1...6).contains(level), line.count > level else { return nil }
        let rest = line.dropFirst(level)
        guard rest.first == " " else { return nil }
        var text = rest.trimmingCharacters(in: .whitespaces)
        while text.hasSuffix("#") { text.removeLast() }
        return (level, text.trimmingCharacters(in: .whitespaces))
    }

    static func isRule(_ line: String) -> Bool {
        let compact = line.filter { $0 != " " }
        guard compact.count >= 3, let first = compact.first, "-*_".contains(first) else { return false }
        return compact.allSatisfy { $0 == first }
    }

    static func isTableSeparator(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("-"), trimmed.contains("|") || trimmed.contains(":") else { return false }
        return trimmed.allSatisfy { "|-: ".contains($0) }
    }

    static func cells(_ line: String) -> [String] {
        var text = line.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("|") { text.removeFirst() }
        if text.hasSuffix("|") { text.removeLast() }
        return text.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    static func listMarker(_ line: String) -> (indent: Int, ordered: Bool, text: String)? {
        var indent = 0
        var rest = Substring(line)
        while let ch = rest.first, ch == " " || ch == "\t" {
            indent += ch == "\t" ? 4 : 1
            rest = rest.dropFirst()
        }
        guard let first = rest.first else { return nil }
        if "-*+".contains(first), rest.dropFirst().first == " " {
            return (indent, false, String(rest.dropFirst(2)).trimmingCharacters(in: .whitespaces))
        }
        let digits = rest.prefix { $0.isNumber && $0.isASCII }
        if !digits.isEmpty, digits.count <= 9 {
            let after = rest.dropFirst(digits.count)
            if let punct = after.first, punct == "." || punct == ")", after.dropFirst().first == " " {
                return (indent, true, String(after.dropFirst(2)).trimmingCharacters(in: .whitespaces))
            }
        }
        return nil
    }

    // MARK: Inline

    static func inline(_ source: String) -> [InlineRun] {
        let chars = Array(source)
        var runs: [InlineRun] = []
        var buffer = ""
        var bold = false, italic = false, strike = false
        var i = 0

        func flush() {
            if !buffer.isEmpty {
                runs.append(InlineRun(text: buffer, bold: bold, italic: italic, strike: strike))
                buffer = ""
            }
        }
        func isWord(_ index: Int) -> Bool {
            index >= 0 && index < chars.count && (chars[index].isLetter || chars[index].isNumber)
        }

        while i < chars.count {
            let ch = chars[i]
            let next: Character? = i + 1 < chars.count ? chars[i + 1] : nil
            if ch == "\\", let next, "\\`*_{}[]()#+-.!|~>".contains(next) {
                buffer.append(next); i += 2; continue
            }
            if ch == "`" {
                if let close = chars[(i + 1)...].firstIndex(of: "`") {
                    flush()
                    runs.append(InlineRun(text: String(chars[(i + 1)..<close]), code: true))
                    i = close + 1
                    continue
                }
            }
            if (ch == "*" && next == "*") || (ch == "_" && next == "_" && !(isWord(i - 1) && isWord(i + 2))) {
                flush(); bold.toggle(); i += 2; continue
            }
            if ch == "~", next == "~" { flush(); strike.toggle(); i += 2; continue }
            if ch == "*" || (ch == "_" && !(isWord(i - 1) && isWord(i + 1))) {
                flush(); italic.toggle(); i += 1; continue
            }
            if ch == "[" || (ch == "!" && next == "[") {
                let start = ch == "!" ? i + 1 : i
                if let closeText = chars[start...].firstIndex(of: "]"), closeText + 1 < chars.count, chars[closeText + 1] == "(",
                   let closeURL = chars[(closeText + 2)...].firstIndex(of: ")") {
                    flush()
                    let label = String(chars[(start + 1)..<closeText])
                    let target = String(chars[(closeText + 2)..<closeURL]).trimmingCharacters(in: .whitespaces)
                    if ch == "!" {
                        runs.append(InlineRun(text: label.isEmpty ? target : label, bold: bold, italic: italic, strike: strike))
                    } else {
                        runs.append(InlineRun(text: label, bold: bold, italic: italic, strike: strike, link: target))
                    }
                    i = closeURL + 1
                    continue
                }
            }
            buffer.append(ch)
            i += 1
        }
        flush()
        return runs
    }

    static func plain(_ runs: [InlineRun]) -> String {
        runs.map { $0.text }.joined()
    }
}

/// Zip-based export formats of `Markdown`.
public enum MarkdownExportFormat: String, CaseIterable, Sendable {
    case docx, odt, epub

    public var fileExtension: String { rawValue }

    /// The zip entries of the package for `markdown`.
    public func entries(markdown: String, title: String? = nil) -> [(name: String, data: Data)] {
        switch self {
        case .docx: return DocxWriter.entries(markdown: markdown)
        case .odt: return OpenDocumentWriter.entries(markdown: markdown, title: title)
        case .epub: return EpubWriter.entries(markdown: markdown, title: title)
        }
    }

    /// Writes the package to `url` (needs the `zip` tool; throws `toolMissing` with an install hint otherwise).
    public func write(markdown: String, title: String? = nil, to url: URL) throws {
        try ShellZipArchive.write(entries: entries(markdown: markdown, title: title), to: url)
    }
}
