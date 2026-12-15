import Foundation

/// A range selected by a text object: end exclusive; `linewise` ranges use only the lines.
private struct OpenTag {
    var name: String
    var start: Int
    var end: Int
}

struct VimObjectRange: Equatable {
    var start: VimPosition
    var end: VimPosition
    var linewise: Bool
}

enum VimChars {
    static func isBlank(_ c: Character) -> Bool { c == " " || c == "\t" }

    /// 0 blank, 1 punctuation, 2 word character. With `big` everything that is not blank is one class (WORD).
    static func charClass(_ c: Character, big: Bool) -> Int {
        if c == " " || c == "\t" { return 0 }
        if big { return 1 }
        if c.isLetter || c.isNumber || c == "_" { return 2 }
        return 1
    }

    static func isWordCharacter(_ c: Character) -> Bool { c.isLetter || c.isNumber || c == "_" }
}

/// Motions and text objects: pure functions of the buffer.
extension VimBuffer {
    var lastLineIndex: Int { max(0, lineCount - 1) }

    func firstNonBlank(line index: Int) -> Int {
        let chars = line(at: index)
        var i = 0
        while i < chars.count && VimChars.isBlank(chars[i]) { i += 1 }
        return i >= chars.count ? max(0, chars.count - 1) : i
    }

    func indentation(of index: Int) -> String {
        let chars = line(at: index)
        var i = 0
        while i < chars.count && VimChars.isBlank(chars[i]) { i += 1 }
        return String(chars[0..<i])
    }

    func isBlankLine(_ index: Int) -> Bool {
        line(at: index).allSatisfy { VimChars.isBlank($0) }
    }

    // MARK: Words

    /// `w` / `W`: the start of the next word. At the end of the buffer: the end of the last line.
    func wordForward(from start: VimPosition, big: Bool) -> VimPosition {
        var l = start.line
        var c = start.column
        var chars = line(at: l)
        if c < chars.count {
            let cls = VimChars.charClass(chars[c], big: big)
            if cls != 0 {
                while c < chars.count && VimChars.charClass(chars[c], big: big) == cls { c += 1 }
            }
        }
        while true {
            while c < chars.count && VimChars.charClass(chars[c], big: big) == 0 { c += 1 }
            if c < chars.count { return VimPosition(l, c) }
            if l + 1 >= lineCount { return VimPosition(l, chars.count) }
            l += 1
            c = 0
            chars = line(at: l)
            if chars.isEmpty { return VimPosition(l, 0) }
        }
    }

    /// `e` / `E`: the end of the word (of the next word when the caret is on the end of one).
    func wordEnd(from start: VimPosition, big: Bool) -> VimPosition {
        var l = start.line
        var c = start.column + 1
        var chars = line(at: l)
        while true {
            if c >= chars.count {
                if l + 1 >= lineCount { return VimPosition(l, max(0, chars.count - 1)) }
                l += 1
                c = 0
                chars = line(at: l)
                continue
            }
            if VimChars.charClass(chars[c], big: big) == 0 {
                c += 1
                continue
            }
            break
        }
        let cls = VimChars.charClass(chars[c], big: big)
        while c + 1 < chars.count && VimChars.charClass(chars[c + 1], big: big) == cls { c += 1 }
        return VimPosition(l, c)
    }

    /// `b` / `B`: the start of the word before the caret.
    func wordBackward(from start: VimPosition, big: Bool) -> VimPosition {
        var l = start.line
        var chars = line(at: l)
        var c = min(start.column, chars.count) - 1
        while true {
            if c < 0 {
                if l == 0 { return VimPosition(0, 0) }
                l -= 1
                chars = line(at: l)
                if chars.isEmpty { return VimPosition(l, 0) }
                c = chars.count - 1
                continue
            }
            if VimChars.charClass(chars[c], big: big) == 0 {
                c -= 1
                continue
            }
            break
        }
        let cls = VimChars.charClass(chars[c], big: big)
        while c > 0 && VimChars.charClass(chars[c - 1], big: big) == cls { c -= 1 }
        return VimPosition(l, c)
    }

    /// `ge` / `gE`: the end of the previous word.
    func wordEndBackward(from start: VimPosition, big: Bool) -> VimPosition {
        var l = start.line
        var chars = line(at: l)
        var c = min(start.column, chars.count - 1)
        if c >= 0 {
            let cls = VimChars.charClass(chars[c], big: big)
            if cls != 0 {
                while c >= 0 && VimChars.charClass(chars[c], big: big) == cls { c -= 1 }
            } else {
                c -= 1
            }
        }
        while true {
            if c < 0 {
                if l == 0 { return VimPosition(0, 0) }
                l -= 1
                chars = line(at: l)
                if chars.isEmpty { return VimPosition(l, 0) }
                c = chars.count - 1
                continue
            }
            if VimChars.charClass(chars[c], big: big) == 0 {
                c -= 1
                continue
            }
            return VimPosition(l, c)
        }
    }

    // MARK: Paragraphs

    /// `}`: the next empty line (the end of the buffer when there is none).
    func paragraphForward(from start: VimPosition) -> VimPosition {
        var l = start.line
        let last = lastLineIndex
        while l < last && lineLength(at: l) == 0 { l += 1 }
        while l < last && lineLength(at: l) != 0 { l += 1 }
        if lineLength(at: l) != 0 { return VimPosition(l, lineLength(at: l)) }
        return VimPosition(l, 0)
    }

    /// `{`: the previous empty line (the start of the buffer when there is none).
    func paragraphBackward(from start: VimPosition) -> VimPosition {
        var l = start.line
        while l > 0 && lineLength(at: l) == 0 { l -= 1 }
        while l > 0 && lineLength(at: l) != 0 { l -= 1 }
        return VimPosition(l, 0)
    }

    // MARK: Brackets

    /// `%`: the bracket matching the first bracket at or after the caret on its line.
    func matchingBracket(from start: VimPosition) -> VimPosition? {
        let chars = line(at: start.line)
        let opens: [Character] = ["(", "[", "{"]
        let closes: [Character] = [")", "]", "}"]
        var idx = start.column
        while idx < chars.count && !opens.contains(chars[idx]) && !closes.contains(chars[idx]) { idx += 1 }
        guard idx < chars.count else { return nil }
        let here = VimPosition(start.line, idx)
        let ch = chars[idx]
        if let o = opens.firstIndex(of: ch) {
            return findMatchingClose(after: here, open: ch, close: closes[o])
        }
        if let k = closes.firstIndex(of: ch) {
            return findUnmatchedOpen(before: here, open: opens[k], close: ch)
        }
        return nil
    }

    func findUnmatchedOpen(before start: VimPosition, open: Character, close: Character) -> VimPosition? {
        var depth = 0
        var l = start.line
        var c = start.column - 1
        while l >= 0 {
            let chars = line(at: l)
            if c >= chars.count { c = chars.count - 1 }
            while c >= 0 {
                if chars[c] == close {
                    depth += 1
                } else if chars[c] == open {
                    if depth == 0 { return VimPosition(l, c) }
                    depth -= 1
                }
                c -= 1
            }
            l -= 1
            c = l >= 0 ? lineLength(at: l) - 1 : -1
        }
        return nil
    }

    func findMatchingClose(after start: VimPosition, open: Character, close: Character) -> VimPosition? {
        var depth = 0
        var l = start.line
        var c = start.column + 1
        while l < lineCount {
            let chars = line(at: l)
            while c < chars.count {
                if chars[c] == open {
                    depth += 1
                } else if chars[c] == close {
                    if depth == 0 { return VimPosition(l, c) }
                    depth -= 1
                }
                c += 1
            }
            l += 1
            c = 0
        }
        return nil
    }

    // MARK: Text objects

    /// The range of a text object (`kind` is "i" or "a", `target` the character after it).
    func textObject(kind: Character, target: Character, at p: VimPosition, count: Int) -> VimObjectRange? {
        let inner = kind == "i"
        let n = max(1, count)
        switch target {
        case "w": return wordObject(inner: inner, big: false, at: p, count: n)
        case "W": return wordObject(inner: inner, big: true, at: p, count: n)
        case "(", ")", "b": return pairObject(inner: inner, open: "(", close: ")", at: p, count: n)
        case "[", "]": return pairObject(inner: inner, open: "[", close: "]", at: p, count: n)
        case "{", "}", "B": return pairObject(inner: inner, open: "{", close: "}", at: p, count: n)
        case "<", ">": return pairObject(inner: inner, open: "<", close: ">", at: p, count: n)
        case "\"", "'", "`": return quoteObject(inner: inner, quote: target, at: p)
        case "t": return tagObject(inner: inner, at: p, count: n)
        case "p": return paragraphObject(inner: inner, at: p, count: n)
        default: return nil
        }
    }

    private func wordObject(inner: Bool, big: Bool, at p: VimPosition, count: Int) -> VimObjectRange? {
        let chars = line(at: p.line)
        if chars.isEmpty { return VimObjectRange(start: p, end: p, linewise: false) }
        let at = min(p.column, chars.count - 1)
        let cls = VimChars.charClass(chars[at], big: big)
        var s = at
        while s > 0 && VimChars.charClass(chars[s - 1], big: big) == cls { s -= 1 }
        var e = at + 1
        while e < chars.count && VimChars.charClass(chars[e], big: big) == cls { e += 1 }
        if inner {
            var remaining = count - 1
            while remaining > 0 && e < chars.count {
                let next = VimChars.charClass(chars[e], big: big)
                while e < chars.count && VimChars.charClass(chars[e], big: big) == next { e += 1 }
                remaining -= 1
            }
            return VimObjectRange(start: VimPosition(p.line, s), end: VimPosition(p.line, e), linewise: false)
        }
        // Around: a word with the blanks after it (or a blank run with the word after it).
        func unitEnd(from index: Int) -> Int {
            var j = index
            let cl = VimChars.charClass(chars[j], big: big)
            while j < chars.count && VimChars.charClass(chars[j], big: big) == cl { j += 1 }
            if cl != 0 {
                while j < chars.count && VimChars.charClass(chars[j], big: big) == 0 { j += 1 }
            } else if j < chars.count {
                let c2 = VimChars.charClass(chars[j], big: big)
                while j < chars.count && VimChars.charClass(chars[j], big: big) == c2 { j += 1 }
            }
            return j
        }
        var end = unitEnd(from: s)
        var remaining = count - 1
        while remaining > 0 && end < chars.count {
            end = unitEnd(from: end)
            remaining -= 1
        }
        var startColumn = s
        if cls != 0, VimChars.charClass(chars[end - 1], big: big) != 0 {
            while startColumn > 0 && VimChars.charClass(chars[startColumn - 1], big: big) == 0 { startColumn -= 1 }
        }
        return VimObjectRange(start: VimPosition(p.line, startColumn), end: VimPosition(p.line, end), linewise: false)
    }

    private func pairObject(inner: Bool, open: Character, close: Character, at p: VimPosition, count: Int) -> VimObjectRange? {
        let chars = line(at: p.line)
        let here: Character? = p.column < chars.count ? chars[p.column] : nil
        var openPos: VimPosition?
        if here == open {
            openPos = p
        } else {
            openPos = findUnmatchedOpen(before: p, open: open, close: close)
        }
        if openPos == nil {
            for col in p.column..<chars.count {
                if chars[col] == open {
                    openPos = VimPosition(p.line, col)
                    break
                }
            }
        }
        var level = 1
        while level < count, let current = openPos {
            openPos = findUnmatchedOpen(before: current, open: open, close: close)
            level += 1
        }
        guard let o = openPos, let c = findMatchingClose(after: o, open: open, close: close) else { return nil }
        if !inner {
            return VimObjectRange(start: o, end: VimPosition(c.line, c.column + 1), linewise: false)
        }
        var innerStart = VimPosition(o.line, o.column + 1)
        var innerEnd = c
        // A block whose brackets are alone on their lines: the lines in between.
        let openAtLineEnd = innerStart.column >= lineLength(at: o.line)
        let closeAfterBlanks = line(at: c.line)[0..<c.column].allSatisfy { VimChars.isBlank($0) }
        if openAtLineEnd && closeAfterBlanks && c.line > o.line {
            if c.line - o.line >= 2 {
                return VimObjectRange(start: VimPosition(o.line + 1, 0), end: VimPosition(c.line - 1, 0), linewise: true)
            }
            innerStart = VimPosition(c.line, 0)
            innerEnd = VimPosition(c.line, 0)
        } else if openAtLineEnd {
            innerStart = VimPosition(o.line + 1, 0)
        }
        return VimObjectRange(start: innerStart, end: innerEnd, linewise: false)
    }

    private func quoteObject(inner: Bool, quote: Character, at p: VimPosition) -> VimObjectRange? {
        let chars = line(at: p.line)
        var quotes: [Int] = []
        var i = 0
        while i < chars.count {
            if chars[i] == "\\" {
                i += 2
                continue
            }
            if chars[i] == quote { quotes.append(i) }
            i += 1
        }
        var pair: (Int, Int)?
        var k = 0
        while k + 1 < quotes.count {
            if p.column <= quotes[k + 1] {
                pair = (quotes[k], quotes[k + 1])
                break
            }
            k += 2
        }
        guard let (a, b) = pair else { return nil }
        if inner {
            return VimObjectRange(start: VimPosition(p.line, a + 1), end: VimPosition(p.line, b), linewise: false)
        }
        var end = b + 1
        var start = a
        if end < chars.count, VimChars.isBlank(chars[end]) {
            while end < chars.count && VimChars.isBlank(chars[end]) { end += 1 }
        } else {
            while start > 0 && VimChars.isBlank(chars[start - 1]) { start -= 1 }
        }
        return VimObjectRange(start: VimPosition(p.line, start), end: VimPosition(p.line, end), linewise: false)
    }

    private func paragraphObject(inner: Bool, at p: VimPosition, count: Int) -> VimObjectRange? {
        let last = lastLineIndex
        let blank = isBlankLine(p.line)
        var s = p.line
        while s > 0 && isBlankLine(s - 1) == blank { s -= 1 }
        var e = p.line
        while e < last && isBlankLine(e + 1) == blank { e += 1 }
        var remaining = count - 1
        if inner {
            while remaining > 0 && e < last {
                let kind = isBlankLine(e + 1)
                e += 1
                while e < last && isBlankLine(e + 1) == kind { e += 1 }
                remaining -= 1
            }
        } else {
            func extend() {
                guard e < last else { return }
                let kind = isBlankLine(e + 1)
                e += 1
                while e < last && isBlankLine(e + 1) == kind { e += 1 }
            }
            if e < last {
                extend()
            } else if !blank {
                while s > 0 && isBlankLine(s - 1) { s -= 1 }
            }
            while remaining > 0 && e < last {
                extend()
                extend()
                remaining -= 1
            }
        }
        return VimObjectRange(start: VimPosition(s, 0), end: VimPosition(e, 0), linewise: true)
    }

    // MARK: Tags

    private func tagObject(inner: Bool, at p: VimPosition, count: Int) -> VimObjectRange? {
        var flat: [Character] = []
        var starts: [Int] = []
        for l in 0..<lineCount {
            starts.append(flat.count)
            flat.append(contentsOf: line(at: l))
            flat.append("\n")
        }
        func offset(_ pos: VimPosition) -> Int { starts[pos.line] + pos.column }
        func position(_ off: Int) -> VimPosition {
            var lo = 0
            var hi = starts.count - 1
            while lo < hi {
                let mid = (lo + hi + 1) / 2
                if starts[mid] <= off { lo = mid } else { hi = mid - 1 }
            }
            return VimPosition(lo, off - starts[lo])
        }
        let caret = offset(p)
        let voidTags: Set<String> = ["br", "hr", "img", "input", "meta", "link", "area", "base", "col", "embed", "source", "wbr"]
        var stack: [OpenTag] = []
        var pairs: [(open: OpenTag, closeStart: Int, closeEnd: Int)] = []
        var i = 0
        while i < flat.count {
            guard flat[i] == "<" else { i += 1; continue }
            if i + 3 < flat.count, flat[i + 1] == "!", flat[i + 2] == "-", flat[i + 3] == "-" {
                var j = i + 4
                while j + 2 < flat.count && !(flat[j] == "-" && flat[j + 1] == "-" && flat[j + 2] == ">") { j += 1 }
                i = j + 3
                continue
            }
            var j = i + 1
            let closing = j < flat.count && flat[j] == "/"
            if closing { j += 1 }
            var name = ""
            while j < flat.count, flat[j].isLetter || flat[j].isNumber || flat[j] == "-" || flat[j] == ":" || flat[j] == "_" {
                name.append(flat[j])
                j += 1
            }
            if name.isEmpty { i += 1; continue }
            var quoteChar: Character?
            while j < flat.count {
                let ch = flat[j]
                if let q = quoteChar {
                    if ch == q { quoteChar = nil }
                } else if ch == "\"" || ch == "'" {
                    quoteChar = ch
                } else if ch == ">" {
                    break
                }
                j += 1
            }
            guard j < flat.count else { break }
            let selfClosing = j > 0 && flat[j - 1] == "/"
            let lowered = name.lowercased()
            if closing {
                if let index = stack.lastIndex(where: { $0.name == lowered }) {
                    let open = stack[index]
                    stack.removeSubrange(index...)
                    pairs.append((open: open, closeStart: i, closeEnd: j + 1))
                }
            } else if !selfClosing && !voidTags.contains(lowered) {
                stack.append(OpenTag(name: lowered, start: i, end: j + 1))
            }
            i = j + 1
        }
        let containing = pairs
            .filter { $0.open.start <= caret && caret < $0.closeEnd }
            .sorted { ($0.closeEnd - $0.open.start) < ($1.closeEnd - $1.open.start) }
        guard containing.count >= count else { return nil }
        let pair = containing[count - 1]
        if inner {
            return VimObjectRange(start: position(pair.open.end), end: position(pair.closeStart), linewise: false)
        }
        return VimObjectRange(start: position(pair.open.start), end: position(pair.closeEnd), linewise: false)
    }
}
