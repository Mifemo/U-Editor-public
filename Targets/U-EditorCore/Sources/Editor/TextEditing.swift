import Foundation

/// Pure, UI-free text-editing commands for the editor (ported from the Xcode-Markdown editor and extended):
/// format toggles for Markdown / LaTeX / HTML, list continuation and renumbering, smart typography,
/// join / delete lines and "select next occurrence".
///
/// Every function works on a plain `String` plus UTF-16 (`NSString`) ranges and returns an `Edit` describing a
/// single replacement in the ORIGINAL text together with the selection to set in the NEW text, so an
/// `NSTextView` subclass can apply it with `shouldChangeText(in:replacementString:)` /
/// `replaceCharacters(in:with:)` / `didChangeText()` / `setSelectedRange(_:)` as one undoable step.
/// Line breaks are assumed to be `\n`.
enum TextEditing {

    // MARK: - Types

    /// One replacement in the original text plus the selection to apply afterwards.
    struct Edit: Equatable {
        /// Range in the ORIGINAL text (UTF-16) to replace.
        var range: NSRange
        /// Replacement string for `range`.
        var replacement: String
        /// Selection (UTF-16, in the NEW text) after the edit.
        var selection: NSRange
    }

    /// The markup flavour the formatting commands produce.
    enum DocumentKind: Equatable {
        case markdown
        case latex
        case html
        case other

        /// Maps an editor language id (e.g. "markdown", "latex", "html") to a document kind.
        static func from(languageId: String?) -> DocumentKind {
            switch (languageId ?? "").lowercased() {
            case "markdown", "md", "mdown", "mkd", "mkdn", "mdx", "rmarkdown":
                return .markdown
            case "latex", "tex":
                return .latex
            case "html", "htm", "xhtml":
                return .html
            default:
                return .other
            }
        }
    }

    /// A formatting command.
    enum FormattingStyle: Equatable {
        case bold
        case italic
        case code
        case strikethrough
        case underline
        case link
        case heading(Int)
        case quote
        case bulletList
        case numberedList
        case taskList
        case codeBlock
        case math
        case highlight
    }

    // MARK: - Formatting toggles

    /// Toggles `style` on the selection (or the word at an empty caret, or the touched lines for line styles).
    /// Returns nil for `.other` documents and when there is nothing to do.
    static func toggle(_ style: FormattingStyle, in text: String, selection: NSRange, kind: DocumentKind) -> Edit? {
        let ns = text as NSString
        let sel = clamp(selection, length: ns.length)
        switch kind {
        case .other:
            return nil
        case .markdown:
            return toggleMarkdown(style, ns: ns, selection: sel)
        case .latex:
            return toggleLaTeX(style, ns: ns, selection: sel)
        case .html:
            return toggleHTML(style, ns: ns, selection: sel)
        }
    }

    private static func toggleMarkdown(_ style: FormattingStyle, ns: NSString, selection sel: NSRange) -> Edit? {
        switch style {
        case .bold:
            return toggleInline(ns, selection: sel, open: "**", close: "**")
        case .italic:
            return toggleInline(ns, selection: sel, open: "*", close: "*")
        case .code:
            return toggleInline(ns, selection: sel, open: "`", close: "`")
        case .strikethrough:
            return toggleInline(ns, selection: sel, open: "~~", close: "~~")
        case .underline:
            return toggleInline(ns, selection: sel, open: "<u>", close: "</u>")
        case .highlight:
            return toggleInline(ns, selection: sel, open: "==", close: "==")
        case .math:
            return toggleInline(ns, selection: sel, open: "$", close: "$")
        case .link:
            return toggleMarkdownLink(ns, selection: sel)
        case .heading(let level):
            return toggleMarkdownHeading(ns, selection: sel, level: level)
        case .quote:
            return toggleMarkdownQuote(ns, selection: sel)
        case .bulletList:
            return toggleMarkdownList(ns, selection: sel, target: .bullet)
        case .numberedList:
            return toggleMarkdownList(ns, selection: sel, target: .ordered)
        case .taskList:
            return toggleMarkdownList(ns, selection: sel, target: .task)
        case .codeBlock:
            return toggleMarkdownCodeBlock(ns, selection: sel)
        }
    }

    private static func toggleLaTeX(_ style: FormattingStyle, ns: NSString, selection sel: NSRange) -> Edit? {
        switch style {
        case .bold:
            return toggleInline(ns, selection: sel, open: "\\textbf{", close: "}")
        case .italic:
            return toggleInline(ns, selection: sel, open: "\\textit{", close: "}")
        case .code:
            return toggleInline(ns, selection: sel, open: "\\texttt{", close: "}")
        case .strikethrough:
            return toggleInline(ns, selection: sel, open: "\\sout{", close: "}")
        case .underline:
            return toggleInline(ns, selection: sel, open: "\\underline{", close: "}")
        case .highlight:
            return toggleInline(ns, selection: sel, open: "\\hl{", close: "}")
        case .math:
            return toggleInline(ns, selection: sel, open: "$", close: "$")
        case .link:
            return toggleTaggedLink(ns, selection: sel, start: "\\href{", middle: "}{", close: "}")
        case .heading(let level):
            return toggleWrappedHeading(ns, selection: sel, level: level, kind: .latex)
        case .quote:
            return toggleBlock(ns, selection: sel, spec: BlockSpec(
                begin: "\\begin{quote}", end: "\\end{quote}",
                beginPrefixes: ["\\begin{quote}"], endPrefix: "\\end{quote}",
                itemPrefix: nil, itemSuffix: ""), kind: .latex)
        case .bulletList:
            return toggleBlock(ns, selection: sel, spec: BlockSpec(
                begin: "\\begin{itemize}", end: "\\end{itemize}",
                beginPrefixes: ["\\begin{itemize}"], endPrefix: "\\end{itemize}",
                itemPrefix: "\\item ", itemSuffix: ""), kind: .latex)
        case .numberedList:
            return toggleBlock(ns, selection: sel, spec: BlockSpec(
                begin: "\\begin{enumerate}", end: "\\end{enumerate}",
                beginPrefixes: ["\\begin{enumerate}"], endPrefix: "\\end{enumerate}",
                itemPrefix: "\\item ", itemSuffix: ""), kind: .latex)
        case .taskList:
            return toggleBlock(ns, selection: sel, spec: BlockSpec(
                begin: "\\begin{itemize}", end: "\\end{itemize}",
                beginPrefixes: ["\\begin{itemize}"], endPrefix: "\\end{itemize}",
                itemPrefix: "\\item[$\\square$] ", itemSuffix: ""), kind: .latex)
        case .codeBlock:
            return toggleBlock(ns, selection: sel, spec: BlockSpec(
                begin: "\\begin{verbatim}", end: "\\end{verbatim}",
                beginPrefixes: ["\\begin{verbatim}"], endPrefix: "\\end{verbatim}",
                itemPrefix: nil, itemSuffix: ""), kind: .latex)
        }
    }

    private static func toggleHTML(_ style: FormattingStyle, ns: NSString, selection sel: NSRange) -> Edit? {
        switch style {
        case .bold:
            return toggleInline(ns, selection: sel, open: "<strong>", close: "</strong>")
        case .italic:
            return toggleInline(ns, selection: sel, open: "<em>", close: "</em>")
        case .code:
            return toggleInline(ns, selection: sel, open: "<code>", close: "</code>")
        case .strikethrough:
            return toggleInline(ns, selection: sel, open: "<del>", close: "</del>")
        case .underline:
            return toggleInline(ns, selection: sel, open: "<u>", close: "</u>")
        case .highlight:
            return toggleInline(ns, selection: sel, open: "<mark>", close: "</mark>")
        case .math:
            return toggleInline(ns, selection: sel, open: "\\(", close: "\\)")
        case .link:
            return toggleTaggedLink(ns, selection: sel, start: "<a href=\"", middle: "\">", close: "</a>")
        case .heading(let level):
            return toggleWrappedHeading(ns, selection: sel, level: level, kind: .html)
        case .quote:
            return toggleBlock(ns, selection: sel, spec: BlockSpec(
                begin: "<blockquote>", end: "</blockquote>",
                beginPrefixes: ["<blockquote>", "<blockquote "], endPrefix: "</blockquote>",
                itemPrefix: nil, itemSuffix: ""), kind: .html)
        case .bulletList:
            return toggleBlock(ns, selection: sel, spec: BlockSpec(
                begin: "<ul>", end: "</ul>",
                beginPrefixes: ["<ul>", "<ul "], endPrefix: "</ul>",
                itemPrefix: "<li>", itemSuffix: "</li>"), kind: .html)
        case .numberedList:
            return toggleBlock(ns, selection: sel, spec: BlockSpec(
                begin: "<ol>", end: "</ol>",
                beginPrefixes: ["<ol>", "<ol "], endPrefix: "</ol>",
                itemPrefix: "<li>", itemSuffix: "</li>"), kind: .html)
        case .taskList:
            return toggleBlock(ns, selection: sel, spec: BlockSpec(
                begin: "<ul>", end: "</ul>",
                beginPrefixes: ["<ul>", "<ul "], endPrefix: "</ul>",
                itemPrefix: "<li>" + htmlCheckbox + " ", itemSuffix: "</li>"), kind: .html)
        case .codeBlock:
            return toggleInline(ns, selection: sel, open: "<pre><code>", close: "</code></pre>")
        }
    }

    private static let htmlCheckbox = "<input type=\"checkbox\">"

    // MARK: Inline wrap

    /// Wraps / unwraps `open`…`close` around the selection, the word at an empty caret, or inserts an empty pair.
    private static func toggleInline(_ ns: NSString, selection sel: NSRange, open: String, close: String) -> Edit {
        let oLen = (open as NSString).length
        let cLen = (close as NSString).length

        if sel.length > 0 {
            // Markers just outside the selection → remove them.
            if isWrapped(ns, inner: sel, open: open, close: close) {
                let outer = NSRange(location: sel.location - oLen, length: sel.length + oLen + cLen)
                return Edit(range: outer,
                            replacement: ns.substring(with: sel),
                            selection: NSRange(location: outer.location, length: sel.length))
            }
            // Markers are part of the selection → remove them.
            let selected = ns.substring(with: sel) as NSString
            if selected.length >= oLen + cLen && selected.hasPrefix(open) && selected.hasSuffix(close) {
                let inner = NSRange(location: sel.location + oLen, length: sel.length - oLen - cLen)
                if markerRunsAllowUnwrap(ns, inner: inner, open: open, close: close) {
                    return Edit(range: sel,
                                replacement: ns.substring(with: inner),
                                selection: NSRange(location: sel.location, length: inner.length))
                }
            }
            return Edit(range: sel,
                        replacement: open + ns.substring(with: sel) + close,
                        selection: NSRange(location: sel.location + oLen, length: sel.length))
        }

        let caret = sel.location
        if let word = wordRangeNS(at: caret, ns) {
            let wordText = ns.substring(with: word)
            if isWrapped(ns, inner: word, open: open, close: close) {
                let outer = NSRange(location: word.location - oLen, length: word.length + oLen + cLen)
                return Edit(range: outer,
                            replacement: wordText,
                            selection: NSRange(location: caret - oLen, length: 0))
            }
            return Edit(range: word,
                        replacement: open + wordText + close,
                        selection: NSRange(location: caret + oLen, length: 0))
        }

        // Caret inside an empty pair → remove the pair.
        if isWrapped(ns, inner: NSRange(location: caret, length: 0), open: open, close: close) {
            return Edit(range: NSRange(location: caret - oLen, length: oLen + cLen),
                        replacement: "",
                        selection: NSRange(location: caret - oLen, length: 0))
        }
        return Edit(range: NSRange(location: caret, length: 0),
                    replacement: open + close,
                    selection: NSRange(location: caret + oLen, length: 0))
    }

    /// True when `open` ends right before `inner` and `close` starts right after it.
    private static func isWrapped(_ ns: NSString, inner: NSRange, open: String, close: String) -> Bool {
        let oLen = (open as NSString).length
        let cLen = (close as NSString).length
        guard inner.location >= oLen, NSMaxRange(inner) + cLen <= ns.length else { return false }
        let before = ns.substring(with: NSRange(location: inner.location - oLen, length: oLen))
        let after = ns.substring(with: NSRange(location: NSMaxRange(inner), length: cLen))
        guard before == open, after == close else { return false }
        return markerRunsAllowUnwrap(ns, inner: inner, open: open, close: close)
    }

    /// For the single-character Markdown emphasis markers (`*`, `_`) the marker runs around `inner` must have
    /// odd length, so italic on `**bold**` adds emphasis (`***bold***`) instead of stripping one star.
    private static func markerRunsAllowUnwrap(_ ns: NSString, inner: NSRange, open: String, close: String) -> Bool {
        guard open == close, open == "*" || open == "_" else { return true }
        let marker = (open as NSString).character(at: 0)
        var before = 0
        var i = inner.location
        while i > 0 && ns.character(at: i - 1) == marker {
            before += 1
            i -= 1
        }
        var after = 0
        var j = NSMaxRange(inner)
        while j < ns.length && ns.character(at: j) == marker {
            after += 1
            j += 1
        }
        return before % 2 == 1 && after % 2 == 1
    }

    // MARK: Links

    /// Markdown `[text](url)`: wraps the selection / word and selects "url"; unwraps an existing link;
    /// inserts `[text](url)` with "text" selected when there is nothing to wrap.
    private static func toggleMarkdownLink(_ ns: NSString, selection sel: NSRange) -> Edit {
        var target = sel
        if target.length == 0, let word = wordRangeNS(at: sel.location, ns) {
            target = word
        }
        if target.length == 0 {
            return Edit(range: sel,
                        replacement: "[text](url)",
                        selection: NSRange(location: sel.location + 1, length: 4))
        }

        // The selection is the label of a link: `[` before, `](…)` after.
        if target.location >= 1 && ns.character(at: target.location - 1) == 91 {
            let after = NSMaxRange(target)
            if after + 1 < ns.length && ns.character(at: after) == 93 && ns.character(at: after + 1) == 40 {
                var j = after + 2
                while j < ns.length {
                    let c = ns.character(at: j)
                    if c == 41 || c == 10 { break }
                    j += 1
                }
                if j < ns.length && ns.character(at: j) == 41 {
                    let outer = NSRange(location: target.location - 1, length: j + 1 - (target.location - 1))
                    return Edit(range: outer,
                                replacement: ns.substring(with: target),
                                selection: NSRange(location: outer.location, length: target.length))
                }
            }
        }

        // The selection is a whole link `[label](url)`.
        let selected = ns.substring(with: target) as NSString
        if selected.length >= 4 && selected.hasPrefix("[") && selected.hasSuffix(")") {
            let middle = selected.range(of: "](", options: [.literal, .backwards])
            if middle.location != NSNotFound && middle.location >= 1 {
                let label = selected.substring(with: NSRange(location: 1, length: middle.location - 1))
                return Edit(range: target,
                            replacement: label,
                            selection: NSRange(location: target.location, length: (label as NSString).length))
            }
        }

        let label = ns.substring(with: target)
        let urlLocation = target.location + 1 + target.length + 2
        return Edit(range: target,
                    replacement: "[" + label + "](url)",
                    selection: NSRange(location: urlLocation, length: 3))
    }

    /// LaTeX `\href{url}{text}` / HTML `<a href="url">text</a>`: `start` + url + `middle` + text + `close`.
    private static func toggleTaggedLink(_ ns: NSString, selection sel: NSRange,
                                         start: String, middle: String, close: String) -> Edit {
        let startLen = (start as NSString).length
        let middleLen = (middle as NSString).length
        let closeLen = (close as NSString).length

        var target = sel
        if target.length == 0, let word = wordRangeNS(at: sel.location, ns) {
            target = word
        }
        if target.length == 0 {
            return Edit(range: sel,
                        replacement: start + "url" + middle + "text" + close,
                        selection: NSRange(location: sel.location + startLen + 3 + middleLen, length: 4))
        }

        // Unwrap when the target is the text part of a link on this line.
        let after = NSMaxRange(target)
        if after + closeLen <= ns.length,
           ns.substring(with: NSRange(location: after, length: closeLen)) == close {
            let line = lineContentRange(ns, at: target.location)
            let prefix = ns.substring(with: NSRange(location: line.location,
                                                    length: target.location - line.location)) as NSString
            if prefix.hasSuffix(middle) {
                let body = prefix.substring(to: prefix.length - middleLen) as NSString
                let found = body.range(of: start, options: [.literal, .backwards])
                if found.location != NSNotFound {
                    let url = body.substring(from: found.location + startLen) as NSString
                    let forbidden = (middle as NSString).substring(to: 1)
                    if url.range(of: forbidden, options: .literal).location == NSNotFound {
                        let outerStart = line.location + found.location
                        let outer = NSRange(location: outerStart, length: after + closeLen - outerStart)
                        return Edit(range: outer,
                                    replacement: ns.substring(with: target),
                                    selection: NSRange(location: outerStart, length: target.length))
                    }
                }
            }
        }

        let label = ns.substring(with: target)
        return Edit(range: target,
                    replacement: start + "url" + middle + label + close,
                    selection: NSRange(location: target.location + startLen, length: 3))
    }

    // MARK: Markdown line prefixes (headings, quotes, lists)

    /// Replaces a line's first `oldLength` UTF-16 units with `newPrefix`.
    private struct PrefixChange {
        var oldLength: Int
        var newPrefix: String
    }

    private static func toggleMarkdownHeading(_ ns: NSString, selection sel: NSRange, level: Int) -> Edit? {
        let target = min(max(level, 1), 6)
        let block = touchedBlock(ns, selection: sel)
        let lines = ns.substring(with: block).components(separatedBy: "\n")
        let considered = consideredIndexes(lines)
        guard !considered.isEmpty else { return nil }
        let headings = lines.map { markdownHeadingPrefix($0 as NSString) }
        let allAtLevel = considered.allSatisfy { headings[$0]?.level == target }
        let hashes = String(repeating: "#", count: target) + " "
        var changes = [PrefixChange?](repeating: nil, count: lines.count)
        for index in considered {
            if allAtLevel {
                if let heading = headings[index] {
                    changes[index] = PrefixChange(oldLength: heading.length, newPrefix: "")
                }
            } else {
                changes[index] = PrefixChange(oldLength: headings[index]?.length ?? 0, newPrefix: hashes)
            }
        }
        return applyPrefixChanges(block: block, selection: sel, lines: lines, changes: changes)
    }

    private static func toggleMarkdownQuote(_ ns: NSString, selection sel: NSRange) -> Edit? {
        let block = touchedBlock(ns, selection: sel)
        let lines = ns.substring(with: block).components(separatedBy: "\n")
        let considered = consideredIndexes(lines)
        guard !considered.isEmpty else { return nil }
        let prefixes = lines.map { singleQuotePrefixLength($0 as NSString) }
        let allQuoted = considered.allSatisfy { prefixes[$0] != nil }
        var changes = [PrefixChange?](repeating: nil, count: lines.count)
        for index in considered {
            if allQuoted {
                if let length = prefixes[index] {
                    changes[index] = PrefixChange(oldLength: length, newPrefix: "")
                }
            } else if prefixes[index] == nil {
                changes[index] = PrefixChange(oldLength: 0, newPrefix: "> ")
            }
        }
        return applyPrefixChanges(block: block, selection: sel, lines: lines, changes: changes)
    }

    private static func toggleMarkdownList(_ ns: NSString, selection sel: NSRange, target: ListKind) -> Edit? {
        let block = touchedBlock(ns, selection: sel)
        let lines = ns.substring(with: block).components(separatedBy: "\n")
        let considered = consideredIndexes(lines)
        guard !considered.isEmpty else { return nil }
        let items = lines.map { parseListItem($0 as NSString) }
        let allTarget = considered.allSatisfy { items[$0]?.kind == target }
        var changes = [PrefixChange?](repeating: nil, count: lines.count)
        var number = 1
        for index in considered {
            let line = lines[index] as NSString
            let wsLength = leadingWhitespaceLength(line)
            let ws = line.substring(to: wsLength)
            let oldLength = items[index]?.contentStart ?? wsLength
            if allTarget {
                if let item = items[index] {
                    changes[index] = PrefixChange(oldLength: item.contentStart, newPrefix: item.indent)
                }
                continue
            }
            switch target {
            case .bullet:
                changes[index] = PrefixChange(oldLength: oldLength, newPrefix: ws + "- ")
            case .ordered:
                changes[index] = PrefixChange(oldLength: oldLength, newPrefix: ws + String(number) + ". ")
                number += 1
            case .task:
                if let item = items[index], item.kind == .task {
                    continue
                }
                changes[index] = PrefixChange(oldLength: oldLength, newPrefix: ws + "- [ ] ")
            }
        }
        return applyPrefixChanges(block: block, selection: sel, lines: lines, changes: changes)
    }

    /// Applies per-line prefix changes to the lines of `block`. A single-line edit keeps the caret / selection
    /// relative to the line content; a multi-line edit selects the whole rewritten block.
    private static func applyPrefixChanges(block: NSRange, selection: NSRange, lines: [String],
                                           changes: [PrefixChange?]) -> Edit? {
        var newLines: [String] = []
        var anyChange = false
        for (index, line) in lines.enumerated() {
            if index < changes.count, let change = changes[index] {
                let lineNS = line as NSString
                let oldLength = min(change.oldLength, lineNS.length)
                newLines.append(change.newPrefix + lineNS.substring(from: oldLength))
                anyChange = true
            } else {
                newLines.append(line)
            }
        }
        guard anyChange else { return nil }
        let replacement = newLines.joined(separator: "\n")

        var newSelection = NSRange(location: block.location, length: (replacement as NSString).length)
        if lines.count == 1, let change = changes[0] {
            let newPrefixLength = (change.newPrefix as NSString).length
            let delta = newPrefixLength - change.oldLength
            let lineStart = block.location
            let oldLength = change.oldLength
            let mapPosition: (Int) -> Int = { position in
                if position - lineStart >= oldLength {
                    return position + delta
                }
                return lineStart + newPrefixLength
            }
            let start = mapPosition(selection.location)
            let end = mapPosition(NSMaxRange(selection))
            newSelection = NSRange(location: start, length: max(0, end - start))
        }
        return Edit(range: block, replacement: replacement, selection: newSelection)
    }

    /// `#`…`######` followed by whitespace (or the end of the line): level and prefix length incl. whitespace.
    private static func markdownHeadingPrefix(_ line: NSString) -> (level: Int, length: Int)? {
        let length = line.length
        var i = 0
        while i < length && line.character(at: i) == 35 {
            i += 1
        }
        guard i >= 1 && i <= 6 else { return nil }
        let level = i
        if i == length {
            return (level, i)
        }
        guard isSpaceOrTab(line.character(at: i)) else { return nil }
        while i < length && isSpaceOrTab(line.character(at: i)) {
            i += 1
        }
        return (level, i)
    }

    /// Length of one leading quote marker (`> ` or `>`, after optional indentation), or nil.
    private static func singleQuotePrefixLength(_ line: NSString) -> Int? {
        var i = leadingWhitespaceLength(line)
        guard i < line.length, line.character(at: i) == 62 else { return nil }
        i += 1
        if i < line.length && isSpaceOrTab(line.character(at: i)) {
            i += 1
        }
        return i
    }

    /// Length of all leading quote markers (`> > `, `>>`), including indentation; 0 when the line is no quote.
    private static func fullQuotePrefixLength(_ line: NSString) -> Int {
        var i = leadingWhitespaceLength(line)
        guard i < line.length, line.character(at: i) == 62 else { return 0 }
        while i < line.length && line.character(at: i) == 62 {
            i += 1
            if i < line.length && isSpaceOrTab(line.character(at: i)) {
                i += 1
            }
        }
        return i
    }

    /// Line indexes a line command applies to: the single line, or all non-blank lines of a multi-line block.
    private static func consideredIndexes(_ lines: [String]) -> [Int] {
        if lines.count == 1 {
            return [0]
        }
        var result: [Int] = []
        for (index, line) in lines.enumerated() where !isBlank(line) {
            result.append(index)
        }
        return result
    }

    // MARK: Markdown list items

    private enum ListKind {
        case bullet
        case ordered
        case task
    }

    private struct ListItem {
        var kind: ListKind
        var indent: String
        var indentLength: Int
        /// "-", "*" or "+" for bullets and tasks; empty for ordered items.
        var bullet: String
        /// Ordered items: the number, its UTF-16 length and the delimiter ("." or ")").
        var number: Int
        var numberLength: Int
        var delimiter: String
        /// Whitespace between the bullet / delimiter and the content (or the checkbox).
        var spacing: String
        var checked: Bool
        /// UTF-16 offset in the line where the item's content starts.
        var contentStart: Int
    }

    /// Parses `- `, `* `, `+ `, `1. `, `1) `, `- [ ] `, `- [x] ` (after optional indentation).
    private static func parseListItem(_ line: NSString) -> ListItem? {
        let length = line.length
        let indentLength = leadingWhitespaceLength(line)
        guard indentLength < length else { return nil }
        let indent = line.substring(to: indentLength)
        var i = indentLength
        let c = line.character(at: i)

        if c == 45 || c == 42 || c == 43 {          // - * +
            let bullet = line.substring(with: NSRange(location: i, length: 1))
            i += 1
            let spacingStart = i
            while i < length && isSpaceOrTab(line.character(at: i)) {
                i += 1
            }
            guard i > spacingStart else { return nil }
            let spacing = line.substring(with: NSRange(location: spacingStart, length: i - spacingStart))
            // Task checkbox "[ ]", "[x]", "[X]" followed by whitespace or the end of the line.
            if i + 2 < length && line.character(at: i) == 91 && line.character(at: i + 2) == 93 {
                let box = line.character(at: i + 1)
                if box == 32 || box == 120 || box == 88 {
                    var j = i + 3
                    if j == length || isSpaceOrTab(line.character(at: j)) {
                        while j < length && isSpaceOrTab(line.character(at: j)) {
                            j += 1
                        }
                        return ListItem(kind: .task, indent: indent, indentLength: indentLength, bullet: bullet,
                                        number: 0, numberLength: 0, delimiter: "", spacing: spacing,
                                        checked: box != 32, contentStart: j)
                    }
                }
            }
            return ListItem(kind: .bullet, indent: indent, indentLength: indentLength, bullet: bullet,
                            number: 0, numberLength: 0, delimiter: "", spacing: spacing,
                            checked: false, contentStart: i)
        }

        if isDigit(c) {
            let numberStart = i
            while i < length && isDigit(line.character(at: i)) {
                i += 1
            }
            let numberLength = i - numberStart
            guard numberLength <= 9, i < length else { return nil }
            let d = line.character(at: i)
            guard d == 46 || d == 41 else { return nil }  // . )
            let delimiter = line.substring(with: NSRange(location: i, length: 1))
            i += 1
            let spacingStart = i
            while i < length && isSpaceOrTab(line.character(at: i)) {
                i += 1
            }
            guard i > spacingStart else { return nil }
            let spacing = line.substring(with: NSRange(location: spacingStart, length: i - spacingStart))
            let number = Int(line.substring(with: NSRange(location: numberStart, length: numberLength))) ?? 1
            return ListItem(kind: .ordered, indent: indent, indentLength: indentLength, bullet: "",
                            number: number, numberLength: numberLength, delimiter: delimiter, spacing: spacing,
                            checked: false, contentStart: i)
        }
        return nil
    }

    /// The marker for the item following `item` (numbers increment, tasks restart unchecked).
    private static func nextMarker(after item: ListItem) -> String {
        switch item.kind {
        case .bullet:
            return item.indent + item.bullet + item.spacing
        case .task:
            return item.indent + item.bullet + item.spacing + "[ ] "
        case .ordered:
            return item.indent + String(item.number + 1) + item.delimiter + item.spacing
        }
    }

    /// LaTeX `\item`, `\item[…]`: the continuation marker and the content start.
    private static func parseLaTeXItem(_ line: NSString) -> (continuation: String, contentStart: Int)? {
        let indentLength = leadingWhitespaceLength(line)
        let rest = line.substring(from: indentLength) as NSString
        guard rest.hasPrefix("\\item") else { return nil }
        var i = 5
        if i < rest.length && isASCIILetter(rest.character(at: i)) {
            return nil                                   // \itemsep, \itemize, …
        }
        var label = ""
        if i < rest.length && rest.character(at: i) == 91 {
            let closing = rest.range(of: "]", options: .literal,
                                     range: NSRange(location: i, length: rest.length - i))
            guard closing.location != NSNotFound else { return nil }
            let labelText = rest.substring(with: NSRange(location: i, length: closing.location + 1 - i))
            if labelText.range(of: "square") != nil || labelText.range(of: "box") != nil {
                label = "[$\\square$]"
            }
            i = closing.location + 1
        }
        while i < rest.length && isSpaceOrTab(rest.character(at: i)) {
            i += 1
        }
        let indent = line.substring(to: indentLength)
        return (indent + "\\item" + label + " ", indentLength + i)
    }

    // MARK: Blocks (code fences, LaTeX environments, HTML containers)

    private struct BlockSpec {
        var begin: String
        var end: String
        var beginPrefixes: [String]
        var endPrefix: String
        /// Prefix / suffix wrapped around every non-blank line (list items); nil keeps lines unchanged.
        var itemPrefix: String?
        var itemSuffix: String
    }

    /// Wraps the touched lines in `begin` / `end` lines, or removes an enclosing (or selected) block.
    private static func toggleBlock(_ ns: NSString, selection sel: NSRange, spec: BlockSpec,
                                    kind: DocumentKind) -> Edit {
        let block = touchedBlock(ns, selection: sel)
        let lines = ns.substring(with: block).components(separatedBy: "\n")

        // The selection includes the begin and end lines.
        if lines.count >= 2 && matchesBegin(lines[0], spec: spec) && matchesEnd(lines[lines.count - 1], spec: spec) {
            let inner = Array(lines[1..<(lines.count - 1)])
            return unwrapBlock(inner, range: block, spec: spec, kind: kind)
        }

        // The selection is inside such a block.
        if let enclosing = enclosingBlock(ns, around: block, spec: spec) {
            let range = NSRange(location: enclosing.open.location,
                                length: NSMaxRange(enclosing.close) - enclosing.open.location)
            let inner = innerText(ns, open: enclosing.open, close: enclosing.close).components(separatedBy: "\n")
            return unwrapBlock(inner, range: range, spec: spec, kind: kind)
        }

        // Wrap.
        let firstLine = lines[0] as NSString
        let indent = firstLine.substring(to: leadingWhitespaceLength(firstLine))
        var body: [String] = []
        var itemPrefixLength = 0
        for line in lines {
            if let prefix = spec.itemPrefix, lines.count == 1 || !isBlank(line) {
                let lineNS = line as NSString
                let wsLength = leadingWhitespaceLength(lineNS)
                body.append(lineNS.substring(to: wsLength) + prefix + lineNS.substring(from: wsLength) + spec.itemSuffix)
                itemPrefixLength = (prefix as NSString).length
            } else {
                body.append(line)
            }
        }
        let beginLine = indent + spec.begin + "\n"
        let bodyText = body.joined(separator: "\n")
        let replacement = beginLine + bodyText + "\n" + indent + spec.end
        let bodyStart = block.location + (beginLine as NSString).length

        let selection: NSRange
        if sel.length == 0 && lines.count == 1 {
            let column = sel.location - block.location
            let wsLength = leadingWhitespaceLength(firstLine)
            let shift = column >= wsLength ? itemPrefixLength : 0
            selection = NSRange(location: bodyStart + column + shift, length: 0)
        } else {
            selection = NSRange(location: bodyStart, length: (bodyText as NSString).length)
        }
        return Edit(range: block, replacement: replacement, selection: selection)
    }

    private static func unwrapBlock(_ inner: [String], range: NSRange, spec: BlockSpec, kind: DocumentKind) -> Edit {
        let lines: [String]
        if spec.itemPrefix != nil {
            lines = inner.map { stripItem($0, kind: kind) }
        } else {
            lines = inner
        }
        let replacement = lines.joined(separator: "\n")
        return Edit(range: range,
                    replacement: replacement,
                    selection: NSRange(location: range.location, length: (replacement as NSString).length))
    }

    private static func matchesBegin(_ line: String, spec: BlockSpec) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        for prefix in spec.beginPrefixes where trimmed.hasPrefix(prefix) {
            return true
        }
        return false
    }

    private static func matchesEnd(_ line: String, spec: BlockSpec) -> Bool {
        return line.trimmingCharacters(in: .whitespaces).hasPrefix(spec.endPrefix)
    }

    /// The begin / end lines (content ranges) of the innermost block of `spec` enclosing `block`.
    private static func enclosingBlock(_ ns: NSString, around block: NSRange,
                                       spec: BlockSpec) -> (open: NSRange, close: NSRange)? {
        var openRange: NSRange?
        var depth = 0
        var position = block.location
        while position > 0 {
            let line = lineContentRange(ns, at: position - 1)
            let text = ns.substring(with: line)
            if matchesEnd(text, spec: spec) {
                depth += 1
            } else if matchesBegin(text, spec: spec) {
                if depth == 0 {
                    openRange = line
                    break
                }
                depth -= 1
            }
            position = line.location
        }
        guard let open = openRange else { return nil }

        depth = 0
        var end = NSMaxRange(block)
        while end < ns.length {
            let line = lineContentRange(ns, at: end + 1)
            let text = ns.substring(with: line)
            if matchesBegin(text, spec: spec) {
                depth += 1
            } else if matchesEnd(text, spec: spec) {
                if depth == 0 {
                    return (open, line)
                }
                depth -= 1
            }
            end = NSMaxRange(line)
        }
        return nil
    }

    /// The text strictly between the `open` and `close` lines (without their line breaks).
    private static func innerText(_ ns: NSString, open: NSRange, close: NSRange) -> String {
        let start = NSMaxRange(open) + 1
        let end = close.location - 1
        guard end > start else { return "" }
        return ns.substring(with: NSRange(location: start, length: end - start))
    }

    /// Removes a list-item wrapper (`\item `, `\item[…] `, `<li>…</li>`) from a line, keeping its indentation.
    private static func stripItem(_ line: String, kind: DocumentKind) -> String {
        let lineNS = line as NSString
        let wsLength = leadingWhitespaceLength(lineNS)
        var rest = lineNS.substring(from: wsLength) as NSString
        switch kind {
        case .latex:
            if rest.hasPrefix("\\item") {
                rest = rest.substring(from: 5) as NSString
                if rest.length > 0 && rest.character(at: 0) == 91 {
                    let closing = rest.range(of: "]", options: .literal)
                    if closing.location != NSNotFound {
                        rest = rest.substring(from: closing.location + 1) as NSString
                    }
                }
                if rest.length > 0 && isSpaceOrTab(rest.character(at: 0)) {
                    rest = rest.substring(from: 1) as NSString
                }
            }
        case .html:
            if rest.hasPrefix("<li>") {
                rest = rest.substring(from: 4) as NSString
                let checkboxLength = (htmlCheckbox as NSString).length
                if rest.hasPrefix(htmlCheckbox) {
                    rest = rest.substring(from: checkboxLength) as NSString
                    if rest.length > 0 && isSpaceOrTab(rest.character(at: 0)) {
                        rest = rest.substring(from: 1) as NSString
                    }
                }
                if rest.hasSuffix("</li>") {
                    rest = rest.substring(to: rest.length - 5) as NSString
                }
            }
        case .markdown, .other:
            break
        }
        return lineNS.substring(to: wsLength) + (rest as String)
    }

    /// Markdown fenced code block: wraps the touched lines in ``` fences (caret after the opening fence to type
    /// the language), or removes the fences of the block the selection is in / covers.
    private static func toggleMarkdownCodeBlock(_ ns: NSString, selection sel: NSRange) -> Edit {
        let block = touchedBlock(ns, selection: sel)
        let lines = ns.substring(with: block).components(separatedBy: "\n")

        if lines.count >= 2 && isFence(lines[0]) && isFence(lines[lines.count - 1]) {
            let replacement = lines[1..<(lines.count - 1)].joined(separator: "\n")
            return Edit(range: block,
                        replacement: replacement,
                        selection: NSRange(location: block.location, length: (replacement as NSString).length))
        }

        // Inside a fenced block: an odd number of fence lines above.
        var fenceCount = 0
        var lastFence: NSRange?
        var position = 0
        while position < block.location {
            let line = lineContentRange(ns, at: position)
            if isFenceLine(ns, line) {
                fenceCount += 1
                lastFence = line
            }
            position = NSMaxRange(line) + 1
        }
        if fenceCount % 2 == 1, let open = lastFence {
            var end = NSMaxRange(block)
            while end < ns.length {
                let line = lineContentRange(ns, at: end + 1)
                if isFenceLine(ns, line) {
                    let range = NSRange(location: open.location, length: NSMaxRange(line) - open.location)
                    let replacement = innerText(ns, open: open, close: line)
                    return Edit(range: range,
                                replacement: replacement,
                                selection: NSRange(location: range.location,
                                                   length: (replacement as NSString).length))
                }
                end = NSMaxRange(line)
            }
        }

        let firstLine = lines[0] as NSString
        let indentLength = leadingWhitespaceLength(firstLine)
        let indent = firstLine.substring(to: indentLength)
        let replacement = indent + "```\n" + lines.joined(separator: "\n") + "\n" + indent + "```"
        return Edit(range: block,
                    replacement: replacement,
                    selection: NSRange(location: block.location + indentLength + 3, length: 0))
    }

    private static func isFence(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~")
    }

    /// `isFence` without creating substrings (used when scanning a whole document).
    private static func isFenceLine(_ ns: NSString, _ line: NSRange) -> Bool {
        var i = line.location
        let end = NSMaxRange(line)
        while i < end && isSpaceOrTab(ns.character(at: i)) {
            i += 1
        }
        guard i + 3 <= end else { return false }
        let c = ns.character(at: i)
        guard c == 96 || c == 126 else { return false }
        return ns.character(at: i + 1) == c && ns.character(at: i + 2) == c
    }

    // MARK: LaTeX / HTML headings

    private static let latexSectionCommands = ["section", "subsection", "subsubsection", "paragraph", "subparagraph"]

    private static func headingTokens(level: Int, kind: DocumentKind) -> (open: String, close: String) {
        if kind == .latex {
            let index = min(max(level, 1), latexSectionCommands.count) - 1
            return ("\\" + latexSectionCommands[index] + "{", "}")
        }
        let clamped = min(max(level, 1), 6)
        return ("<h\(clamped)>", "</h\(clamped)>")
    }

    private struct WrappedHeading {
        var indent: String
        var content: String
        /// Normalised level (LaTeX: 1…5, HTML: 1…6), nil for a plain line.
        var level: Int?
        var openLength: Int
    }

    private static func parseWrappedHeading(_ line: String, kind: DocumentKind) -> WrappedHeading {
        let lineNS = line as NSString
        let wsLength = leadingWhitespaceLength(lineNS)
        let indent = lineNS.substring(to: wsLength)
        let rest = dropTrailingSpacesAndTabs(lineNS.substring(from: wsLength)) as NSString
        let maxLevel = kind == .latex ? latexSectionCommands.count : 6
        for level in 1...maxLevel {
            let tokens = headingTokens(level: level, kind: kind)
            var opens = [tokens.open]
            if kind == .latex {
                opens.append("\\" + latexSectionCommands[level - 1] + "*{")
            }
            let closeLength = (tokens.close as NSString).length
            for open in opens {
                let openLength = (open as NSString).length
                if rest.length >= openLength + closeLength && rest.hasPrefix(open) && rest.hasSuffix(tokens.close) {
                    let content = rest.substring(with: NSRange(location: openLength,
                                                               length: rest.length - openLength - closeLength))
                    return WrappedHeading(indent: indent, content: content, level: level, openLength: openLength)
                }
            }
        }
        return WrappedHeading(indent: indent, content: rest as String, level: nil, openLength: 0)
    }

    /// `\section{…}` & co. (LaTeX) or `<hN>…</hN>` (HTML) around each touched line; same level again unwraps.
    private static func toggleWrappedHeading(_ ns: NSString, selection sel: NSRange, level: Int,
                                             kind: DocumentKind) -> Edit? {
        let block = touchedBlock(ns, selection: sel)
        let lines = ns.substring(with: block).components(separatedBy: "\n")
        let considered = consideredIndexes(lines)
        guard !considered.isEmpty else { return nil }
        let maxLevel = kind == .latex ? latexSectionCommands.count : 6
        let target = min(max(level, 1), maxLevel)
        let parsed = lines.map { parseWrappedHeading($0, kind: kind) }
        let allAtTarget = considered.allSatisfy { parsed[$0].level == target }
        let tokens = headingTokens(level: target, kind: kind)

        var newLines = lines
        for index in considered {
            let heading = parsed[index]
            if allAtTarget {
                newLines[index] = heading.indent + heading.content
            } else {
                newLines[index] = heading.indent + tokens.open + heading.content + tokens.close
            }
        }
        let replacement = newLines.joined(separator: "\n")

        var selection = NSRange(location: block.location, length: (replacement as NSString).length)
        if lines.count == 1 {
            let heading = parsed[0]
            let wsLength = (heading.indent as NSString).length
            let contentLength = (heading.content as NSString).length
            let newOpenLength = allAtTarget ? 0 : (tokens.open as NSString).length
            let contentStart = block.location + wsLength + newOpenLength
            if sel.length == 0 {
                let column = sel.location - block.location - wsLength - heading.openLength
                selection = NSRange(location: contentStart + min(max(column, 0), contentLength), length: 0)
            } else {
                selection = NSRange(location: contentStart, length: contentLength)
            }
        }
        return Edit(range: block, replacement: replacement, selection: selection)
    }

    // MARK: - List continuation

    /// Return pressed with an empty selection at `caret`. If the line is a list item (`-`/`*`/`+`, `1.`/`1)`,
    /// task `- [ ]`, quote `> `, LaTeX `\item`), inserts a newline plus the next marker; on an empty item the
    /// marker is removed instead (ends the list). Returns nil when the line is no list item or the caret is
    /// inside the marker — the caller then inserts a plain newline.
    static func continueList(in text: String, caret: Int) -> Edit? {
        let ns = text as NSString
        guard caret >= 0 && caret <= ns.length else { return nil }
        let line = lineContentRange(ns, at: caret)
        let lineNS = ns.substring(with: line) as NSString

        var continuation = ""
        var markerLength = 0
        let quoteLength = fullQuotePrefixLength(lineNS)
        if quoteLength > 0 {
            var quote = lineNS.substring(to: quoteLength)
            if quote.hasSuffix(">") {
                quote += " "
            }
            continuation = quote
            markerLength = quoteLength
        }
        let rest = lineNS.substring(from: quoteLength) as NSString
        if let item = parseListItem(rest) {
            continuation += nextMarker(after: item)
            markerLength = quoteLength + item.contentStart
        } else if quoteLength == 0, let latex = parseLaTeXItem(lineNS) {
            continuation = latex.continuation
            markerLength = latex.contentStart
        }
        guard markerLength > 0 else { return nil }
        guard caret >= line.location + markerLength else { return nil }

        if isBlank(lineNS.substring(from: markerLength)) {
            return Edit(range: line, replacement: "", selection: NSRange(location: line.location, length: 0))
        }
        let insertion = "\n" + continuation
        return Edit(range: NSRange(location: caret, length: 0),
                    replacement: insertion,
                    selection: NSRange(location: caret + (insertion as NSString).length, length: 0))
    }

    // MARK: - Renumbering

    /// Renumbers the ordered list containing the caret line (items at the caret line's indentation; more
    /// indented lines are skipped over, a blank line or any other line ends the list), starting from the
    /// first item's number. Returns nil when the caret line is no ordered item or nothing changes.
    static func renumberOrderedList(in text: String, around caret: Int) -> Edit? {
        let ns = text as NSString
        let position = max(0, min(caret, ns.length))
        let caretLine = lineContentRange(ns, at: position)
        guard let caretItem = parseListItem(ns.substring(with: caretLine) as NSString),
              caretItem.kind == .ordered else { return nil }
        let indent = caretItem.indentLength

        var firstLine = caretLine
        var scan = caretLine
        while scan.location > 0 {
            let previous = lineContentRange(ns, at: scan.location - 1)
            let role = orderedListRole(ns, line: previous, indent: indent)
            if role == 0 { break }
            scan = previous
            if role == 1 { firstLine = previous }
        }
        var lastLine = caretLine
        scan = caretLine
        while NSMaxRange(scan) < ns.length {
            let next = lineContentRange(ns, at: NSMaxRange(scan) + 1)
            let role = orderedListRole(ns, line: next, indent: indent)
            if role == 0 { break }
            scan = next
            if role == 1 { lastLine = next }
        }

        let block = NSRange(location: firstLine.location, length: NSMaxRange(lastLine) - firstLine.location)
        let original = ns.substring(with: block)
        let lines = original.components(separatedBy: "\n")
        var number = parseListItem(lines[0] as NSString)?.number ?? 1
        var newLines: [String] = []
        var caretDelta = 0
        var lineStart = block.location
        for line in lines {
            let lineNS = line as NSString
            var newLine = line
            if let item = parseListItem(lineNS), item.kind == .ordered, item.indentLength == indent {
                let numberString = String(number)
                newLine = lineNS.replacingCharacters(in: NSRange(location: item.indentLength, length: item.numberLength),
                                                     with: numberString)
                let numberEnd = lineStart + item.indentLength + item.numberLength
                if position >= numberEnd {
                    caretDelta += (numberString as NSString).length - item.numberLength
                }
                number += 1
            }
            newLines.append(newLine)
            lineStart += lineNS.length + 1
        }
        let replacement = newLines.joined(separator: "\n")
        guard replacement != original else { return nil }
        return Edit(range: block,
                    replacement: replacement,
                    selection: NSRange(location: position + caretDelta, length: 0))
    }

    /// 1 = ordered item at `indent`, 2 = more indented non-blank line (nested content), 0 = ends the list.
    private static func orderedListRole(_ ns: NSString, line: NSRange, indent: Int) -> Int {
        let lineNS = ns.substring(with: line) as NSString
        if isBlank(lineNS as String) { return 0 }
        if let item = parseListItem(lineNS), item.kind == .ordered, item.indentLength == indent {
            return 1
        }
        return leadingWhitespaceLength(lineNS) > indent ? 2 : 0
    }

    // MARK: - Smart typography

    /// Smart quotes, dashes and ellipsis. Call it BEFORE inserting the typed `inserted` (a single character) at
    /// `location` of `text` (`text` does not contain it yet). A non-nil result replaces the plain insertion:
    /// `"` → “/”, `'` → ‘/’ (’ after a letter or digit), `-` after `-` → – (en dash), `-` after – → — (em dash),
    /// `.` after `..` → …. Returns nil inside inline code spans / fenced code blocks, for `--` at the start of a
    /// line (rules, front matter), in table rows and on lines with an HTML comment.
    static func smartTypography(for inserted: String, in text: String, at location: Int) -> Edit? {
        let ns = text as NSString
        guard location >= 0 && location <= ns.length else { return nil }
        let typed = inserted as NSString
        guard typed.length == 1 else { return nil }
        let character = typed.character(at: 0)
        guard character == 34 || character == 39 || character == 45 || character == 46 else { return nil }
        if isInsideCode(ns, at: location) { return nil }
        let previous: unichar? = location > 0 ? ns.character(at: location - 1) : nil
        let insertionRange = NSRange(location: location, length: 0)
        let afterInsertion = NSRange(location: location + 1, length: 0)

        switch character {
        case 34:  // "
            var opening = true
            if let p = previous {
                opening = isOpeningContext(p)
            }
            return Edit(range: insertionRange, replacement: opening ? "\u{201C}" : "\u{201D}", selection: afterInsertion)

        case 39:  // '
            var replacement = "\u{2018}"
            if let p = previous {
                if isLetterOrDigit(p) || !isOpeningContext(p) {
                    replacement = "\u{2019}"
                }
            }
            return Edit(range: insertionRange, replacement: replacement, selection: afterInsertion)

        case 45:  // -
            guard let p = previous else { return nil }
            if p == 0x2013 {
                return Edit(range: NSRange(location: location - 1, length: 1),
                            replacement: "\u{2014}",
                            selection: NSRange(location: location, length: 0))
            }
            guard p == 45 else { return nil }
            let line = lineContentRange(ns, at: location)
            let lineText = ns.substring(with: line)
            let before = ns.substring(with: NSRange(location: line.location, length: location - 1 - line.location))
            guard !isBlank(before) else { return nil }
            let beforeDash = ns.character(at: location - 2)
            guard isWhitespace(beforeDash) || isWordCharacter(beforeDash) else { return nil }
            guard (lineText as NSString).range(of: "|").location == NSNotFound,
                  (lineText as NSString).range(of: "<!--").location == NSNotFound else { return nil }
            return Edit(range: NSRange(location: location - 1, length: 1),
                        replacement: "\u{2013}",
                        selection: NSRange(location: location, length: 0))

        default:  // .
            guard location >= 2,
                  ns.character(at: location - 1) == 46,
                  ns.character(at: location - 2) == 46 else { return nil }
            return Edit(range: NSRange(location: location - 2, length: 2),
                        replacement: "\u{2026}",
                        selection: NSRange(location: location - 1, length: 0))
        }
    }

    /// Inside an inline code span (odd number of backticks before `location` on its line) or a fenced code
    /// block (odd number of fence lines above the line).
    private static func isInsideCode(_ ns: NSString, at location: Int) -> Bool {
        let line = lineContentRange(ns, at: location)
        var ticks = 0
        var i = line.location
        while i < location {
            if ns.character(at: i) == 96 {
                ticks += 1
            }
            i += 1
        }
        if ticks % 2 == 1 { return true }

        var fences = 0
        var position = 0
        while position < line.location {
            let current = lineContentRange(ns, at: position)
            if isFenceLine(ns, current) {
                fences += 1
            }
            position = NSMaxRange(current) + 1
        }
        return fences % 2 == 1
    }

    private static func isOpeningContext(_ c: unichar) -> Bool {
        switch c {
        case 32, 9, 10, 13, 0xA0,             // whitespace
             40, 91, 123, 60,                 // ( [ { <
             0x201C, 0x2018, 0x2013, 0x2014,  // “ ‘ – —
             42, 95, 47, 45:                  // * _ / -
            return true
        default:
            return false
        }
    }

    // MARK: - Line operations

    /// Joins the current line with the next one (or all lines touched by a multi-line selection): the line break
    /// and the next line's leading whitespace (and the current line's trailing whitespace) become one space
    /// (no space when either side is empty). Returns nil on the last line.
    static func joinLines(in text: String, selection: NSRange) -> Edit? {
        let ns = text as NSString
        let sel = clamp(selection, length: ns.length)
        let touched = touchedLines(ns, selection: sel)
        var last = touched.last
        if NSEqualRanges(touched.first, touched.last) {
            guard NSMaxRange(touched.first) < ns.length else { return nil }
            last = lineContentRange(ns, at: NSMaxRange(touched.first) + 1)
        }
        let block = NSRange(location: touched.first.location, length: NSMaxRange(last) - touched.first.location)
        let lines = ns.substring(with: block).components(separatedBy: "\n")
        var result = lines[0]
        var joinPoint = 0
        for line in lines.dropFirst() {
            let left = dropTrailingSpacesAndTabs(result)
            let right = dropLeadingSpacesAndTabs(line)
            joinPoint = (left as NSString).length
            if left.isEmpty || right.isEmpty {
                result = left + right
            } else {
                result = left + " " + right
            }
        }
        let selectionAfter: NSRange
        if lines.count == 2 {
            selectionAfter = NSRange(location: block.location + joinPoint, length: 0)
        } else {
            selectionAfter = NSRange(location: block.location, length: (result as NSString).length)
        }
        return Edit(range: block, replacement: result, selection: selectionAfter)
    }

    /// Deletes every line touched by the selection, including its line break. On the last line (no trailing
    /// line break) the preceding line break is removed instead. The caret ends at the start of the line that
    /// takes the deleted lines' place (or the previous line when the last line was deleted).
    static func deleteLines(in text: String, selection: NSRange) -> Edit {
        let ns = text as NSString
        let sel = clamp(selection, length: ns.length)
        let touched = touchedLines(ns, selection: sel)
        let start = touched.first.location
        let end = NSMaxRange(touched.last)
        if end < ns.length {
            return Edit(range: NSRange(location: start, length: end + 1 - start),
                        replacement: "",
                        selection: NSRange(location: start, length: 0))
        }
        if start > 0 {
            let previous = lineContentRange(ns, at: start - 1)
            return Edit(range: NSRange(location: start - 1, length: end - (start - 1)),
                        replacement: "",
                        selection: NSRange(location: previous.location, length: 0))
        }
        return Edit(range: NSRange(location: 0, length: end),
                    replacement: "",
                    selection: NSRange(location: 0, length: 0))
    }

    // MARK: - Occurrences and words

    /// ⌘D: for an empty selection the word at the caret; otherwise the next literal (case-sensitive) match of the
    /// selected text after the selection, wrapping around to the start. Nil when there is no other match.
    static func nextOccurrence(of selection: NSRange, in text: String) -> NSRange? {
        let ns = text as NSString
        let sel = clamp(selection, length: ns.length)
        if sel.length == 0 {
            return wordRangeNS(at: sel.location, ns)
        }
        let needle = ns.substring(with: sel)
        let searchStart = NSMaxRange(sel)
        var found = ns.range(of: needle, options: .literal,
                             range: NSRange(location: searchStart, length: ns.length - searchStart))
        if found.location == NSNotFound {
            found = ns.range(of: needle, options: .literal, range: NSRange(location: 0, length: ns.length))
        }
        guard found.location != NSNotFound, !NSEqualRanges(found, sel) else { return nil }
        return found
    }

    /// The word (letters, digits, `_`) touching `location`, or nil.
    static func wordRange(at location: Int, in text: String) -> NSRange? {
        return wordRangeNS(at: location, text as NSString)
    }

    private static func wordRangeNS(at location: Int, _ ns: NSString) -> NSRange? {
        let length = ns.length
        let position = max(0, min(location, length))
        var start = position
        while start > 0 && isWordCharacter(ns.character(at: start - 1)) {
            start -= 1
        }
        var end = position
        while end < length && isWordCharacter(ns.character(at: end)) {
            end += 1
        }
        return end > start ? NSRange(location: start, length: end - start) : nil
    }

    // MARK: - Helpers

    private static func clamp(_ range: NSRange, length: Int) -> NSRange {
        let location = max(0, min(range.location, length))
        let rangeLength = max(0, min(range.length, length - location))
        return NSRange(location: location, length: rangeLength)
    }

    /// The content range (without the line break) of the line containing `position`. A position on a `\n`
    /// belongs to the line that break ends.
    private static func lineContentRange(_ ns: NSString, at position: Int) -> NSRange {
        let length = ns.length
        let p = max(0, min(position, length))
        var start = p
        while start > 0 && ns.character(at: start - 1) != 10 {
            start -= 1
        }
        var end = p
        while end < length && ns.character(at: end) != 10 {
            end += 1
        }
        return NSRange(location: start, length: end - start)
    }

    /// First and last line (content ranges) touched by the selection; a selection ending right after a line
    /// break does not touch the following line.
    private static func touchedLines(_ ns: NSString, selection sel: NSRange) -> (first: NSRange, last: NSRange) {
        let first = lineContentRange(ns, at: sel.location)
        var endPosition = NSMaxRange(sel)
        if sel.length > 0 && endPosition > 0 && ns.character(at: endPosition - 1) == 10 {
            endPosition -= 1
        }
        let last = lineContentRange(ns, at: max(endPosition, sel.location))
        return (first, last)
    }

    /// The touched lines as one range (without the final line break).
    private static func touchedBlock(_ ns: NSString, selection sel: NSRange) -> NSRange {
        let touched = touchedLines(ns, selection: sel)
        return NSRange(location: touched.first.location, length: NSMaxRange(touched.last) - touched.first.location)
    }

    private static func leadingWhitespaceLength(_ line: NSString) -> Int {
        var i = 0
        while i < line.length && isSpaceOrTab(line.character(at: i)) {
            i += 1
        }
        return i
    }

    private static func dropLeadingSpacesAndTabs(_ string: String) -> String {
        let ns = string as NSString
        return ns.substring(from: leadingWhitespaceLength(ns))
    }

    private static func dropTrailingSpacesAndTabs(_ string: String) -> String {
        let ns = string as NSString
        var end = ns.length
        while end > 0 && isSpaceOrTab(ns.character(at: end - 1)) {
            end -= 1
        }
        return ns.substring(to: end)
    }

    private static func isBlank(_ string: String) -> Bool {
        return string.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private static func isSpaceOrTab(_ c: unichar) -> Bool {
        return c == 32 || c == 9
    }

    private static func isWhitespace(_ c: unichar) -> Bool {
        return c == 32 || c == 9 || c == 10 || c == 13 || c == 0xA0
    }

    private static func isDigit(_ c: unichar) -> Bool {
        return c >= 48 && c <= 57
    }

    private static func isASCIILetter(_ c: unichar) -> Bool {
        return (c >= 65 && c <= 90) || (c >= 97 && c <= 122)
    }

    private static func isLetterOrDigit(_ c: unichar) -> Bool {
        return c != 95 && isWordCharacter(c)
    }

    /// Letters, digits (Unicode) and `_`. Surrogate halves (emoji, rare scripts) count as non-word characters.
    private static func isWordCharacter(_ c: unichar) -> Bool {
        if c == 95 { return true }
        if c < 128 {
            return isDigit(c) || isASCIILetter(c)
        }
        guard let scalar = Unicode.Scalar(c) else { return false }
        return CharacterSet.alphanumerics.contains(scalar)
    }
}
