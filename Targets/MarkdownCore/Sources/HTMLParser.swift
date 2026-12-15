import Foundation

/// Converts HTML markup to Markdown text.
///
/// Supports common HTML elements including headings, paragraphs, emphasis,
/// strong, inline code, fenced code blocks, ordered and unordered lists,
/// blockquotes, links, images, tables, horizontal rules, and strikethrough.
public struct HTMLParser {

    public init() {}

    /// Convert an HTML string to Markdown.
    ///
    /// - Parameter html: The HTML string (full document or fragment).
    /// - Returns: A Markdown string.
    public func convertToMarkdown(_ html: String) -> String {
        let body = extractBody(html)
        let tokens = tokenize(body)
        return HTMLToMarkdownConverter(tokens: tokens).convert()
    }

    // MARK: - Body Extraction

    private func extractBody(_ html: String) -> String {
        let lower = html.lowercased()
        if let bodyTagRange = lower.range(of: "<body") {
            if let gtRange = html.range(of: ">", range: bodyTagRange.upperBound..<html.endIndex) {
                let content = html[gtRange.upperBound...]
                if let endRange = lower.range(of: "</body>",
                                              range: gtRange.upperBound..<html.endIndex) {
                    return String(html[gtRange.upperBound..<endRange.lowerBound])
                }
                return String(content)
            }
        }
        return html
    }

    // MARK: - Tokenizer

    private func tokenize(_ html: String) -> [HTMLToken] {
        var tokens: [HTMLToken] = []
        var i = html.startIndex
        var currentText = ""

        func flushText() {
            if !currentText.isEmpty {
                tokens.append(.text(currentText))
                currentText = ""
            }
        }

        while i < html.endIndex {
            let ch = html[i]
            if ch == "<" {
                flushText()
                let (token, next) = parseTag(html, from: html.index(after: i))
                if let token = token {
                    tokens.append(token)
                }
                i = next
            } else {
                currentText.append(ch)
                i = html.index(after: i)
            }
        }
        flushText()
        return tokens
    }

    /// Parse a tag starting right after the `<`. Returns the token and the
    /// index *after* the closing `>`.
    private func parseTag(_ html: String, from start: String.Index) -> (HTMLToken?, String.Index) {
        guard start < html.endIndex else { return (nil, html.endIndex) }

        // Find the closing `>`, respecting quoted attribute values.
        var i = start
        var inQuote: Character? = nil
        var raw = ""

        while i < html.endIndex {
            let ch = html[i]
            if let q = inQuote {
                raw.append(ch)
                if ch == q { inQuote = nil }
            } else if ch == "\"" || ch == "'" {
                inQuote = ch
                raw.append(ch)
            } else if ch == ">" {
                i = html.index(after: i)
                break
            } else {
                raw.append(ch)
            }
            i = html.index(after: i)
        }

        let trimmed = raw.trimmingCharacters(in: .whitespaces)

        // Comments and doctype
        if trimmed.hasPrefix("!") {
            return (nil, i)
        }

        // Closing tag
        if trimmed.hasPrefix("/") {
            let tagName = String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces).lowercased()
            return (.close(tag: tagName), i)
        }

        // Self-closing or opening tag
        let selfClosing = trimmed.hasSuffix("/")
        let content = selfClosing ? String(trimmed.dropLast()).trimmingCharacters(in: .whitespaces) : trimmed
        let (tagName, attrs) = parseTagNameAndAttributes(content)

        // Skip script / style content
        let lowerTag = tagName.lowercased()
        if lowerTag == "script" || lowerTag == "style" {
            let needle = "</\(lowerTag)"
            if let endRange = html.range(of: needle, options: .caseInsensitive, range: i..<html.endIndex),
               let gtRange = html.range(of: ">", range: endRange.upperBound..<html.endIndex) {
                return (nil, gtRange.upperBound)
            }
            return (nil, html.endIndex)
        }

        return (.open(tag: lowerTag, attributes: attrs, selfClosing: selfClosing), i)
    }

    private func parseTagNameAndAttributes(_ content: String) -> (String, [String: String]) {
        var scanner = content[content.startIndex...]
        // Tag name
        var name = ""
        while let first = scanner.first, !first.isWhitespace {
            name.append(first)
            scanner = scanner.dropFirst()
        }
        let attrs = parseAttributes(String(scanner))
        return (name.lowercased(), attrs)
    }

    private func parseAttributes(_ input: String) -> [String: String] {
        var attrs: [String: String] = [:]
        var remaining = input[input.startIndex...].trimmingCharacters(in: .whitespaces)[...]

        while !remaining.isEmpty {
            // Skip whitespace
            remaining = remaining.drop(while: { $0.isWhitespace })[...]
            guard !remaining.isEmpty else { break }

            // Read attribute name
            var attrName = ""
            while let ch = remaining.first, ch != "=" && !ch.isWhitespace {
                attrName.append(ch)
                remaining = remaining.dropFirst()
            }
            remaining = remaining.drop(while: { $0.isWhitespace })[...]
            guard remaining.first == "=" else {
                if !attrName.isEmpty {
                    attrs[attrName.lowercased()] = ""
                }
                continue
            }
            remaining = remaining.dropFirst() // consume `=`
            remaining = remaining.drop(while: { $0.isWhitespace })[...]

            var value = ""
            if let quote = remaining.first, quote == "\"" || quote == "'" {
                remaining = remaining.dropFirst()
                while let ch = remaining.first, ch != quote {
                    value.append(ch)
                    remaining = remaining.dropFirst()
                }
                if !remaining.isEmpty { remaining = remaining.dropFirst() } // closing quote
            } else {
                while let ch = remaining.first, !ch.isWhitespace {
                    value.append(ch)
                    remaining = remaining.dropFirst()
                }
            }
            if !attrName.isEmpty {
                attrs[attrName.lowercased()] = value
            }
        }
        return attrs
    }
}

// MARK: - Token Type

private enum HTMLToken {
    case text(String)
    case open(tag: String, attributes: [String: String], selfClosing: Bool)
    case close(tag: String)
}

// MARK: - Converter

private class HTMLToMarkdownConverter {
    let tokens: [HTMLToken]

    // Output management
    private var lines: [String] = []
    private var currentLine = ""
    private var blankPending = false

    // Block context
    private var listStack: [(ordered: Bool, counter: Int)] = []
    private var blockquoteDepth = 0
    private var inPre = false
    private var inPreCode = false

    // Inline formatting counters
    private var boldDepth = 0
    private var italicDepth = 0
    private var strikeDepth = 0
    private var inInlineCode = false

    // Link / image buffering
    private var linkStack: [(href: String, buffer: String)] = []

    // Table state
    private struct TableState {
        var headers: [String] = []
        var rows: [[String]] = []
        var currentRow: [String] = []
        var currentCell = ""
        var inHeader = false
    }
    private var tableState: TableState?

    // mark / sup / sub / u depth counters
    private var markDepth = 0
    private var supDepth = 0
    private var subDepth = 0
    private var uDepth = 0

    // figure / figcaption state
    private var inFigure = false
    private var figureSrc = ""
    private var figureAlt = ""
    private var inFigcaption = false
    private var figcaptionBuffer = ""

    // details / summary state
    private var inDetails = false
    private var inSummary = false
    private var summaryBuffer = ""
    private var detailsContentLines: [String] = []

    // abbr state
    private var inAbbr = false
    private var abbrTitle = ""
    private var abbrBuffer = ""
    private var abbrDefs: [(abbr: String, title: String)] = []

    // math inline / display state
    private var inMathInline = false
    private var inMathDisplay = false

    init(tokens: [HTMLToken]) {
        self.tokens = tokens
    }

    // MARK: - Entry Point

    func convert() -> String {
        for token in tokens {
            switch token {
            case .text(let t):
                handleText(t)
            case .open(let tag, let attrs, let isSelfClosing):
                handleOpen(tag: tag, attrs: attrs, selfClosing: isSelfClosing)
            case .close(let tag):
                handleClose(tag: tag)
            }
        }
        flushCurrentLine()
        var result = lines.joined(separator: "\n")
            .trimmingCharacters(in: .newlines)
        if !abbrDefs.isEmpty {
            result += "\n"
            for def in abbrDefs {
                result += "\n*[\(def.abbr)]: \(def.title)"
            }
        }
        return result
    }

    // MARK: - Text Handling

    private func handleText(_ text: String) {
        if inPre {
            appendToOutput(text)
            return
        }
        if tableState != nil {
            tableState!.currentCell += collapseWhitespace(text)
            return
        }
        if inFigcaption {
            figcaptionBuffer += text
            return
        }
        if inSummary {
            summaryBuffer += text
            return
        }
        if inAbbr {
            abbrBuffer += text
            return
        }
        if inMathInline || inMathDisplay {
            appendInline(text)
            return
        }
        let collapsed = collapseWhitespace(text)
        guard !collapsed.isEmpty else { return }
        appendInline(collapsed)
    }

    private func collapseWhitespace(_ text: String) -> String {
        let decoded = decodeEntities(text)
        // Collapse runs of whitespace (including newlines) to single space
        let result = decoded.components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return result
    }

    // MARK: - Open Tag Handling

    private func handleOpen(tag: String, attrs: [String: String], selfClosing: Bool) {
        switch tag {
        // Headings
        case "h1", "h2", "h3", "h4", "h5", "h6":
            guard let lastChar = tag.last, let level = Int(String(lastChar)) else { break }
            startBlock()
            let prefix = String(repeating: "#", count: level) + " "
            appendInline(prefix)

        // Paragraph
        case "p":
            startBlock()

        // Preformatted
        case "pre":
            inPre = true
            startBlock()

        case "code":
            if inPre {
                // The language class is in the form "language-xxx"
                inPreCode = true
                if let cls = attrs["class"], cls.hasPrefix("language-") {
                    let lang = String(cls.dropFirst("language-".count))
                    appendToOutput("```\(lang)\n")
                } else {
                    appendToOutput("```\n")
                }
            } else {
                inInlineCode = true
                appendInline("`")
            }

        // Emphasis / strong
        case "strong", "b":
            boldDepth += 1
            if boldDepth == 1 { appendInline("**") }

        case "em", "i":
            italicDepth += 1
            if italicDepth == 1 { appendInline("*") }

        case "del", "s", "strike":
            strikeDepth += 1
            if strikeDepth == 1 { appendInline("~~") }

        // Link
        case "a":
            let href = attrs["href"] ?? ""
            // Push a link frame so we can wrap the inner text
            linkStack.append((href: href, buffer: ""))

        // Image
        case "img":
            let src = attrs["src"] ?? ""
            let alt = attrs["alt"] ?? ""
            if inFigure {
                figureSrc = src
                figureAlt = alt
            } else {
                appendInline("![\(alt)](\(src))")
            }

        // Horizontal rule
        case "hr":
            startBlock()
            appendToOutput("---")
            endBlock()

        // Line break
        case "br":
            if inPre {
                appendToOutput("\n")
            } else {
                appendInline("  \n")
            }

        // Lists
        case "ul":
            listStack.append((ordered: false, counter: 0))
        case "ol":
            listStack.append((ordered: true, counter: 0))
        case "li":
            flushCurrentLine()
            if blankPending { blankPending = false }
            let indent = String(repeating: "  ", count: max(0, listStack.count - 1))
            if let list = listStack.last {
                if list.ordered {
                    let n = list.counter + 1
                    listStack[listStack.count - 1].counter = n
                    appendToOutput("\(indent)\(n). ")
                } else {
                    appendToOutput("\(indent)- ")
                }
            } else {
                appendToOutput("- ")
            }

        // Blockquote
        case "blockquote":
            blockquoteDepth += 1
            startBlock()

        // Table
        case "table":
            tableState = TableState()
        case "thead":
            tableState?.inHeader = true
        case "tbody":
            tableState?.inHeader = false
        case "tr":
            tableState?.currentRow = []
        case "th", "td":
            tableState?.currentCell = ""

        // mark
        case "mark":
            markDepth += 1
            if markDepth == 1 { appendInline("==") }

        // sup / sub
        case "sup":
            supDepth += 1
            if supDepth == 1 { appendInline("^") }
        case "sub":
            subDepth += 1
            if subDepth == 1 { appendInline("~") }

        // underline
        case "u":
            uDepth += 1
            if uDepth == 1 { appendInline("<u>") }

        // figure / figcaption
        case "figure":
            inFigure = true
            figureSrc = ""
            figureAlt = ""
        case "figcaption":
            inFigcaption = true
            figcaptionBuffer = ""

        // details / summary
        case "details":
            inDetails = true
            summaryBuffer = ""
            detailsContentLines = []
        case "summary":
            inSummary = true
            summaryBuffer = ""

        // abbr
        case "abbr":
            inAbbr = true
            abbrTitle = attrs["title"] ?? ""
            abbrBuffer = ""

        // math spans
        case "span":
            if let cls = attrs["class"] {
                if cls == "math inline" {
                    inMathInline = true
                    appendInline("$")
                }
            }
        case "div":
            if let cls = attrs["class"] {
                if cls == "math display" {
                    inMathDisplay = true
                    startBlock()
                    appendToOutput("$$")
                    endBlock()
                }
            }

        default:
            break
        }

        if selfClosing {
            handleClose(tag: tag)
        }
    }

    // MARK: - Close Tag Handling

    private func handleClose(tag: String) {
        switch tag {
        // Headings and paragraphs
        case "h1", "h2", "h3", "h4", "h5", "h6", "p":
            endBlock()

        // Preformatted
        case "pre":
            if !inPreCode {
                // bare <pre> without inner <code>
                appendToOutput("\n```")
            }
            inPre = false
            endBlock()

        case "code":
            if inPre {
                if inPreCode {
                    appendToOutput("\n```")
                    inPreCode = false
                }
            } else {
                appendInline("`")
                inInlineCode = false
            }

        case "strong", "b":
            if boldDepth == 1 { appendInline("**") }
            boldDepth = max(0, boldDepth - 1)

        case "em", "i":
            if italicDepth == 1 { appendInline("*") }
            italicDepth = max(0, italicDepth - 1)

        case "del", "s", "strike":
            if strikeDepth == 1 { appendInline("~~") }
            strikeDepth = max(0, strikeDepth - 1)

        case "a":
            if let frame = linkStack.popLast() {
                let linkMarkdown = "[\(frame.buffer)](\(frame.href))"
                appendInline(linkMarkdown)
            }

        case "ul", "ol":
            if !listStack.isEmpty { listStack.removeLast() }
            if listStack.isEmpty { endBlock() }

        case "li":
            flushCurrentLine()

        case "blockquote":
            blockquoteDepth = max(0, blockquoteDepth - 1)
            endBlock()

        case "th", "td":
            guard var state = tableState else { break }
            state.currentRow.append(state.currentCell.trimmingCharacters(in: .whitespaces))
            state.currentCell = ""
            tableState = state

        case "tr":
            guard var state = tableState else { break }
            if state.inHeader {
                state.headers = state.currentRow
            } else {
                state.rows.append(state.currentRow)
            }
            state.currentRow = []
            tableState = state

        case "table":
            flushTable()
            tableState = nil

        case "mark":
            if markDepth == 1 { appendInline("==") }
            markDepth = max(0, markDepth - 1)

        case "sup":
            if supDepth == 1 { appendInline("^") }
            supDepth = max(0, supDepth - 1)

        case "sub":
            if subDepth == 1 { appendInline("~") }
            subDepth = max(0, subDepth - 1)

        case "u":
            if uDepth == 1 { appendInline("</u>") }
            uDepth = max(0, uDepth - 1)

        case "figcaption":
            inFigcaption = false

        case "figure":
            // If we have an img inside, emit ![caption](src)
            if !figureSrc.isEmpty {
                let caption = figcaptionBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
                startBlock()
                appendInline("![\(caption)](\(figureSrc))")
                endBlock()
            }
            inFigure = false
            figureSrc = ""
            figureAlt = ""
            figcaptionBuffer = ""

        case "summary":
            inSummary = false

        case "details":
            let title = summaryBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
            startBlock()
            appendToOutput("::: details \(title)")
            endBlock()
            for dl in detailsContentLines {
                lines.append(dl)
            }
            startBlock()
            appendToOutput(":::")
            endBlock()
            inDetails = false
            summaryBuffer = ""
            detailsContentLines = []

        case "abbr":
            let text = abbrBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
            appendInline(text)
            if !abbrTitle.isEmpty && !text.isEmpty {
                if !abbrDefs.contains(where: { $0.abbr == text }) {
                    abbrDefs.append((abbr: text, title: abbrTitle))
                }
            }
            inAbbr = false
            abbrBuffer = ""
            abbrTitle = ""

        case "span":
            if inMathInline {
                appendInline("$")
                inMathInline = false
            }

        case "div":
            if inMathDisplay {
                startBlock()
                appendToOutput("$$")
                endBlock()
                inMathDisplay = false
            }

        default:
            break
        }
    }

    // MARK: - Output Helpers

    private func appendInline(_ text: String) {
        if !linkStack.isEmpty {
            linkStack[linkStack.count - 1].buffer += text
        } else {
            currentLine += text
        }
    }

    private func appendToOutput(_ text: String) {
        // In pre-mode write directly to lines, splitting on newlines
        if inPre {
            let parts = text.components(separatedBy: "\n")
            for (idx, part) in parts.enumerated() {
                if idx == 0 {
                    currentLine += part
                } else {
                    lines.append(currentLine)
                    currentLine = part
                }
            }
        } else {
            currentLine += text
        }
    }

    private func startBlock() {
        flushCurrentLine()
        if blankPending {
            lines.append("")
            blankPending = false
        }
    }

    private func endBlock() {
        flushCurrentLine()
        blankPending = true
    }

    private func flushCurrentLine() {
        let prefix = blockquotePrefix()
        let line = prefix + currentLine
        if !line.trimmingCharacters(in: .whitespaces).isEmpty || inPre {
            lines.append(line)
        }
        currentLine = ""
    }

    private func blockquotePrefix() -> String {
        guard blockquoteDepth > 0 else { return "" }
        return String(repeating: "> ", count: blockquoteDepth)
    }

    // MARK: - Table Rendering

    private func flushTable() {
        guard let state = tableState, !state.headers.isEmpty else { return }
        startBlock()
        let headerRow = "| " + state.headers.joined(separator: " | ") + " |"
        let separator = "| " + state.headers.map { _ in "---" }.joined(separator: " | ") + " |"
        lines.append(headerRow)
        lines.append(separator)
        for row in state.rows {
            // Pad/trim row to match header column count
            var cells = row
            while cells.count < state.headers.count { cells.append("") }
            cells = Array(cells.prefix(state.headers.count))
            lines.append("| " + cells.joined(separator: " | ") + " |")
        }
        blankPending = true
    }
}

// MARK: - HTML Entity Decoding

private func decodeEntities(_ text: String) -> String {
    var result = text
    let named: [(String, String)] = [
        ("&amp;",   "&"),
        ("&lt;",    "<"),
        ("&gt;",    ">"),
        ("&quot;",  "\""),
        ("&apos;",  "'"),
        ("&nbsp;",  " "),
        ("&#160;",  " "),
        ("&#39;",   "'"),
        ("&#34;",   "\""),
    ]
    for (entity, replacement) in named {
        result = result.replacingOccurrences(of: entity, with: replacement)
    }
    // Numeric decimal entities &#N;
    if let regex = try? NSRegularExpression(pattern: "&#(\\d+);") {
        let ns = result as NSString
        let matches = regex.matches(in: result, range: NSRange(location: 0, length: ns.length))
        for match in matches.reversed() {
            guard let fullRange = Range(match.range(at: 0), in: result),
                  let numRange = Range(match.range(at: 1), in: result),
                  let codePoint = UInt32(result[numRange]),
                  let scalar = Unicode.Scalar(codePoint) else { continue }
            result.replaceSubrange(fullRange, with: String(scalar))
        }
    }
    return result
}
