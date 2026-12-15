import Foundation

/// vim-surround style `ys`, `cs`, `ds`, `S`, and an easymotion-style jump (`gs`).
extension VimEngine {
    // MARK: Surround

    /// The opening and closing text for a delimiter spec ("(" gives "( " and " )", ")" gives "(" and ")", a tag
    /// "<div class=a>" gives the tag and "</div>").
    static func surroundPair(for spec: String) -> (open: String, close: String)? {
        if spec.count > 2, spec.hasPrefix("<"), spec.hasSuffix(">") {
            let inner = String(spec.dropFirst().dropLast())
            let name = inner.split(separator: " ", maxSplits: 1).first.map { String($0) } ?? inner
            return ("<" + inner + ">", "</" + name + ">")
        }
        guard spec.count == 1, let c = spec.first else { return nil }
        switch c {
        case "(": return ("( ", " )")
        case ")", "b": return ("(", ")")
        case "[": return ("[ ", " ]")
        case "]", "r": return ("[", "]")
        case "{": return ("{ ", " }")
        case "}", "B": return ("{", "}")
        case ">", "a": return ("<", ">")
        default:
            if c.isLetter || c.isNumber { return nil }
            return (String(c), String(c))
        }
    }

    /// Wraps a region (from `ys` or visual `S`) in the delimiter.
    func surroundRegion(_ region: VimRegion, spec: String) {
        guard let pair = VimEngine.surroundPair(for: spec) else { return }
        switch region.kind {
        case .charwise:
            guard region.end > region.start else { return }
            replaceText(from: region.end, to: region.end, with: pair.close)
            replaceText(from: region.start, to: region.start, with: pair.open)
            cursor = region.start
        case .linewise:
            if region.start.line == region.end.line {
                let line = region.start.line
                let start = VimPosition(line, buffer.indentation(of: line).count)
                let end = VimPosition(line, buffer.lineLength(at: line))
                replaceText(from: end, to: end, with: pair.close)
                replaceText(from: start, to: start, with: pair.open)
                cursor = start
            } else {
                let indent = buffer.indentation(of: region.start.line)
                let lastLine = region.end.line
                replaceText(from: VimPosition(lastLine, buffer.lineLength(at: lastLine)),
                            to: VimPosition(lastLine, buffer.lineLength(at: lastLine)),
                            with: "\n" + indent + pair.close.trimmingCharacters(in: .whitespaces))
                replaceText(from: VimPosition(region.start.line, 0), to: VimPosition(region.start.line, 0),
                            with: indent + pair.open.trimmingCharacters(in: .whitespaces) + "\n")
                cursor = VimPosition(region.start.line, indent.count)
            }
        case .blockwise:
            for seg in segments(of: region).reversed() {
                replaceText(from: VimPosition(seg.line, seg.to), to: VimPosition(seg.line, seg.to), with: pair.close)
                replaceText(from: VimPosition(seg.line, seg.from), to: VimPosition(seg.line, seg.from), with: pair.open)
            }
            cursor = VimPosition(region.start.line, region.left)
        }
    }

    /// The delimiters around the caret for `ds` / `cs`: the range of the opening and of the closing one.
    private func surroundingDelimiters(_ ch: Character) -> (open: (VimPosition, VimPosition), close: (VimPosition, VimPosition))? {
        var target = ch
        if ch == "r" { target = "[" }
        if ch == "a" { target = ">" }
        switch target {
        case "\"", "'", "`":
            guard let inner = buffer.textObject(kind: "i", target: target, at: cursor, count: 1), !inner.linewise else { return nil }
            return ((VimPosition(inner.start.line, inner.start.column - 1), inner.start),
                    (inner.end, VimPosition(inner.end.line, inner.end.column + 1)))
        case "t":
            guard let outer = buffer.textObject(kind: "a", target: "t", at: cursor, count: 1),
                  let inner = buffer.textObject(kind: "i", target: "t", at: cursor, count: 1) else { return nil }
            return ((outer.start, inner.start), (inner.end, outer.end))
        default:
            guard let outer = buffer.textObject(kind: "a", target: target, at: cursor, count: 1), !outer.linewise else { return nil }
            let close = VimPosition(outer.end.line, outer.end.column - 1)
            return ((outer.start, VimPosition(outer.start.line, outer.start.column + 1)), (close, outer.end))
        }
    }

    func deleteSurround(_ spec: String) {
        guard let ch = spec.first, let delimiters = surroundingDelimiters(ch) else {
            fail("Surrounding not found")
            return
        }
        replaceText(from: delimiters.close.0, to: delimiters.close.1, with: "")
        replaceText(from: delimiters.open.0, to: delimiters.open.1, with: "")
        cursor = delimiters.open.0
    }

    func changeSurround(old: Character, new spec: String) {
        guard let pair = VimEngine.surroundPair(for: spec), let delimiters = surroundingDelimiters(old) else {
            fail("Surrounding not found")
            return
        }
        replaceText(from: delimiters.close.0, to: delimiters.close.1, with: pair.close)
        replaceText(from: delimiters.open.0, to: delimiters.open.1, with: pair.open)
        cursor = delimiters.open.0
    }

    // MARK: Jump labels

    private static let jumpLetters: [Character] = Array("asdfghjklqwertyuiopzxcvbnmASDFGHJKLQWERTYUIOPZXCVBNM")

    /// `gs` + w, b, e, j, k or f/F + character: labels the candidate positions in view; the next key picks one.
    func startJump(_ spec: String) {
        let top = max(0, min(topLine, buffer.lineCount - 1))
        let bottom = min(buffer.lineCount - 1, top + max(1, visibleLines) - 1)
        var targets: [VimPosition] = []
        func isStart(_ chars: [Character], _ c: Int) -> Bool {
            let cls = VimChars.charClass(chars[c], big: false)
            return cls != 0 && (c == 0 || VimChars.charClass(chars[c - 1], big: false) != cls)
        }
        func isEnd(_ chars: [Character], _ c: Int) -> Bool {
            let cls = VimChars.charClass(chars[c], big: false)
            return cls != 0 && (c + 1 >= chars.count || VimChars.charClass(chars[c + 1], big: false) != cls)
        }
        for l in top...bottom {
            let chars = buffer.line(at: l)
            switch spec {
            case "w", "b":
                for c in chars.indices where isStart(chars, c) { targets.append(VimPosition(l, c)) }
            case "e":
                for c in chars.indices where isEnd(chars, c) { targets.append(VimPosition(l, c)) }
            case "j", "k":
                if !chars.isEmpty { targets.append(VimPosition(l, buffer.firstNonBlank(line: l))) }
            default:
                if spec.count == 2, let target = spec.last {
                    for c in chars.indices where chars[c] == target { targets.append(VimPosition(l, c)) }
                }
            }
        }
        let forward = spec == "w" || spec == "e" || spec == "j" || spec.hasPrefix("f")
        let backward = spec == "b" || spec == "k" || spec.hasPrefix("F")
        targets = targets.filter { position in
            if position == cursor { return false }
            if forward { return position > cursor }
            if backward { return position < cursor }
            return true
        }
        targets.sort { a, b in
            let da = abs(a.line - cursor.line) * 1000 + abs(a.column - cursor.column)
            let db = abs(b.line - cursor.line) * 1000 + abs(b.column - cursor.column)
            return da < db
        }
        let letters = VimEngine.jumpLetters
        jumpLabels = zip(letters, targets).map { VimJumpLabel(label: $0, position: $1) }
        guard !jumpLabels.isEmpty else {
            say("No jump targets")
            return
        }
        returnMode = mode
        mode = .jump
    }

    func processJump(_ key: String) {
        defer {
            mode = returnMode
            jumpLabels = []
        }
        guard key.count == 1, let ch = key.first, let label = jumpLabels.first(where: { $0.label == ch }) else { return }
        pushJump()
        cursor = clampedPosition(label.position)
        desiredColumn = cursor.column
    }
}
