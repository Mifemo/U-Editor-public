import Foundation

extension VimEngine {
    // MARK: Regions

    func charRegion(_ rawStart: VimPosition, _ rawEnd: VimPosition) -> VimRegion {
        let start = clampedPosition(rawStart)
        var end = clampedPosition(rawEnd)
        if end < start { end = start }
        return VimRegion(kind: .charwise, start: start, end: end)
    }

    func lineRegion(_ first: Int, _ last: Int) -> VimRegion {
        let top = max(0, min(first, buffer.lineCount - 1))
        let bottom = max(top, min(last, buffer.lineCount - 1))
        return VimRegion(kind: .linewise, start: VimPosition(top, 0), end: VimPosition(bottom, 0))
    }

    func regionFor(op: VimOperator, target: VimTarget, count: Int?) -> VimRegion? {
        switch target {
        case .line:
            let n = max(1, count ?? 1)
            if (op == .indentRight || op == .indentLeft) && cursor.line + n - 1 >= buffer.lineCount {
                return nil
            }
            return lineRegion(cursor.line, cursor.line + n - 1)
        case .object(let kind, let tc):
            guard let r = buffer.textObject(kind: kind, target: tc, at: cursor, count: max(1, count ?? 1)) else { return nil }
            if r.linewise { return lineRegion(r.start.line, r.end.line) }
            return charRegion(r.start, r.end)
        case .motion(let m):
            if op == .change, m.name == "w" || m.name == "W", let region = changeWordRegion(big: m.name == "W", count: count) {
                return region
            }
            guard let result = evalMotion(m, count: count, from: cursor, operatorPending: true) else { return nil }
            return regionFromMotion(result)
        }
    }

    /// `cw` changes up to the end of the word (not the blanks after it).
    private func changeWordRegion(big: Bool, count: Int?) -> VimRegion? {
        let chars = buffer.line(at: cursor.line)
        guard cursor.column < chars.count, !VimChars.isBlank(chars[cursor.column]) else { return nil }
        var pos = cursor
        for i in 0..<max(1, count ?? 1) {
            if i > 0 { pos = buffer.wordForward(from: pos, big: big) }
            let line = buffer.line(at: pos.line)
            guard pos.column < line.count else { break }
            let cls = VimChars.charClass(line[pos.column], big: big)
            while pos.column + 1 < line.count && VimChars.charClass(line[pos.column + 1], big: big) == cls { pos.column += 1 }
        }
        return charRegion(cursor, VimPosition(pos.line, pos.column + 1))
    }

    func regionFromMotion(_ result: VimMotionResult) -> VimRegion {
        var s = cursor
        var e = result.position
        if e < s { swap(&s, &e) }
        switch result.inclusion {
        case .linewise:
            return lineRegion(s.line, e.line)
        case .inclusive:
            return charRegion(s, VimPosition(e.line, e.column + 1))
        case .exclusive:
            if e.column == 0 && e.line > s.line {
                let endLine = e.line - 1
                if s.column <= buffer.firstNonBlank(line: s.line) {
                    return lineRegion(s.line, endLine)
                }
                return charRegion(s, VimPosition(endLine, buffer.lineLength(at: endLine)))
            }
            return charRegion(s, e)
        }
    }

    // MARK: Operators

    func runOperator(_ cmd: VimCommand, op: VimOperator, target: VimTarget, count2: Int?, surround: String?) {
        let count: Int? = (cmd.count == nil && count2 == nil) ? nil : (cmd.count ?? 1) * (count2 ?? 1)
        if case .motion(let m) = target, m.name == "/" || m.name == "?", m.text == nil {
            beginSearchInput(forward: m.name == "/", pending: cmd)
            return
        }
        guard let region = regionFor(op: op, target: target, count: count) else {
            commandFailed = true
            return
        }
        if op == .surround {
            guard let spec = surround else { return }
            markRepeatable(cmd)
            surroundRegion(region, spec: spec)
            return
        }
        applyOperator(op, region: region, cmd: cmd)
    }

    func applyOperator(_ op: VimOperator, region: VimRegion, cmd: VimCommand, levels: Int = 1, visual: VimVisualExtent? = nil) {
        switch op {
        case .yank:
            let value = registerValue(of: region)
            store(value, register: cmd.register, as: .yank)
            switch region.kind {
            case .charwise: cursor = region.start
            case .linewise: cursor = VimPosition(region.start.line, 0)
            case .blockwise: cursor = VimPosition(region.start.line, region.left)
            }
            desiredColumn = cursor.column
            let lines = region.kind == .linewise ? region.end.line - region.start.line + 1 : value.text.split(separator: "\n", omittingEmptySubsequences: false).count
            if lines > 2 { say("\(lines) lines yanked") }
        case .delete:
            markRepeatable(cmd, visual: visual)
            deleteRegion(region, register: cmd.register)
        case .change:
            markRepeatable(cmd, entersInsert: true, visual: visual)
            changeRegion(region, register: cmd.register)
        case .indentRight, .indentLeft:
            markRepeatable(cmd, visual: visual)
            shiftLines(from: region.start.line, to: region.end.line, by: (op == .indentRight ? 1 : -1) * max(1, levels))
            cursor = VimPosition(region.start.line, region.kind == .blockwise ? region.left : buffer.firstNonBlank(line: region.start.line))
            desiredColumn = cursor.column
        case .reindent:
            markRepeatable(cmd, visual: visual)
            reindentLines(from: region.start.line, to: region.end.line)
            cursor = VimPosition(region.start.line, buffer.firstNonBlank(line: region.start.line))
            desiredColumn = cursor.column
        case .toggleCase, .lowercase, .uppercase:
            markRepeatable(cmd, visual: visual)
            transformCase(region, op: op)
            switch region.kind {
            case .charwise: cursor = region.start
            case .linewise: cursor = VimPosition(region.start.line, 0)
            case .blockwise: cursor = VimPosition(region.start.line, region.left)
            }
            desiredColumn = cursor.column
        case .surround:
            break
        }
    }

    func markRepeatable(_ cmd: VimCommand, entersInsert: Bool = false, visual: VimVisualExtent? = nil) {
        guard !isReplaying else { return }
        let change = VimChange(register: cmd.register, count: cmd.count, keys: cmd.keys, visual: visual)
        if entersInsert { changeRecord = change } else { lastChange = change }
    }

    // MARK: Delete and change

    func deleteRegion(_ region: VimRegion, register: Character?) {
        let value = registerValue(of: region)
        if region.kind != .charwise || !value.text.isEmpty {
            let small = region.kind == .charwise && !value.text.contains("\n")
            store(value, register: register, as: small ? .deleteSmall : .deleteLarge)
        }
        switch region.kind {
        case .charwise:
            replaceText(from: region.start, to: region.end, with: "")
            cursor = clampedPosition(region.start)
        case .linewise:
            deleteLines(region.start.line, region.end.line)
            desiredColumn = cursor.column
        case .blockwise:
            var l = region.end.line
            while l >= region.start.line {
                let len = buffer.lineLength(at: l)
                let from = min(region.left, len)
                let to = region.toEnd ? len : min(region.right, len)
                if from < to { replaceText(from: VimPosition(l, from), to: VimPosition(l, to), with: "") }
                l -= 1
            }
            cursor = VimPosition(region.start.line, region.left)
            desiredColumn = cursor.column
        }
    }

    func deleteLines(_ first: Int, _ last: Int) {
        let total = buffer.lineCount
        if first <= 0 && last >= total - 1 {
            replaceText(from: VimPosition(0, 0), to: VimPosition(total - 1, buffer.lineLength(at: total - 1)), with: "")
            cursor = VimPosition(0, 0)
        } else if last < total - 1 {
            replaceText(from: VimPosition(first, 0), to: VimPosition(last + 1, 0), with: "")
            cursor = VimPosition(first, buffer.firstNonBlank(line: first))
        } else {
            replaceText(from: VimPosition(first - 1, buffer.lineLength(at: first - 1)),
                        to: VimPosition(last, buffer.lineLength(at: last)), with: "")
            cursor = VimPosition(first - 1, buffer.firstNonBlank(line: first - 1))
        }
    }

    func changeRegion(_ region: VimRegion, register: Character?) {
        switch region.kind {
        case .linewise:
            store(registerValue(of: region), register: register, as: .deleteLarge)
            let indent = options.autoIndent ? buffer.indentation(of: region.start.line) : ""
            replaceText(from: VimPosition(region.start.line, 0),
                        to: VimPosition(region.end.line, buffer.lineLength(at: region.end.line)), with: indent)
            cursor = VimPosition(region.start.line, indent.count)
            beginInsert()
        case .charwise:
            deleteRegion(region, register: register)
            cursor = region.start
            beginInsert()
        case .blockwise:
            deleteRegion(region, register: register)
            cursor = VimPosition(region.start.line, region.left)
            let block = VimBlockInsert(firstLine: region.start.line, lastLine: region.end.line,
                                       column: region.left, returnColumn: region.left, append: false, toEnd: false)
            beginInsert(block: block)
        }
    }

    // MARK: Indentation

    func indentWidth(_ text: String) -> Int {
        var width = 0
        let tab = max(1, options.tabStop)
        for ch in text {
            if ch == "\t" { width += tab - width % tab } else if ch == " " { width += 1 } else { break }
        }
        return width
    }

    func indentString(width: Int) -> String {
        if options.expandTab || options.tabStop < 1 { return String(repeating: " ", count: max(0, width)) }
        let tab = options.tabStop
        return String(repeating: "\t", count: max(0, width) / tab) + String(repeating: " ", count: max(0, width) % tab)
    }

    func setIndent(line: Int, width: Int) {
        let chars = buffer.line(at: line)
        var i = 0
        while i < chars.count && VimChars.isBlank(chars[i]) { i += 1 }
        let new = indentString(width: width)
        if String(chars[0..<i]) != new {
            replaceText(from: VimPosition(line, 0), to: VimPosition(line, i), with: new)
        }
    }

    func shiftLines(from first: Int, to last: Int, by levels: Int) {
        let step = max(1, options.shiftWidth > 0 ? options.shiftWidth : options.tabStop)
        for l in first...max(first, last) where l < buffer.lineCount {
            if buffer.lineLength(at: l) == 0 { continue }
            let current = indentWidth(String(buffer.line(at: l)))
            setIndent(line: l, width: max(0, current + levels * step))
        }
    }

    /// `=`: each line gets the indentation of the line before it, one level deeper after an opening bracket (or a
    /// colon) and one level less when it starts with a closing bracket.
    func reindentLines(from first: Int, to last: Int) {
        let step = max(1, options.shiftWidth > 0 ? options.shiftWidth : options.tabStop)
        var previous = first - 1
        while previous >= 0 && buffer.isBlankLine(previous) { previous -= 1 }
        var previousWidth = previous >= 0 ? indentWidth(String(buffer.line(at: previous))) : 0
        var previousText = previous >= 0 ? String(buffer.line(at: previous)).trimmingCharacters(in: .whitespaces) : ""
        for l in first...max(first, last) where l < buffer.lineCount {
            if buffer.isBlankLine(l) {
                if buffer.lineLength(at: l) > 0 { replaceText(from: VimPosition(l, 0), to: VimPosition(l, buffer.lineLength(at: l)), with: "") }
                continue
            }
            let text = String(buffer.line(at: l)).trimmingCharacters(in: .whitespaces)
            var width = previousWidth
            if let lastChar = previousText.last, "{([:".contains(lastChar) { width += step }
            if let firstChar = text.first, "})]".contains(firstChar) { width -= step }
            width = max(0, width)
            setIndent(line: l, width: width)
            previousWidth = width
            previousText = text
        }
    }

    // MARK: Case

    func segments(of region: VimRegion) -> [(line: Int, from: Int, to: Int)] {
        var result: [(line: Int, from: Int, to: Int)] = []
        guard region.end.line >= region.start.line else { return result }
        let lastLine = min(region.end.line, buffer.lineCount - 1)
        guard region.start.line <= lastLine else { return result }
        for l in region.start.line...lastLine {
            let len = buffer.lineLength(at: l)
            var from = 0
            var to = len
            switch region.kind {
            case .charwise:
                if l == region.start.line { from = region.start.column }
                if l == region.end.line { to = min(region.end.column, len) }
            case .linewise:
                break
            case .blockwise:
                from = min(region.left, len)
                to = region.toEnd ? len : min(region.right, len)
            }
            if from < to { result.append((line: l, from: from, to: to)) }
        }
        return result
    }

    private func mappedCase(_ ch: Character, _ op: VimOperator) -> String {
        let s = String(ch)
        switch op {
        case .uppercase: return s.uppercased()
        case .lowercase: return s.lowercased()
        default:
            let upper = s.uppercased()
            return upper == s ? s.lowercased() : upper
        }
    }

    func transformCase(_ region: VimRegion, op: VimOperator) {
        for seg in segments(of: region).reversed() {
            let chars = buffer.line(at: seg.line)
            let original = String(chars[seg.from..<seg.to])
            var replaced = ""
            for ch in chars[seg.from..<seg.to] { replaced += mappedCase(ch, op) }
            if replaced != original {
                replaceText(from: VimPosition(seg.line, seg.from), to: VimPosition(seg.line, seg.to), with: replaced)
            }
        }
    }

    // MARK: Paste

    func paste(register: Character?, before: Bool, count: Int, cursorAfter: Bool) {
        guard let value = readRegister(register) else {
            let name = register ?? "\""
            fail("E353: Nothing in register \(name)")
            return
        }
        pasteValue(value, before: before, count: count, cursorAfter: cursorAfter)
    }

    func pasteValue(_ value: VimRegisterValue, before: Bool, count: Int, cursorAfter: Bool) {
        let n = max(1, count)
        switch value.kind {
        case .charwise:
            let text = String(repeating: value.text, count: n)
            guard !text.isEmpty else { return }
            var at = cursor
            let len = buffer.lineLength(at: cursor.line)
            if !before && len > 0 { at.column = min(cursor.column + 1, len) }
            replaceText(from: at, to: at, with: text)
            let end = endPosition(after: at, inserting: text)
            if text.contains("\n") {
                cursor = cursorAfter ? end : at
            } else {
                cursor = cursorAfter ? end : VimPosition(end.line, max(0, end.column - 1))
            }
        case .linewise:
            let lines = Array(repeating: value.text, count: n).joined(separator: "\n")
            let pasted = lines.reduce(1) { $1 == "\n" ? $0 + 1 : $0 }
            let l = cursor.line
            if before {
                insertText(lines + "\n", at: VimPosition(l, 0))
                cursor = cursorAfter ? VimPosition(l + pasted, 0) : VimPosition(l, buffer.firstNonBlank(line: l))
            } else {
                insertText("\n" + lines, at: VimPosition(l, buffer.lineLength(at: l)))
                cursor = cursorAfter ? VimPosition(l + pasted + 1, 0) : VimPosition(l + 1, buffer.firstNonBlank(line: l + 1))
            }
        case .blockwise:
            let rows = value.text.split(separator: "\n", omittingEmptySubsequences: false).map { String($0) }
            let width = rows.map { $0.count }.max() ?? 0
            let startLine = cursor.line
            let len = buffer.lineLength(at: startLine)
            let column = before || len == 0 ? cursor.column : min(cursor.column + 1, len)
            for (i, row) in rows.enumerated() {
                let line = startLine + i
                while line >= buffer.lineCount {
                    let lastIndex = buffer.lineCount - 1
                    insertText("\n", at: VimPosition(lastIndex, buffer.lineLength(at: lastIndex)))
                }
                let current = buffer.lineLength(at: line)
                if current < column {
                    insertText(String(repeating: " ", count: column - current), at: VimPosition(line, current))
                }
                let hasRest = buffer.lineLength(at: line) > column
                let padded = hasRest ? row + String(repeating: " ", count: width - row.count) : row
                insertText(String(repeating: padded, count: n), at: VimPosition(line, column))
            }
            cursor = VimPosition(startLine, column)
        }
    }

    // MARK: Join

    func joinLines(from first: Int, count: Int, spaces: Bool) {
        let lastLine = min(first + max(2, count) - 1, buffer.lineCount - 1)
        guard lastLine > first else {
            fail("E315: Nothing to join")
            return
        }
        var text = String(buffer.line(at: first))
        var joinColumn = 0
        for l in (first + 1)...lastLine {
            var next = buffer.line(at: l)
            if spaces {
                while let c = next.first, VimChars.isBlank(c) { next.removeFirst() }
            }
            let nextText = String(next)
            var separator = ""
            if spaces, !nextText.isEmpty, let lastChar = text.last, !VimChars.isBlank(lastChar), nextText.first != ")" {
                separator = " "
            }
            joinColumn = text.count
            text += separator + nextText
        }
        replaceText(from: VimPosition(first, 0), to: VimPosition(lastLine, buffer.lineLength(at: lastLine)), with: text)
        cursor = VimPosition(first, joinColumn)
    }

    // MARK: Numbers

    func incrementNumber(by delta: Int) {
        let line = cursor.line
        let chars = buffer.line(at: line)
        func isDigit(_ c: Character) -> Bool { c.isASCII && c.isNumber }
        var i = cursor.column
        if i < chars.count, isDigit(chars[i]) {
            while i > 0 && isDigit(chars[i - 1]) { i -= 1 }
        } else {
            while i < chars.count && !isDigit(chars[i]) { i += 1 }
        }
        guard i < chars.count else { return }
        var j = i
        while j < chars.count && isDigit(chars[j]) { j += 1 }
        var start = i
        if start > 0, chars[start - 1] == "-" { start -= 1 }
        guard let value = Int(String(chars[start..<j])) else { return }
        let (sum, overflow) = value.addingReportingOverflow(delta)
        guard !overflow else { return }
        let text = String(sum)
        replaceText(from: VimPosition(line, start), to: VimPosition(line, j), with: text)
        cursor = VimPosition(line, start + text.count - 1)
    }
}
