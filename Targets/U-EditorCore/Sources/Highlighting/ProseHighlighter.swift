import Foundation

/// Highlighting for prose formats: Markdown (with the code blocks highlighted in their own language), LaTeX and
/// HTML/XML. Each is one pass over the UTF-16 text producing spans in application order (later spans override
/// earlier ones), so inline spans come after the block spans they sit in.
enum ProseHighlighter {
    /// Highlights code inside a document: (code, language) → spans relative to the code.
    typealias Embedded = (String, String) -> [HighlightSpan]

    static func markdown(_ text: String, embedded: Embedded? = nil) -> [HighlightSpan] {
        var scanner = MarkdownScanner(units: Array(text.utf16), embedded: embedded)
        scanner.run()
        return scanner.spans
    }

    static func latex(_ text: String) -> [HighlightSpan] {
        var scanner = LaTeXScanner(units: Array(text.utf16))
        scanner.run()
        return scanner.spans
    }

    static func html(_ text: String, embedded: Embedded? = nil) -> [HighlightSpan] {
        var scanner = MarkupScanner(units: Array(text.utf16), embedded: embedded)
        scanner.run()
        return scanner.spans
    }

    // MARK: - Shared helpers

    fileprivate enum C {
        static let newline: UInt16 = 10
        static let space: UInt16 = 32
        static let tab: UInt16 = 9
        static let cr: UInt16 = 13
        static let bang: UInt16 = 33
        static let quote: UInt16 = 34
        static let hash: UInt16 = 35
        static let dollar: UInt16 = 36
        static let percent: UInt16 = 37
        static let amp: UInt16 = 38
        static let apostrophe: UInt16 = 39
        static let lparen: UInt16 = 40
        static let rparen: UInt16 = 41
        static let star: UInt16 = 42
        static let plus: UInt16 = 43
        static let minus: UInt16 = 45
        static let dot: UInt16 = 46
        static let slash: UInt16 = 47
        static let colon: UInt16 = 58
        static let semicolon: UInt16 = 59
        static let lt: UInt16 = 60
        static let equals: UInt16 = 61
        static let gt: UInt16 = 62
        static let question: UInt16 = 63
        static let lbracket: UInt16 = 91
        static let backslash: UInt16 = 92
        static let rbracket: UInt16 = 93
        static let caret: UInt16 = 94
        static let underscore: UInt16 = 95
        static let backtick: UInt16 = 96
        static let lbrace: UInt16 = 123
        static let pipe: UInt16 = 124
        static let rbrace: UInt16 = 125
        static let tilde: UInt16 = 126

        static func isSpace(_ c: UInt16) -> Bool { c == space || c == tab || c == cr }
        static func isWhitespace(_ c: UInt16) -> Bool { isSpace(c) || c == newline }
        static func isDigit(_ c: UInt16) -> Bool { c >= 48 && c <= 57 }
        static func isAlpha(_ c: UInt16) -> Bool { (c >= 65 && c <= 90) || (c >= 97 && c <= 122) }
        static func isAlnum(_ c: UInt16) -> Bool { isAlpha(c) || isDigit(c) || c >= 0x80 }
        static func isASCIIPunctuation(_ c: UInt16) -> Bool {
            (c >= 33 && c <= 47) || (c >= 58 && c <= 64) || (c >= 91 && c <= 96) || (c >= 123 && c <= 126)
        }
    }

    fileprivate static let todoWords: [[UInt16]] = ["TODO", "FIXME", "XXX", "HACK", "NOTE", "BUG"].map { Array($0.utf16) }

    /// Shared plumbing of the scanners.
    fileprivate struct Units {
        let u: [UInt16]

        var count: Int { u.count }
        subscript(_ index: Int) -> UInt16 { u[index] }

        func at(_ index: Int) -> UInt16? { index >= 0 && index < u.count ? u[index] : nil }

        func matches(_ token: [UInt16], at index: Int) -> Bool {
            guard index >= 0, index + token.count <= u.count else { return false }
            for offset in 0..<token.count where u[index + offset] != token[offset] { return false }
            return true
        }

        func matches(_ token: String, at index: Int) -> Bool { matches(Array(token.utf16), at: index) }

        /// Case-insensitive ASCII match.
        func matchesIgnoringCase(_ token: String, at index: Int) -> Bool {
            let units = Array(token.lowercased().utf16)
            guard index >= 0, index + units.count <= u.count else { return false }
            for offset in 0..<units.count {
                var c = u[index + offset]
                if c >= 65 && c <= 90 { c += 32 }
                if c != units[offset] { return false }
            }
            return true
        }

        /// The first index ≥ `start` (and < `limit`) where `token` occurs.
        func find(_ token: [UInt16], from start: Int, limit: Int? = nil) -> Int? {
            let end = min(limit ?? u.count, u.count)
            guard !token.isEmpty, start < end else { return nil }
            var i = start
            while i + token.count <= end {
                if u[i] == token[0] && matches(token, at: i) { return i }
                i += 1
            }
            return nil
        }

        func find(_ token: String, from start: Int, limit: Int? = nil) -> Int? { find(Array(token.utf16), from: start, limit: limit) }

        func lineEnd(from index: Int) -> Int {
            var i = index
            while i < u.count && u[i] != C.newline { i += 1 }
            return i
        }

        func string(_ start: Int, _ end: Int) -> String { String(decoding: u[start..<end], as: UTF16.self) }
    }

    /// TODO/FIXME/… inside a comment.
    fileprivate static func todoSpans(in u: Units, _ start: Int, _ end: Int) -> [HighlightSpan] {
        var result: [HighlightSpan] = []
        var i = start
        while i < end {
            if C.isAlpha(u[i]) && (i == start || !C.isAlnum(u[i - 1])) {
                for word in todoWords where u.matches(word, at: i) {
                    let stop = i + word.count
                    if stop >= end || !C.isAlnum(u[stop]) {
                        result.append(HighlightSpan(NSRange(location: i, length: word.count), .todo))
                    }
                }
            }
            i += 1
        }
        return result
    }

    // MARK: - Markdown

    private struct MarkdownScanner {
        let u: Units
        let embedded: Embedded?
        var spans: [HighlightSpan] = []

        /// What the previous line was (for setext headings and lazy tables).
        enum LineKind { case blank, paragraph, other }

        init(units: [UInt16], embedded: Embedded?) {
            u = Units(u: units)
            self.embedded = embedded
        }

        mutating func emit(_ start: Int, _ end: Int, _ token: HighlightToken) {
            guard end > start else { return }
            spans.append(HighlightSpan(NSRange(location: start, length: end - start), token))
        }

        /// Leading spaces/tabs of the line starting at `start` (tabs count as 4).
        func indentation(_ start: Int, _ end: Int) -> (width: Int, firstNonSpace: Int) {
            var i = start
            var width = 0
            while i < end && C.isSpace(u[i]) {
                width += u[i] == C.tab ? 4 : 1
                i += 1
            }
            return (width, i)
        }

        func isBlank(_ start: Int, _ end: Int) -> Bool { indentation(start, end).firstNonSpace >= end }

        mutating func run() {
            var lineStart = 0
            // Front matter: --- at the very start, closed by --- or ...
            if u.matches("---", at: 0), u.lineEnd(from: 0) == 3 || isBlank(3, u.lineEnd(from: 0)) {
                var next = u.lineEnd(from: 0) + 1
                while next < u.count {
                    let end = u.lineEnd(from: next)
                    let trimmed = u.string(next, end).trimmingCharacters(in: .whitespaces)
                    if trimmed == "---" || trimmed == "..." {
                        emit(0, end, .frontMatter)
                        lineStart = end + 1
                        break
                    }
                    next = end + 1
                }
            }

            var previous: LineKind = .blank
            var previousRange = (start: 0, end: 0)
            var inTable = false

            while lineStart < u.count {
                let lineEnd = u.lineEnd(from: lineStart)
                let (indent, first) = indentation(lineStart, lineEnd)
                let nextLine = lineEnd + 1
                var kind: LineKind = .other

                if first >= lineEnd {
                    previous = .blank
                    inTable = false
                    lineStart = nextLine
                    continue
                }

                let c = u[first]

                // Fenced code blocks (any indentation, so they work inside lists).
                if c == C.backtick || c == C.tilde, let fence = fenceRun(at: first, lineEnd: lineEnd), fence.count >= 3 {
                    lineStart = codeBlock(blockStart: lineStart, fenceStart: first, fence: fence, openerEnd: lineEnd)
                    previous = .other
                    inTable = false
                    continue
                }

                // Display math blocks: $$ … $$ and \[ … \].
                if indent < 4, u.matches("$$", at: first) || u.matches("\\[", at: first) {
                    let closer = u[first] == C.dollar ? "$$" : "\\]"
                    if let close = u.find(closer, from: first + 2, limit: lineEnd) {
                        emit(first, close + 2, .math)
                        mathInterior(first + 2, close)
                        inline(close + 2, lineEnd, inHeading: false)
                        lineStart = nextLine
                    } else {
                        var end = u.count
                        var line = nextLine
                        while line < u.count {
                            let stop = u.lineEnd(from: line)
                            if let close = u.find(closer, from: line, limit: stop) {
                                end = close + 2
                                break
                            }
                            line = stop + 1
                        }
                        emit(first, end, .math)
                        mathInterior(first + 2, max(first + 2, end - 2))
                        lineStart = u.lineEnd(from: min(end, u.count)) + 1
                    }
                    previous = .other
                    continue
                }

                // HTML comment blocks.
                if indent < 4, u.matches("<!--", at: first) {
                    let close = u.find("-->", from: first + 4)
                    let end = close.map { $0 + 3 } ?? u.count
                    emit(first, end, .comment)
                    spans += ProseHighlighter.todoSpans(in: u, first, end)
                    let after = u.lineEnd(from: end)
                    if close != nil, end < after { inline(end, after, inHeading: false) }
                    lineStart = after + 1
                    previous = .other
                    continue
                }

                // ATX headings.
                if indent < 4, c == C.hash, let level = atxLevel(at: first, lineEnd: lineEnd) {
                    let token: HighlightToken = [.heading1, .heading2, .heading3, .heading4, .heading5, .heading6][level - 1]
                    emit(first, lineEnd, token)
                    inline(first + level, lineEnd, inHeading: true)
                    previous = .other
                    previousRange = (lineStart, lineEnd)
                    inTable = false
                    lineStart = nextLine
                    continue
                }

                // Setext underlines (=== / ---) or thematic breaks.
                if indent < 4, c == C.equals || c == C.minus, isUnderline(first, lineEnd, character: c) {
                    if previous == .paragraph {
                        let token: HighlightToken = c == C.equals ? .heading1 : .heading2
                        emit(previousRange.start, previousRange.end, token)
                        emit(first, lineEnd, token)
                        previous = .other
                        lineStart = nextLine
                        continue
                    }
                }
                if indent < 4, isThematicBreak(first, lineEnd) {
                    emit(first, lineEnd, .rule)
                    previous = .other
                    inTable = false
                    lineStart = nextLine
                    continue
                }

                // Tables: a delimiter row under a line with pipes starts one; rows continue until a blank line.
                if isDelimiterRow(first, lineEnd), previous != .blank, previousRange.end + 1 == lineStart,
                   u.find("|", from: previousRange.start, limit: previousRange.end) != nil {
                    pipes(previousRange.start, previousRange.end)
                    emit(first, lineEnd, .rule)
                    inTable = true
                    previous = .other
                    lineStart = nextLine
                    continue
                }
                if inTable, u.find("|", from: first, limit: lineEnd) != nil {
                    inline(first, lineEnd, inHeading: false)
                    pipes(first, lineEnd)
                    previous = .other
                    previousRange = (lineStart, lineEnd)
                    lineStart = nextLine
                    continue
                }
                inTable = false

                // Link reference and footnote definitions: [label]: url "title".
                if indent < 4, c == C.lbracket, let definitionEnd = referenceDefinition(at: first, lineEnd: lineEnd) {
                    emit(first, definitionEnd.labelEnd, .link)
                    if definitionEnd.isFootnote {
                        inline(definitionEnd.labelEnd, lineEnd, inHeading: false)
                    } else {
                        emit(definitionEnd.urlStart, definitionEnd.urlEnd, .url)
                        if definitionEnd.urlEnd < lineEnd { emit(definitionEnd.urlEnd, lineEnd, .string) }
                    }
                    previous = .other
                    lineStart = nextLine
                    continue
                }

                // Block quotes (with GitHub admonitions: > [!NOTE]).
                var contentStart = first
                if c == C.gt {
                    emit(first, lineEnd, .quote)
                    var i = first
                    while i < lineEnd && (u[i] == C.gt || C.isSpace(u[i])) { i += 1 }
                    emit(first, i, .listMarker)
                    if u.matches("[!", at: i), let close = u.find("]", from: i + 2, limit: lineEnd) {
                        emit(i, close + 1, .keyword)
                        i = close + 1
                    }
                    contentStart = i
                    kind = .other
                } else {
                    kind = .paragraph
                }

                // List markers and task boxes.
                if contentStart < lineEnd, let markerEnd = listMarkerEnd(at: contentStart, lineEnd: lineEnd) {
                    emit(contentStart, markerEnd, .listMarker)
                    var i = markerEnd
                    while i < lineEnd && C.isSpace(u[i]) { i += 1 }
                    if i + 2 < lineEnd, u[i] == C.lbracket, u[i + 2] == C.rbracket,
                       [C.space, 120, 88].contains(u[i + 1]) {
                        emit(i, i + 3, .listMarker)
                        if u[i + 1] != C.space { emit(i + 3, lineEnd, .strikethrough) }
                        i += 3
                    }
                    contentStart = i
                    kind = .other
                }

                // "!!! note" admonitions.
                if contentStart == first, u.matches("!!!", at: first) || u.matches("???", at: first) {
                    emit(first, lineEnd, .keyword)
                    kind = .other
                }

                inline(contentStart, lineEnd, inHeading: false)
                previous = kind
                previousRange = (lineStart, lineEnd)
                lineStart = nextLine
            }
        }

        // MARK: Blocks

        /// The fence character run at `start`, with its character.
        func fenceRun(at start: Int, lineEnd: Int) -> (character: UInt16, count: Int)? {
            let character = u[start]
            var i = start
            while i < lineEnd && u[i] == character { i += 1 }
            let count = i - start
            // A backtick fence's info string cannot contain backticks.
            if character == C.backtick, u.find("`", from: i, limit: lineEnd) != nil { return nil }
            return (character, count)
        }

        /// Highlights a fenced code block; returns where the next line starts.
        mutating func codeBlock(blockStart: Int, fenceStart: Int, fence: (character: UInt16, count: Int), openerEnd: Int) -> Int {
            let info = u.string(fenceStart + fence.count, openerEnd).trimmingCharacters(in: .whitespaces)
            let contentStart = min(openerEnd + 1, u.count)
            var contentEnd = u.count
            var blockEnd = u.count
            var line = contentStart
            while line < u.count {
                let end = u.lineEnd(from: line)
                let (_, first) = indentation(line, end)
                if first < end, u[first] == fence.character {
                    var i = first
                    while i < end && u[i] == fence.character { i += 1 }
                    if i - first >= fence.count && isBlank(i, end) {
                        contentEnd = line
                        blockEnd = end
                        break
                    }
                }
                line = end + 1
            }
            emit(fenceStart, blockEnd, .codeBlock)
            if !info.isEmpty { emit(fenceStart + fence.count, openerEnd, .attribute) }
            let language = info.split(whereSeparator: { $0 == " " || $0 == "{" || $0 == "," }).first.map(String.init) ?? ""
            if contentEnd > contentStart {
                if ["math", "katex"].contains(language.lowercased()) {
                    emit(contentStart, contentEnd, .math)
                    mathInterior(contentStart, contentEnd)
                } else if !language.isEmpty, let embedded {
                    let code = u.string(contentStart, contentEnd)
                    for span in embedded(code, language) {
                        let location = span.range.location + contentStart
                        guard span.range.location >= 0, location + span.range.length <= contentEnd else { continue }
                        spans.append(HighlightSpan(NSRange(location: location, length: span.range.length), span.token))
                    }
                }
            }
            return blockEnd >= u.count ? u.count : blockEnd + 1
        }

        func atxLevel(at start: Int, lineEnd: Int) -> Int? {
            var i = start
            while i < lineEnd && u[i] == C.hash { i += 1 }
            let level = i - start
            guard level >= 1 && level <= 6 else { return nil }
            return i == lineEnd || C.isSpace(u[i]) ? level : nil
        }

        /// `===` or `---` (setext underline).
        func isUnderline(_ start: Int, _ end: Int, character: UInt16) -> Bool {
            var i = start
            while i < end && u[i] == character { i += 1 }
            return i - start >= (character == C.minus ? 2 : 1) && isBlank(i, end)
        }

        /// `***`, `---`, `___` (spaces allowed between).
        func isThematicBreak(_ start: Int, _ end: Int) -> Bool {
            let character = u[start]
            guard character == C.star || character == C.minus || character == C.underscore else { return false }
            var count = 0
            for i in start..<end {
                if u[i] == character { count += 1 } else if !C.isSpace(u[i]) { return false }
            }
            return count >= 3
        }

        /// `|---|:---:|`, `--- | ---`.
        func isDelimiterRow(_ start: Int, _ end: Int) -> Bool {
            var dashes = 0
            var pipes = 0
            for i in start..<end {
                switch u[i] {
                case C.minus: dashes += 1
                case C.pipe: pipes += 1
                case C.colon, C.space, C.tab, C.cr: break
                default: return false
                }
            }
            return dashes >= 1 && (pipes >= 1)
        }

        mutating func pipes(_ start: Int, _ end: Int) {
            var i = start
            var inCode = false
            while i < end {
                if u[i] == C.backtick { inCode.toggle() }
                if u[i] == C.backslash { i += 2; continue }
                if u[i] == C.pipe && !inCode { emit(i, i + 1, .operator) }
                i += 1
            }
        }

        /// `- `, `* `, `+ `, `1. `, `1) ` → the end of the marker.
        func listMarkerEnd(at start: Int, lineEnd: Int) -> Int? {
            let c = u[start]
            if c == C.minus || c == C.star || c == C.plus {
                let next = start + 1
                return next == lineEnd || C.isSpace(u[next]) ? next : nil
            }
            var i = start
            while i < lineEnd && i - start < 9 && C.isDigit(u[i]) { i += 1 }
            guard i > start, i < lineEnd, u[i] == C.dot || u[i] == C.rparen else { return nil }
            let next = i + 1
            return next == lineEnd || C.isSpace(u[next]) ? next : nil
        }

        /// `[label]: url` or `[^note]: text`.
        func referenceDefinition(at start: Int, lineEnd: Int) -> (labelEnd: Int, urlStart: Int, urlEnd: Int, isFootnote: Bool)? {
            guard let close = u.find("]:", from: start + 1, limit: lineEnd), close > start + 1 else { return nil }
            if u.find("]", from: start + 1, limit: close) != nil { return nil }
            let labelEnd = close + 2
            let isFootnote = u.at(start + 1) == C.caret
            var urlStart = labelEnd
            while urlStart < lineEnd && C.isSpace(u[urlStart]) { urlStart += 1 }
            var urlEnd = urlStart
            while urlEnd < lineEnd && !C.isSpace(u[urlEnd]) { urlEnd += 1 }
            if !isFootnote && urlEnd == urlStart { return nil }
            return (labelEnd, urlStart, urlEnd, isFootnote)
        }

        /// Commands inside math.
        mutating func mathInterior(_ start: Int, _ end: Int) {
            var i = start
            while i < end {
                if u[i] == C.backslash, i + 1 < end, C.isAlpha(u[i + 1]) {
                    var stop = i + 1
                    while stop < end && C.isAlpha(u[stop]) { stop += 1 }
                    emit(i, stop, .command)
                    i = stop
                    continue
                }
                i += 1
            }
        }

        // MARK: Inline

        /// Inline markup in `start..<end` (one line). Emphasis spans are emitted for the whole run (delimiters
        /// included) and scanning continues inside, so code and links inside bold text keep their own colors.
        mutating func inline(_ start: Int, _ end: Int, inHeading: Bool) {
            var i = start
            var closers: [Int: Int] = [:]  // position → length of a closing delimiter already paired
            while i < end {
                if let length = closers[i] {
                    i += length
                    continue
                }
                let c = u[i]
                switch c {
                case C.backslash:
                    if i + 1 < end, C.isASCIIPunctuation(u[i + 1]) {
                        emit(i, i + 2, .escape)
                        i += 2
                        continue
                    }
                case C.backtick:
                    var n = i
                    while n < end && u[n] == C.backtick { n += 1 }
                    let run = n - i
                    if let close = closingBacktickRun(length: run, from: n, end: end) {
                        emit(i, close + run, .codeSpan)
                        i = close + run
                    } else {
                        i = n
                    }
                    continue
                case C.dollar:
                    if let mathEnd = inlineMath(at: i, end: end) {
                        emit(i, mathEnd, .math)
                        mathInterior(i, mathEnd)
                        i = mathEnd
                        continue
                    }
                case C.bang:
                    if u.at(i + 1) == C.lbracket, let linkEnd = link(at: i + 1, end: end, image: true) {
                        i = linkEnd
                        continue
                    }
                case C.lbracket:
                    if let linkEnd = link(at: i, end: end, image: false) {
                        i = linkEnd
                        continue
                    }
                case C.lt:
                    if let tagEnd = angle(at: i, end: end) {
                        i = tagEnd
                        continue
                    }
                case 104: // h: bare http(s) URLs
                    if (i == start || !C.isAlnum(u[i - 1])), u.matches("http://", at: i) || u.matches("https://", at: i) {
                        var stop = i
                        while stop < end && !C.isSpace(u[stop]) && u[stop] != C.gt && u[stop] != C.rparen && u[stop] != C.rbracket { stop += 1 }
                        while stop > i && [C.dot, 44, C.semicolon, C.colon, C.bang, C.question].contains(u[stop - 1]) { stop -= 1 }
                        emit(i, stop, .url)
                        i = stop
                        continue
                    }
                case C.star, C.underscore:
                    if !inHeading, let pair = emphasis(at: i, end: end, character: c) {
                        let token: HighlightToken = pair.length >= 3 ? .strongEmphasis : pair.length == 2 ? .strong : .emphasis
                        emit(i, pair.close + pair.length, token)
                        closers[pair.close] = pair.length
                        i += pair.length
                        continue
                    }
                    var n = i
                    while n < end && u[n] == c { n += 1 }
                    i = n
                    continue
                case C.tilde:
                    if u.at(i + 1) == C.tilde, i + 2 < end, !C.isSpace(u[i + 2]),
                       let close = u.find("~~", from: i + 2, limit: end), !C.isSpace(u[close - 1]) {
                        emit(i, close + 2, .strikethrough)
                        closers[close] = 2
                        i += 2
                        continue
                    }
                    if u.at(i + 1) != C.tilde, i + 1 < end, !C.isSpace(u[i + 1]),
                       let close = u.find("~", from: i + 1, limit: end), u.at(close + 1) != C.tilde,
                       !C.isSpace(u[close - 1]), u.find(" ", from: i, limit: close) == nil {
                        // ~subscript~
                        emit(i, close + 1, .attribute)
                        closers[close] = 1
                        i += 1
                        continue
                    }
                case C.equals:
                    if u.at(i + 1) == C.equals, i + 2 < end, !C.isSpace(u[i + 2]),
                       let close = u.find("==", from: i + 2, limit: end), !C.isSpace(u[close - 1]) {
                        emit(i, close + 2, .highlight)
                        closers[close] = 2
                        i += 2
                        continue
                    }
                case C.caret:
                    if i + 1 < end, !C.isSpace(u[i + 1]), let close = u.find("^", from: i + 1, limit: end),
                       u.find(" ", from: i, limit: close) == nil, close > i + 1 {
                        emit(i, close + 1, .attribute)
                        closers[close] = 1
                        i += 1
                        continue
                    }
                default:
                    break
                }
                i += 1
            }
        }

        func closingBacktickRun(length: Int, from start: Int, end: Int) -> Int? {
            var i = start
            while i < end {
                if u[i] == C.backtick {
                    var n = i
                    while n < end && u[n] == C.backtick { n += 1 }
                    if n - i == length { return i }
                    i = n
                    continue
                }
                i += 1
            }
            return nil
        }

        /// `$x$` (not `$ 5` or `5$`, so prices are left alone) and `$$x$$` within the line.
        func inlineMath(at start: Int, end: Int) -> Int? {
            if u.at(start + 1) == C.dollar {
                guard let close = u.find("$$", from: start + 2, limit: end), close > start + 2 else { return nil }
                return close + 2
            }
            guard start + 1 < end, !C.isSpace(u[start + 1]) else { return nil }
            if start > 0 && C.isDigit(u[start - 1]) { return nil }
            var i = start + 1
            while i < end {
                if u[i] == C.backslash { i += 2; continue }
                if u[i] == C.dollar {
                    guard !C.isSpace(u[i - 1]), i > start + 1 else { return nil }
                    if let next = u.at(i + 1), C.isDigit(next) { return nil }
                    return i + 1
                }
                i += 1
            }
            return nil
        }

        /// The emphasis run at `start` and where it closes.
        func emphasis(at start: Int, end: Int, character: UInt16) -> (length: Int, close: Int)? {
            var n = start
            while n < end && u[n] == character { n += 1 }
            let length = min(3, n - start)
            guard n - start <= 3, n < end, !C.isSpace(u[n]) else { return nil }
            // Underscores inside words (snake_case) are not emphasis.
            if character == C.underscore, start > 0, C.isAlnum(u[start - 1]) { return nil }
            var i = n
            while i < end {
                if u[i] == C.backtick, let close = closingBacktickRun(length: 1, from: i + 1, end: end) {
                    i = close + 1
                    continue
                }
                if u[i] == character {
                    var m = i
                    while m < end && u[m] == character { m += 1 }
                    if m - i == length, !C.isSpace(u[i - 1]),
                       character != C.underscore || m >= end || !C.isAlnum(u[m]) {
                        return (length, i)
                    }
                    i = m
                    continue
                }
                i += 1
            }
            return nil
        }

        /// `[text](url)`, `[text][ref]`, `[^note]`, `[[wiki]]`, `![alt](src)`, `![[embed]]`.
        mutating func link(at bracket: Int, end: Int, image: Bool) -> Int? {
            let start = image ? bracket - 1 : bracket
            // Wiki links and embeds.
            if u.at(bracket + 1) == C.lbracket {
                guard let close = u.find("]]", from: bracket + 2, limit: end) else { return nil }
                emit(start, close + 2, .link)
                return close + 2
            }
            // Footnote references.
            if u.at(bracket + 1) == C.caret {
                guard let close = u.find("]", from: bracket + 2, limit: end) else { return nil }
                emit(start, close + 1, .link)
                return close + 1
            }
            // The matching ] (brackets may nest; code spans inside are skipped).
            var depth = 0
            var i = bracket
            var closeBracket: Int?
            while i < end {
                switch u[i] {
                case C.backslash: i += 1
                case C.lbracket: depth += 1
                case C.rbracket:
                    depth -= 1
                    if depth == 0 { closeBracket = i }
                default: break
                }
                if closeBracket != nil { break }
                i += 1
            }
            guard let close = closeBracket else { return nil }
            let after = close + 1
            if after < end, u[after] == C.lparen {
                var parens = 0
                var j = after
                while j < end {
                    if u[j] == C.lparen { parens += 1 }
                    if u[j] == C.rparen {
                        parens -= 1
                        if parens == 0 { break }
                    }
                    j += 1
                }
                guard j < end else { return nil }
                emit(start, after, .link)
                inline(bracket + 1, close, inHeading: false)
                emit(after, j + 1, .url)
                return j + 1
            }
            if after < end, u[after] == C.lbracket, let refClose = u.find("]", from: after + 1, limit: end) {
                emit(start, refClose + 1, .link)
                return refClose + 1
            }
            return nil
        }

        /// `<https://…>`, `<mail@host>`, inline HTML tags and comments.
        mutating func angle(at start: Int, end: Int) -> Int? {
            if u.matches("<!--", at: start) {
                guard let close = u.find("-->", from: start + 4, limit: end) else { return nil }
                emit(start, close + 3, .comment)
                return close + 3
            }
            guard let next = u.at(start + 1), C.isAlpha(next) || next == C.slash,
                  let close = u.find(">", from: start + 1, limit: end) else { return nil }
            let inner = u.string(start + 1, close)
            if inner.contains("://") || (inner.contains("@") && !inner.contains(" ")) {
                emit(start, close + 1, .url)
            } else {
                emit(start, close + 1, .tag)
            }
            return close + 1
        }
    }

    // MARK: - LaTeX

    private struct LaTeXScanner {
        let u: Units
        var spans: [HighlightSpan] = []

        init(units: [UInt16]) { u = Units(u: units) }

        static let headingCommands: [String: HighlightToken] = [
            "part": .heading1, "chapter": .heading1, "title": .heading1,
            "section": .heading2, "subsection": .heading3, "subsubsection": .heading4,
            "paragraph": .heading5, "subparagraph": .heading6, "frametitle": .heading3
        ]
        static let argumentTokens: [String: HighlightToken] = [
            "textbf": .strong, "mathbf": .strong, "bf": .strong,
            "textit": .emphasis, "emph": .emphasis, "textsl": .emphasis,
            "texttt": .codeSpan, "url": .url, "href": .url,
            "label": .link, "ref": .link, "eqref": .link, "autoref": .link, "cref": .link, "Cref": .link,
            "pageref": .link, "cite": .link, "citep": .link, "citet": .link, "parencite": .link, "textcite": .link,
            "footcite": .link, "nameref": .link,
            "usepackage": .string, "RequirePackage": .string, "documentclass": .string, "input": .string,
            "include": .string, "includegraphics": .string, "bibliography": .string, "addbibresource": .string,
            "bibliographystyle": .string, "includeonly": .string
        ]
        static let mathEnvironments: Set<String> = [
            "equation", "equation*", "align", "align*", "gather", "gather*", "multline", "multline*", "eqnarray",
            "eqnarray*", "displaymath", "math", "flalign", "flalign*", "alignat", "alignat*", "split", "cases"
        ]
        static let verbatimEnvironments: Set<String> = ["verbatim", "verbatim*", "lstlisting", "minted", "Verbatim", "comment"]

        mutating func emit(_ start: Int, _ end: Int, _ token: HighlightToken) {
            guard end > start else { return }
            spans.append(HighlightSpan(NSRange(location: start, length: end - start), token))
        }

        mutating func run() {
            scan(0, u.count, inMath: false)
        }

        /// The index after the `{…}` group starting at `start` (nesting and escapes respected), limited to `end`.
        func groupEnd(_ start: Int, _ end: Int, open: UInt16 = C.lbrace, close: UInt16 = C.rbrace) -> Int? {
            guard start < end, u[start] == open else { return nil }
            var depth = 0
            var i = start
            while i < end {
                let c = u[i]
                if c == C.backslash { i += 2; continue }
                if c == open { depth += 1 }
                if c == close {
                    depth -= 1
                    if depth == 0 { return i + 1 }
                }
                // Arguments do not run past a blank line.
                if c == C.newline, u.at(i + 1) == C.newline { return nil }
                i += 1
            }
            return nil
        }

        func skipSpaces(_ start: Int, _ end: Int) -> Int {
            var i = start
            while i < end && C.isSpace(u[i]) { i += 1 }
            return i
        }

        mutating func comment(_ start: Int) -> Int {
            let end = u.lineEnd(from: start)
            emit(start, end, .comment)
            spans += ProseHighlighter.todoSpans(in: u, start, end)
            return end
        }

        // swiftlint:disable:next cyclomatic_complexity function_body_length
        mutating func scan(_ start: Int, _ end: Int, inMath: Bool) {
            var i = start
            while i < end {
                let c = u[i]
                switch c {
                case C.percent:
                    i = comment(i)
                    continue
                case C.dollar where !inMath:
                    let display = u.at(i + 1) == C.dollar
                    let delimiter = display ? "$$" : "$"
                    let contentStart = i + delimiter.utf16.count
                    if let close = mathClose(delimiter, from: contentStart, end: end) {
                        let stop = close + delimiter.utf16.count
                        emit(i, stop, .math)
                        scan(contentStart, close, inMath: true)
                        i = stop
                        continue
                    }
                case C.backslash:
                    guard i + 1 < end else { i += 1; continue }
                    let next = u[i + 1]
                    // \( … \) and \[ … \]
                    if !inMath, next == C.lparen || next == C.lbracket {
                        let closer = next == C.lparen ? "\\)" : "\\]"
                        if let close = u.find(closer, from: i + 2, limit: end) {
                            emit(i, close + 2, .math)
                            scan(i + 2, close, inMath: true)
                            i = close + 2
                            continue
                        }
                    }
                    if !C.isAlpha(next) && next != 64 {
                        // \\, \{, \%, \$, \&, \_, \# …
                        emit(i, i + 2, next == C.backslash ? .operator : .escape)
                        i += 2
                        continue
                    }
                    var nameEnd = i + 1
                    while nameEnd < end && (C.isAlpha(u[nameEnd]) || u[nameEnd] == 64) { nameEnd += 1 }
                    let name = u.string(i + 1, nameEnd)
                    if !inMath, name == "begin" || name == "end", let argEnd = groupEnd(nameEnd, end) {
                        emit(i, argEnd, .environment)
                        let environmentName = u.string(nameEnd + 1, argEnd - 1)
                        if name == "begin" {
                            i = environmentContents(environmentName, beginEnd: argEnd, end: end)
                        } else {
                            i = argEnd
                        }
                        continue
                    }
                    if name == "verb", nameEnd < end, !C.isAlpha(u[nameEnd]) {
                        let delimiter: UInt16? = u[nameEnd] == C.star ? u.at(nameEnd + 1) : Optional(u[nameEnd])
                        let open = u[nameEnd] == C.star ? nameEnd + 1 : nameEnd
                        if let delimiter, let close = u.find([delimiter], from: open + 1, limit: u.lineEnd(from: open)) {
                            emit(i, close + 1, .codeSpan)
                            i = close + 1
                            continue
                        }
                    }
                    emit(i, nameEnd, .command)
                    if !inMath, let token = Self.headingCommands[name] ?? Self.argumentTokens[name] {
                        // Skip a star and optional arguments, then style the mandatory argument.
                        var j = nameEnd
                        if j < end, u[j] == C.star {
                            emit(j, j + 1, .command)
                            j += 1
                        }
                        j = skipSpaces(j, end)
                        while j < end, u[j] == C.lbracket, let optionEnd = groupEnd(j, end, open: C.lbracket, close: C.rbracket) {
                            emit(j, optionEnd, .property)
                            j = skipSpaces(optionEnd, end)
                        }
                        if let argEnd = groupEnd(j, end) {
                            emit(j, argEnd, token)
                            // Inside the argument: nested commands, math…
                            if token != .url && token != .string && token != .link {
                                scan(j + 1, argEnd - 1, inMath: false)
                            }
                            // \href{url}{text}: the second argument is the text.
                            if name == "href", let textEnd = groupEnd(argEnd, end) {
                                emit(argEnd, textEnd, .link)
                                scan(argEnd + 1, textEnd - 1, inMath: false)
                                i = textEnd
                            } else {
                                i = argEnd
                            }
                            continue
                        }
                        i = j
                        continue
                    }
                    i = nameEnd
                    continue
                case C.lbrace, C.rbrace, C.lbracket, C.rbracket:
                    emit(i, i + 1, .punctuation)
                case C.amp, C.tilde:
                    emit(i, i + 1, .operator)
                case C.caret where inMath, C.underscore where inMath:
                    emit(i, i + 1, .operator)
                default:
                    if inMath, C.isDigit(c) {
                        var stop = i + 1
                        while stop < end && (C.isDigit(u[stop]) || u[stop] == C.dot) { stop += 1 }
                        emit(i, stop, .number)
                        i = stop
                        continue
                    }
                }
                i += 1
            }
        }

        /// The closing `$`/`$$` of math opened before `start` (not across a blank line).
        func mathClose(_ delimiter: String, from start: Int, end: Int) -> Int? {
            let units = Array(delimiter.utf16)
            var i = start
            while i < end {
                let c = u[i]
                if c == C.backslash { i += 2; continue }
                if c == C.newline, u.at(i + 1) == C.newline || (u.at(i + 1).map(C.isSpace) == true && blankLineFollows(i + 1)) {
                    return nil
                }
                if u.matches(units, at: i) {
                    // $…$ must not be empty; "$$" as an inline delimiter is display math.
                    if units.count == 1 && i == start { return nil }
                    return i
                }
                i += 1
            }
            return nil
        }

        func blankLineFollows(_ start: Int) -> Bool {
            var i = start
            while i < u.count && C.isSpace(u[i]) { i += 1 }
            return i >= u.count || u[i] == C.newline
        }

        /// After `\begin{name}`: verbatim contents, math contents, or normal scanning. Returns where to continue.
        mutating func environmentContents(_ name: String, beginEnd: Int, end: Int) -> Int {
            let closing = "\\end{" + name + "}"
            if Self.verbatimEnvironments.contains(name) {
                let close = u.find(closing, from: beginEnd, limit: end) ?? end
                emit(beginEnd, close, name == "comment" ? .comment : .codeBlock)
                return close
            }
            if Self.mathEnvironments.contains(name) {
                let close = u.find(closing, from: beginEnd, limit: end) ?? end
                emit(beginEnd, close, .math)
                scan(beginEnd, close, inMath: true)
                return close
            }
            return beginEnd
        }
    }

    // MARK: - HTML / XML

    private struct MarkupScanner {
        let u: Units
        let embedded: Embedded?
        var spans: [HighlightSpan] = []

        init(units: [UInt16], embedded: Embedded?) {
            u = Units(u: units)
            self.embedded = embedded
        }

        mutating func emit(_ start: Int, _ end: Int, _ token: HighlightToken) {
            guard end > start else { return }
            spans.append(HighlightSpan(NSRange(location: start, length: end - start), token))
        }

        mutating func run() {
            var i = 0
            while i < u.count {
                let c = u[i]
                if c == C.lt {
                    if u.matches("<!--", at: i) {
                        let close = u.find("-->", from: i + 4)
                        let end = close.map { $0 + 3 } ?? u.count
                        emit(i, end, .comment)
                        spans += ProseHighlighter.todoSpans(in: u, i, end)
                        i = end
                        continue
                    }
                    if u.matches("<![CDATA[", at: i) {
                        let end = u.find("]]>", from: i + 9).map { $0 + 3 } ?? u.count
                        emit(i, end, .string)
                        i = end
                        continue
                    }
                    if u.at(i + 1) == C.bang || u.at(i + 1) == C.question {
                        let end = u.find(">", from: i + 2).map { $0 + 1 } ?? u.count
                        emit(i, end, .preprocessor)
                        i = end
                        continue
                    }
                    if let next = u.at(i + 1), C.isAlpha(next) || next == C.slash || next == C.underscore || next == C.colon {
                        i = tag(at: i)
                        continue
                    }
                } else if c == C.amp {
                    // Entities: &amp; &#123; &#x1F600;
                    var stop = i + 1
                    while stop < u.count && stop - i < 12 && (C.isAlnum(u[stop]) || u[stop] == C.hash) { stop += 1 }
                    if stop < u.count, u[stop] == C.semicolon, stop > i + 1 {
                        emit(i, stop + 1, .escape)
                        i = stop + 1
                        continue
                    }
                }
                i += 1
            }
        }

        /// A start or end tag with its attributes; `<script>` and `<style>` contents are highlighted as code.
        mutating func tag(at start: Int) -> Int {
            var i = start + 1
            let isClosing = u[i] == C.slash
            if isClosing { i += 1 }
            let nameStart = i
            while i < u.count && (C.isAlnum(u[i]) || u[i] == C.minus || u[i] == C.colon || u[i] == C.underscore || u[i] == C.dot) { i += 1 }
            let name = u.string(nameStart, i).lowercased()
            emit(start, nameStart, .punctuation)
            emit(nameStart, i, .tag)
            var selfClosing = false
            while i < u.count {
                let c = u[i]
                if c == C.gt {
                    emit(i, i + 1, .punctuation)
                    i += 1
                    break
                }
                if c == C.slash, u.at(i + 1) == C.gt {
                    emit(i, i + 2, .punctuation)
                    selfClosing = true
                    i += 2
                    break
                }
                if c == C.lt { break } // Unclosed tag.
                if c == C.quote || c == C.apostrophe {
                    let close = u.find([c], from: i + 1) ?? (u.count - 1)
                    emit(i, close + 1, .string)
                    i = close + 1
                    continue
                }
                if c == C.equals {
                    emit(i, i + 1, .operator)
                    i += 1
                    // Unquoted values.
                    if i < u.count, u[i] != C.quote, u[i] != C.apostrophe, !C.isWhitespace(u[i]) {
                        let valueStart = i
                        while i < u.count && !C.isWhitespace(u[i]) && u[i] != C.gt { i += 1 }
                        emit(valueStart, i, .string)
                    }
                    continue
                }
                if C.isAlpha(c) || c == C.colon || c == C.underscore || c == 64 {
                    let attributeStart = i
                    while i < u.count && (C.isAlnum(u[i]) || [C.minus, C.colon, C.underscore, C.dot, 64].contains(u[i])) { i += 1 }
                    emit(attributeStart, i, .attribute)
                    continue
                }
                i += 1
            }
            // Script and style contents.
            if !isClosing, !selfClosing, name == "script" || name == "style" {
                let closing = "</" + name
                var close = i
                while close < u.count, !u.matchesIgnoringCase(closing, at: close) { close += 1 }
                if close > i, let embedded {
                    let code = u.string(i, close)
                    for span in embedded(code, name == "script" ? "javascript" : "css") {
                        let location = span.range.location + i
                        guard span.range.location >= 0, location + span.range.length <= close else { continue }
                        spans.append(HighlightSpan(NSRange(location: location, length: span.range.length), span.token))
                    }
                }
                return close
            }
            return i
        }
    }
}
