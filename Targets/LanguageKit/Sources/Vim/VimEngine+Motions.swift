import Foundation

enum VimInclusion { case exclusive, inclusive, linewise }

struct VimMotionResult {
    var position: VimPosition
    var inclusion: VimInclusion
    /// The column to remember for j / k (nil: keep the old one).
    var newDesired: Int?
    var isJump = false
}

extension VimEngine {
    /// Where a motion goes from `p`. Nil when it fails (no match, no mark, already at the end ...).
    func evalMotion(_ m: VimMotion, count: Int?, from p: VimPosition, operatorPending: Bool) -> VimMotionResult? {
        let n = max(1, count ?? 1)
        let last = buffer.lineCount - 1
        let length = buffer.lineLength(at: p.line)
        func result(_ pos: VimPosition, _ inclusion: VimInclusion, desired: Int? = nil, jump: Bool = false) -> VimMotionResult {
            VimMotionResult(position: pos, inclusion: inclusion, newDesired: desired, isJump: jump)
        }
        func columnForDesired(line: Int) -> Int {
            let len = buffer.lineLength(at: line)
            let limit = (operatorPending || mode.isInsertLike) ? len : max(0, len - 1)
            return max(0, min(desiredColumn, limit))
        }
        func firstNonBlankPosition(_ line: Int) -> VimPosition {
            VimPosition(line, buffer.firstNonBlank(line: line))
        }

        switch m.name {
        case "h", "<Left>":
            if p.column == 0 { return nil }
            let col = max(0, p.column - n)
            return result(VimPosition(p.line, col), .exclusive, desired: col)
        case "l", "<Right>":
            let limit = operatorPending ? length : max(0, length - 1)
            let col = min(p.column + n, limit)
            return result(VimPosition(p.line, col), .exclusive, desired: col)
        case "<BS>":
            var pos = p
            for _ in 0..<n {
                if pos.column > 0 {
                    pos.column -= 1
                } else if pos.line > 0 {
                    pos.line -= 1
                    pos.column = max(0, buffer.lineLength(at: pos.line) - (operatorPending ? 0 : 1))
                }
            }
            return result(pos, .exclusive, desired: pos.column)
        case " ":
            var pos = p
            for _ in 0..<n {
                let len = buffer.lineLength(at: pos.line)
                if pos.column + 1 < len {
                    pos.column += 1
                } else if pos.line < last {
                    pos.line += 1
                    pos.column = 0
                } else if operatorPending {
                    pos.column = len
                }
            }
            return result(pos, .exclusive, desired: pos.column)
        case "j", "<Down>", "gj":
            guard p.line < last else { return nil }
            let line = min(p.line + n, last)
            return result(VimPosition(line, columnForDesired(line: line)), .linewise)
        case "k", "<Up>", "gk":
            guard p.line > 0 else { return nil }
            let line = max(p.line - n, 0)
            return result(VimPosition(line, columnForDesired(line: line)), .linewise)
        case "+", "<CR>":
            guard p.line < last else { return nil }
            let line = min(p.line + n, last)
            let pos = firstNonBlankPosition(line)
            return result(pos, .linewise, desired: pos.column)
        case "-":
            guard p.line > 0 else { return nil }
            let line = max(p.line - n, 0)
            let pos = firstNonBlankPosition(line)
            return result(pos, .linewise, desired: pos.column)
        case "_":
            let line = min(p.line + n - 1, last)
            let pos = firstNonBlankPosition(line)
            return result(pos, .linewise, desired: pos.column)
        case "0", "<Home>", "g0":
            return result(VimPosition(p.line, 0), .exclusive, desired: 0)
        case "^", "g^":
            let pos = firstNonBlankPosition(p.line)
            return result(pos, .exclusive, desired: pos.column)
        case "$", "<End>", "g$":
            let line = min(p.line + n - 1, last)
            let len = buffer.lineLength(at: line)
            return result(VimPosition(line, max(0, len - 1)), .inclusive, desired: Int.max)
        case "g_":
            let line = min(p.line + n - 1, last)
            let chars = buffer.line(at: line)
            var col = chars.count - 1
            while col > 0 && VimChars.isBlank(chars[col]) { col -= 1 }
            return result(VimPosition(line, max(0, col)), .inclusive, desired: max(0, col))
        case "|":
            let col = min(n - 1, max(0, length - 1))
            return result(VimPosition(p.line, col), .exclusive, desired: col)
        case "w", "W":
            let big = m.name == "W"
            var pos = p
            for i in 0..<n {
                var next = buffer.wordForward(from: pos, big: big)
                if operatorPending, i == n - 1, next.line > pos.line, buffer.lineLength(at: pos.line) > 0 {
                    next = VimPosition(pos.line, buffer.lineLength(at: pos.line))
                }
                pos = next
            }
            let effective = operatorPending ? pos : VimPosition(pos.line, min(pos.column, max(0, buffer.lineLength(at: pos.line) - 1)))
            if effective == p { return nil }
            return result(pos, .exclusive, desired: pos.column)
        case "b", "B":
            var pos = p
            for _ in 0..<n { pos = buffer.wordBackward(from: pos, big: m.name == "B") }
            if pos == p { return nil }
            return result(pos, .exclusive, desired: pos.column)
        case "e", "E":
            var pos = p
            for _ in 0..<n { pos = buffer.wordEnd(from: pos, big: m.name == "E") }
            return result(pos, .inclusive, desired: pos.column)
        case "ge", "gE":
            var pos = p
            for _ in 0..<n { pos = buffer.wordEndBackward(from: pos, big: m.name == "gE") }
            return result(pos, .inclusive, desired: pos.column)
        case "gg":
            let line = count != nil ? min(n - 1, last) : 0
            let pos = firstNonBlankPosition(line)
            return result(pos, .linewise, desired: pos.column, jump: true)
        case "G":
            let line = count != nil ? min(n - 1, last) : last
            let pos = firstNonBlankPosition(line)
            return result(pos, .linewise, desired: pos.column, jump: true)
        case "f", "t", "F", "T":
            guard let c = m.char else { return nil }
            let find = VimFind(char: c, forward: m.name == "f" || m.name == "t", till: m.name == "t" || m.name == "T")
            lastFind = find
            guard let col = findInLine(from: p, find: find, count: n, repeating: false) else { return nil }
            return result(VimPosition(p.line, col), find.forward ? .inclusive : .exclusive, desired: col)
        case ";", ",":
            guard var find = lastFind else { return nil }
            if m.name == "," { find.forward.toggle() }
            guard let col = findInLine(from: p, find: find, count: n, repeating: true) else { return nil }
            return result(VimPosition(p.line, col), find.forward ? .inclusive : .exclusive, desired: col)
        case "%":
            if count != nil {
                let line = min(last, max(0, (n * buffer.lineCount + 99) / 100 - 1))
                let pos = firstNonBlankPosition(line)
                return result(pos, .linewise, desired: pos.column, jump: true)
            }
            guard let pos = buffer.matchingBracket(from: p) else { return nil }
            return result(pos, .inclusive, desired: pos.column, jump: true)
        case "}":
            var pos = p
            for _ in 0..<n { pos = buffer.paragraphForward(from: pos) }
            return result(pos, .exclusive, desired: pos.column, jump: true)
        case "{":
            var pos = p
            for _ in 0..<n { pos = buffer.paragraphBackward(from: pos) }
            return result(pos, .exclusive, desired: pos.column, jump: true)
        case "(", ")":
            return nil
        case "H", "M", "L":
            let top = max(0, min(topLine, last))
            let bottom = min(last, top + max(1, visibleLines) - 1)
            let line: Int
            switch m.name {
            case "H": line = min(top + n - 1, bottom)
            case "M": line = top + (bottom - top) / 2
            default: line = max(bottom - (n - 1), top)
            }
            let pos = firstNonBlankPosition(line)
            return result(pos, .linewise, desired: pos.column, jump: true)
        case "'", "`":
            guard let c = m.char, let mark = markPosition(c) else {
                fail("E20: Mark not set")
                return nil
            }
            let pos = clampedPosition(mark)
            if m.name == "'" {
                let target = firstNonBlankPosition(pos.line)
                return result(target, .linewise, desired: target.column, jump: true)
            }
            return result(pos, .exclusive, desired: pos.column, jump: true)
        case "n", "N":
            guard let pattern = searchPattern else {
                fail("E35: No previous regular expression")
                return nil
            }
            let forward = m.name == "n" ? lastSearchForward : !lastSearchForward
            guard let pos = searchMatch(pattern: pattern, from: p, forward: forward, count: n) else { return nil }
            return result(pos, .exclusive, desired: pos.column, jump: true)
        case "*", "#":
            guard let (word, start) = wordUnderCursor(p) else {
                fail("E348: No string under cursor")
                return nil
            }
            let escaped = VimEngine.escapePattern(word)
            let pattern = VimChars.isWordCharacter(word.first ?? " ") ? "\\<" + escaped + "\\>" : escaped
            let forward = m.name == "*"
            searchPattern = pattern
            lastSearchForward = forward
            highlightSearch = options.hlsearch || highlightSearch
            registers["/"] = VimRegisterValue(text: pattern, kind: .charwise)
            let origin = forward ? p : VimPosition(p.line, start)
            guard let pos = searchMatch(pattern: pattern, from: origin, forward: forward, count: n) else { return nil }
            return result(pos, .exclusive, desired: pos.column, jump: true)
        case "/", "?":
            guard let text = m.text else { return nil }
            let forward = m.name == "/"
            var pattern = text
            if pattern.isEmpty {
                guard let previous = searchPattern else {
                    fail("E35: No previous regular expression")
                    return nil
                }
                pattern = previous
            }
            searchPattern = pattern
            lastSearchForward = forward
            highlightSearch = options.hlsearch || highlightSearch
            registers["/"] = VimRegisterValue(text: pattern, kind: .charwise)
            guard let pos = searchMatch(pattern: pattern, from: p, forward: forward, count: n) else { return nil }
            return result(pos, .exclusive, desired: pos.column, jump: true)
        default:
            return nil
        }
    }

    func findInLine(from p: VimPosition, find: VimFind, count: Int, repeating: Bool) -> Int? {
        let chars = buffer.line(at: p.line)
        var remaining = max(1, count)
        if find.forward {
            var i = p.column + 1
            if find.till, repeating, i < chars.count, chars[i] == find.char { i += 1 }
            while i < chars.count {
                if chars[i] == find.char {
                    remaining -= 1
                    if remaining == 0 { return find.till ? i - 1 : i }
                }
                i += 1
            }
            return nil
        }
        var i = min(p.column, chars.count) - 1
        if find.till, repeating, i >= 0, chars[i] == find.char { i -= 1 }
        while i >= 0 {
            if chars[i] == find.char {
                remaining -= 1
                if remaining == 0 { return find.till ? i + 1 : i }
            }
            i -= 1
        }
        return nil
    }

    func markPosition(_ c: Character) -> VimPosition? {
        switch c {
        case "'", "`": return marks["'"] ?? VimPosition(0, 0)
        default: return marks[c]
        }
    }

    /// The word (or the run of punctuation) at or after the caret on its line, and where it starts.
    func wordUnderCursor(_ p: VimPosition) -> (String, Int)? {
        let chars = buffer.line(at: p.line)
        var i = min(p.column, max(0, chars.count - 1))
        guard !chars.isEmpty else { return nil }
        while i < chars.count && VimChars.isBlank(chars[i]) { i += 1 }
        guard i < chars.count else { return nil }
        let cls = VimChars.charClass(chars[i], big: false)
        var s = i
        while s > 0 && VimChars.charClass(chars[s - 1], big: false) == cls { s -= 1 }
        var e = i
        while e < chars.count && VimChars.charClass(chars[e], big: false) == cls { e += 1 }
        return (String(chars[s..<e]), s)
    }

    static func escapePattern(_ text: String) -> String {
        var out = ""
        for ch in text {
            if "\\/.*[]^$~".contains(ch) { out.append("\\") }
            out.append(ch)
        }
        return out
    }

    // MARK: Search

    func regex(for pattern: String) -> NSRegularExpression? {
        let key = pattern + (options.ignoreCase ? "\u{1}i" : "\u{1}c") + (options.smartCase ? "s" : "")
        if let cached = regexCache[key] { return cached }
        guard let compiled = VimRegex.compile(pattern, ignoreCase: options.ignoreCase, smartCase: options.smartCase) else {
            return nil
        }
        if regexCache.count > 50 { regexCache.removeAll() }
        regexCache[key] = compiled
        return compiled
    }

    func searchMatch(pattern: String, from p: VimPosition, forward: Bool, count: Int) -> VimPosition? {
        guard let re = regex(for: pattern) else {
            fail("E486: Invalid pattern: \(pattern)")
            return nil
        }
        var pos = p
        for _ in 0..<max(1, count) {
            guard let next = findNext(re, from: pos, forward: forward) else {
                fail("E486: Pattern not found: \(pattern)")
                return nil
            }
            pos = next
        }
        return pos
    }

    private func findNext(_ re: NSRegularExpression, from p: VimPosition, forward: Bool) -> VimPosition? {
        let total = buffer.lineCount
        if forward {
            for step in 0...total {
                if step > 0 && p.line + step >= total && !options.wrapScan { return nil }
                let l = (p.line + step) % total
                let matches = VimRegex.matches(in: buffer.line(at: l), regex: re)
                if step == 0 {
                    if let m = matches.first(where: { $0.start > p.column }) { return VimPosition(l, m.start) }
                } else if step == total {
                    if let m = matches.first(where: { $0.start <= p.column }) { return VimPosition(l, m.start) }
                } else if let m = matches.first {
                    return VimPosition(l, m.start)
                }
            }
            return nil
        }
        for step in 0...total {
            if step > 0 && p.line - step < 0 && !options.wrapScan { return nil }
            let l = ((p.line - step) % total + total) % total
            let matches = VimRegex.matches(in: buffer.line(at: l), regex: re)
            if step == 0 {
                if let m = matches.last(where: { $0.start < p.column }) { return VimPosition(l, m.start) }
            } else if step == total {
                if let m = matches.last(where: { $0.start >= p.column }) { return VimPosition(l, m.start) }
            } else if let m = matches.last {
                return VimPosition(l, m.start)
            }
        }
        return nil
    }

    /// All lines that match a pattern (for `:g`).
    func matchingLines(pattern: String, in range: ClosedRange<Int>, inverted: Bool) -> [Int]? {
        guard let re = regex(for: pattern) else {
            fail("E486: Invalid pattern: \(pattern)")
            return nil
        }
        var lines: [Int] = []
        for l in range where l < buffer.lineCount {
            let hit = !VimRegex.matches(in: buffer.line(at: l), regex: re).isEmpty
            if hit != inverted { lines.append(l) }
        }
        return lines
    }
}
