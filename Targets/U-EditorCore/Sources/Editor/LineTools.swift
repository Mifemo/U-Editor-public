import Foundation

/// Editor ▸ Lines and Edit ▸ Transformations: line operations (sort, reverse, unique, shuffle, trim) and identifier
/// case conversions, plus Expand/Shrink Selection. All functions are pure and return a `TextEditing.Edit`.
enum LineTools {
    enum LineOperation: String, CaseIterable {
        case sortAscending, sortDescending, reverse, unique, shuffle, trimTrailingWhitespace
    }

    enum CaseStyle: String, CaseIterable {
        case camel, snake, kebab, title, upper, lower
    }

    // MARK: Lines

    /// Applies `operation` to the lines the selection touches, or to the whole text when nothing is selected.
    /// Returns nil when nothing would change.
    static func apply(_ operation: LineOperation, in text: String, selection: NSRange,
                      shuffle: ([String]) -> [String] = { $0.shuffled() }) -> TextEditing.Edit? {
        let ns = text as NSString
        let block = selection.length == 0
            ? NSRange(location: 0, length: ns.length)
            : ns.lineRange(for: selection)
        var content = ns.substring(with: block)
        let trailingNewline = content.hasSuffix("\n")
        if trailingNewline { content.removeLast() }
        let lines = content.components(separatedBy: "\n")
        let result: [String]
        switch operation {
        case .sortAscending:
            result = lines.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        case .sortDescending:
            result = lines.sorted { $0.localizedStandardCompare($1) == .orderedDescending }
        case .reverse:
            result = lines.reversed()
        case .unique:
            var seen = Set<String>()
            result = lines.filter { seen.insert($0).inserted }
        case .shuffle:
            result = shuffle(lines)
        case .trimTrailingWhitespace:
            result = lines.map { line in
                var line = line
                while let last = line.last, last == " " || last == "\t" { line.removeLast() }
                return line
            }
        }
        let replacement = result.joined(separator: "\n") + (trailingNewline ? "\n" : "")
        guard replacement != ns.substring(with: block) else { return nil }
        let length = (replacement as NSString).length - (trailingNewline ? 1 : 0)
        let selectionAfter = selection.length == 0
            ? NSRange(location: min(selection.location, (replacement as NSString).length), length: 0)
            : NSRange(location: block.location, length: max(0, length))
        return TextEditing.Edit(range: block, replacement: replacement, selection: selectionAfter)
    }

    // MARK: Case

    /// Converts the selection (or the word at the caret) line by line.
    static func convert(_ style: CaseStyle, in text: String, selection: NSRange) -> TextEditing.Edit? {
        let ns = text as NSString
        let range = selection.length > 0 ? selection : wordRange(in: ns, at: selection.location)
        guard range.length > 0 else { return nil }
        let original = ns.substring(with: range)
        let converted = original.components(separatedBy: "\n").map { convert($0, to: style) }.joined(separator: "\n")
        guard converted != original else { return nil }
        return TextEditing.Edit(range: range, replacement: converted,
                                selection: NSRange(location: range.location, length: (converted as NSString).length))
    }

    /// `line` in `style`, keeping its leading and trailing whitespace.
    static func convert(_ line: String, to style: CaseStyle) -> String {
        let leading = String(line.prefix(while: \.isWhitespace))
        let trailing = String(line.reversed().prefix(while: \.isWhitespace).reversed())
        guard leading.count < line.count else { return line }
        let core = String(line.dropFirst(leading.count).dropLast(trailing.count))
        let words = identifierWords(core)
        let body: String
        switch style {
        case .camel:
            body = words.enumerated().map { $0 == 0 ? $1.lowercased() : $1.lowercased().capitalized }.joined()
        case .snake:
            body = words.map { $0.lowercased() }.joined(separator: "_")
        case .kebab:
            body = words.map { $0.lowercased() }.joined(separator: "-")
        case .title:
            body = core.capitalized
        case .upper:
            body = core.uppercased()
        case .lower:
            body = core.lowercased()
        }
        return leading + body + trailing
    }

    /// The words of an identifier or phrase: split at spaces, `_`, `-`, `.` and camel-case humps
    /// ("parseHTTPResponse2" → parse, HTTP, Response2).
    static func identifierWords(_ text: String) -> [String] {
        var words: [String] = []
        var current = ""
        let chars = Array(text)
        for (index, char) in chars.enumerated() {
            if char == " " || char == "_" || char == "-" || char == "." || char == "\t" {
                if !current.isEmpty { words.append(current); current = "" }
                continue
            }
            if char.isUppercase, let last = current.last {
                let nextIsLower = index + 1 < chars.count && chars[index + 1].isLowercase
                if last.isLowercase || last.isNumber || (last.isUppercase && nextIsLower) {
                    words.append(current)
                    current = ""
                }
            }
            current.append(char)
        }
        if !current.isEmpty { words.append(current) }
        return words
    }

    // MARK: Expand / Shrink Selection

    /// The smallest meaningful range that strictly contains `selection`: word, string contents, string, bracket
    /// contents, brackets, line contents, line, paragraph, whole text.
    static func expandedSelection(in text: String, from selection: NSRange) -> NSRange? {
        let ns = text as NSString
        let all = NSRange(location: 0, length: ns.length)
        var candidates: [NSRange] = [wordRange(in: ns, at: selection.location)]
        candidates += quoteRanges(in: ns, around: selection)
        candidates += bracketRanges(in: ns, around: selection)
        let line = ns.lineRange(for: selection)
        candidates.append(trimmed(line, in: ns))
        candidates.append(line)
        candidates.append(paragraphRange(in: ns, around: selection))
        candidates.append(all)
        return candidates
            .filter { contains($0, selection) && !NSEqualRanges($0, selection) }
            .min { $0.length < $1.length }
    }

    private static func contains(_ outer: NSRange, _ inner: NSRange) -> Bool {
        outer.location <= inner.location && NSMaxRange(outer) >= NSMaxRange(inner)
    }

    static func wordRange(in ns: NSString, at location: Int) -> NSRange {
        let isWord: (unichar) -> Bool = { c in
            guard let scalar = UnicodeScalar(c) else { return false }
            return CharacterSet.alphanumerics.contains(scalar) || c == 95 // _
        }
        var start = min(location, ns.length)
        var end = start
        while start > 0, isWord(ns.character(at: start - 1)) { start -= 1 }
        while end < ns.length, isWord(ns.character(at: end)) { end += 1 }
        return NSRange(location: start, length: end - start)
    }

    /// Contents and full range of the quoted string on the selection's line that encloses it.
    private static func quoteRanges(in ns: NSString, around selection: NSRange) -> [NSRange] {
        let line = ns.lineRange(for: NSRange(location: selection.location, length: 0))
        var result: [NSRange] = []
        for quote in ["\"", "'", "`"] {
            let q = (quote as NSString).character(at: 0)
            var open: Int?
            var index = line.location
            while index < NSMaxRange(line) {
                let c = ns.character(at: index)
                if c == 92 { index += 2; continue } // backslash escape
                if c == q {
                    if let start = open {
                        let full = NSRange(location: start, length: index + 1 - start)
                        if contains(full, selection) {
                            result.append(NSRange(location: start + 1, length: index - start - 1))
                            result.append(full)
                        }
                        open = nil
                    } else {
                        open = index
                    }
                }
                index += 1
            }
        }
        return result
    }

    /// Contents and full range of the innermost (), [] or {} pair around the selection.
    private static func bracketRanges(in ns: NSString, around selection: NSRange) -> [NSRange] {
        let pairs: [unichar: unichar] = [40: 41, 91: 93, 123: 125] // ( ) [ ] { }
        let closers = Set(pairs.values)
        var depth: [unichar: Int] = [:]
        var index = selection.location - 1
        while index >= 0 {
            let c = ns.character(at: index)
            if closers.contains(c) {
                depth[c, default: 0] += 1
            } else if let close = pairs[c] {
                if depth[close, default: 0] > 0 {
                    depth[close]! -= 1
                } else if let end = matchingClose(in: ns, open: c, close: close, from: NSMaxRange(selection)) {
                    let full = NSRange(location: index, length: end + 1 - index)
                    return [NSRange(location: index + 1, length: end - index - 1), full]
                }
            }
            index -= 1
        }
        return []
    }

    private static func matchingClose(in ns: NSString, open: unichar, close: unichar, from start: Int) -> Int? {
        var depth = 0
        var index = start
        while index < ns.length {
            let c = ns.character(at: index)
            if c == open { depth += 1 } else if c == close {
                if depth == 0 { return index }
                depth -= 1
            }
            index += 1
        }
        return nil
    }

    private static func trimmed(_ range: NSRange, in ns: NSString) -> NSRange {
        var start = range.location
        var end = NSMaxRange(range)
        let space: (unichar) -> Bool = { $0 == 32 || $0 == 9 || $0 == 10 || $0 == 13 }
        while start < end, space(ns.character(at: start)) { start += 1 }
        while end > start, space(ns.character(at: end - 1)) { end -= 1 }
        return NSRange(location: start, length: end - start)
    }

    /// The run of non-blank lines around the selection.
    private static func paragraphRange(in ns: NSString, around selection: NSRange) -> NSRange {
        let isBlank: (NSRange) -> Bool = { ns.substring(with: $0).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        var first = ns.lineRange(for: NSRange(location: selection.location, length: 0))
        var last = ns.lineRange(for: NSRange(location: max(selection.location, NSMaxRange(selection) - 1), length: 0))
        while first.location > 0 {
            let previous = ns.lineRange(for: NSRange(location: first.location - 1, length: 0))
            if isBlank(previous) { break }
            first = previous
        }
        while NSMaxRange(last) < ns.length {
            let next = ns.lineRange(for: NSRange(location: NSMaxRange(last), length: 0))
            if isBlank(next) { break }
            last = next
        }
        return NSRange(location: first.location, length: NSMaxRange(last) - first.location)
    }
}
