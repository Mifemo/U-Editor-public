import Foundation

private enum VimAddress {
    case none
    case line(Int)
    case error
}

struct VimExRange {
    var first: Int
    var last: Int
    var given: Bool
}

/// Ex commands (`:w`, `:s`, `:g`, `:normal`, `:set`, `:map` ...).
extension VimEngine {
    private static let commandTable: [(full: String, minimum: Int)] = [
        ("write", 1), ("wq", 2), ("wall", 2), ("wqall", 3), ("xit", 1), ("exit", 3), ("quit", 1), ("qall", 2),
        ("quitall", 5), ("update", 2), ("substitute", 1), ("global", 1), ("vglobal", 1), ("normal", 4),
        ("delete", 1), ("yank", 1), ("put", 2), ("join", 1), ("copy", 2), ("t", 1), ("move", 1), ("mark", 2), ("k", 1),
        ("nohlsearch", 3), ("set", 2), ("setlocal", 4), ("setglobal", 4),
        ("map", 3), ("nmap", 2), ("imap", 2), ("vmap", 2), ("xmap", 2),
        ("noremap", 2), ("nnoremap", 2), ("inoremap", 3), ("vnoremap", 2), ("xnoremap", 2),
        ("unmap", 3), ("nunmap", 3), ("iunmap", 2), ("vunmap", 2), ("xunmap", 2),
        ("sort", 3), ("undo", 1), ("redo", 3), ("let", 3),
        ("echo", 2), ("syntax", 2), ("colorscheme", 4), ("filetype", 5), ("source", 2), ("registers", 3),
        ("marks", 5), ("highlight", 2), ("autocmd", 2), ("augroup", 3), ("command", 3), ("function", 2),
        ("call", 3), ("execute", 3), ("runtime", 2), ("scriptencoding", 3), ("packadd", 5), ("if", 2),
        ("endif", 2), ("else", 2), ("endfunction", 6), ("silent", 3), ("noh", 3),
    ]

    /// Runs an ex command line (without the leading colon) and reports its edits and effects.
    @discardableResult
    public func runEx(_ command: String) -> VimOutput {
        out = VimOutput()
        executeEx(command)
        finishCommand()
        let result = out
        out = VimOutput()
        return result
    }

    func executeEx(_ raw: String) {
        var text = raw.trimmingCharacters(in: .whitespaces)
        while text.hasPrefix(":") {
            text.removeFirst()
            text = text.trimmingCharacters(in: .whitespaces)
        }
        guard !text.isEmpty, !text.hasPrefix("\"") else { return }
        if replayDepth == 0 {
            lastExCommand = text
            registers[":"] = VimRegisterValue(text: text, kind: .charwise)
        }
        let chars = Array(text)
        var i = 0
        guard let range = parseExRange(chars, &i) else { return }
        while i < chars.count && VimChars.isBlank(chars[i]) { i += 1 }
        if i >= chars.count {
            if range.given { gotoLine(range.last) }
            return
        }
        // The command name: letters, or one of the symbol commands.
        var nameEnd = i
        if chars[i] == "k" {
            nameEnd = i + 1
        } else if chars[i].isLetter {
            while nameEnd < chars.count && chars[nameEnd].isLetter { nameEnd += 1 }
        } else {
            nameEnd = i + 1
        }
        let typed = String(chars[i..<nameEnd])
        var rest = String(chars[nameEnd...])
        var bang = false
        if rest.hasPrefix("!"), typed != "!" {
            bang = true
            rest.removeFirst()
        }
        let full: String?
        if typed == ">" || typed == "<" || typed == "&" || typed == "~" {
            full = typed
        } else {
            full = VimEngine.resolveCommand(typed)
        }
        guard let commandName = full else {
            fail("E492: Not an editor command: \(text)")
            return
        }
        let args = rest.trimmingCharacters(in: .whitespaces)
        runExCommand(commandName, range: range, bang: bang, args: args, rawRest: rest)
    }

    static func resolveCommand(_ typed: String) -> String? {
        if let exact = commandTable.first(where: { $0.full == typed }) { return exact.full }
        for entry in commandTable where typed.count >= entry.minimum && entry.full.hasPrefix(typed) {
            return entry.full
        }
        return nil
    }

    private func gotoLine(_ line: Int) {
        let target = max(0, min(line, buffer.lineCount - 1))
        pushJump()
        cursor = VimPosition(target, buffer.firstNonBlank(line: target))
    }

    private func runExCommand(_ name: String, range: VimExRange, bang: Bool, args: String, rawRest: String) {
        let first = max(0, range.first)
        let last = max(first, range.last)
        switch name {
        case "write", "update", "wall":
            out.effects.append(.save)
        case "wq", "xit", "exit", "wqall":
            out.effects.append(.saveAndClose)
        case "quit", "qall", "quitall":
            out.effects.append(.close(force: bang))
        case "substitute":
            exSubstitute(range: range, rawArguments: rawRest)
        case "&":
            exSubstitute(range: range, rawArguments: "")
        case "global", "vglobal":
            exGlobal(range: range, rawArguments: rawRest, inverted: bang || name == "vglobal")
        case "normal":
            exNormal(range: range, keys: rawRest.hasPrefix(" ") ? String(rawRest.dropFirst()) : rawRest)
        case "delete":
            let (register, lines) = parseRegisterAndCount(args, first: first, last: last)
            let region = lineRegion(lines.first, lines.last)
            deleteRegion(region, register: register)
        case "yank":
            let (register, lines) = parseRegisterAndCount(args, first: first, last: last)
            store(registerValue(of: lineRegion(lines.first, lines.last)), register: register, as: .yank)
        case "put":
            let register = args.first.flatMap { $0.isLetter || "\"+*-.0123456789".contains($0) ? $0 : nil }
            guard let value = readRegister(register) else {
                let shown = register ?? "\""
                fail("E353: Nothing in register \(shown)")
                return
            }
            let linewise = VimRegisterValue(text: value.text, kind: .linewise)
            if range.last < 0 {
                cursor = VimPosition(0, 0)
                pasteValue(linewise, before: true, count: 1, cursorAfter: false)
            } else {
                cursor = VimPosition(min(last, buffer.lineCount - 1), 0)
                pasteValue(linewise, before: bang, count: 1, cursorAfter: false)
            }
        case "join":
            let count = last > first ? last - first + 1 : 2
            joinLines(from: first, count: count, spaces: !bang)
            cursor = VimPosition(first, 0)
        case ">", "<":
            var levels = 1
            var tail = rawRest
            while tail.hasPrefix(name) {
                levels += 1
                tail.removeFirst()
            }
            shiftLines(from: first, to: last, by: name == ">" ? levels : -levels)
            cursor = VimPosition(last, buffer.firstNonBlank(line: last))
        case "copy", "t":
            exCopy(first: first, last: last, destination: args, move: false)
        case "move":
            exCopy(first: first, last: last, destination: args, move: true)
        case "mark", "k":
            if let c = args.first { marks[c] = VimPosition(last, 0) }
        case "nohlsearch", "noh":
            highlightSearch = false
        case "set", "setlocal", "setglobal":
            exSet(args)
        case "map", "nmap", "imap", "vmap", "xmap", "noremap", "nnoremap", "inoremap", "vnoremap", "xnoremap":
            exMap(name, args)
        case "unmap", "nunmap", "iunmap", "vunmap", "xunmap":
            let modes: String
            switch name {
            case "nunmap": modes = "n"
            case "iunmap": modes = "i"
            case "vunmap", "xunmap": modes = "v"
            default: modes = "nv"
            }
            let lhs = args.split(separator: " ").first.map(String.init) ?? ""
            if !lhs.isEmpty { removeMapping(modes: modes, lhs: lhs) }
        case "sort":
            exSort(range: range, bang: bang, args: args)
        case "undo":
            undo(count: Int(args) ?? 1)
        case "redo":
            redo(count: 1)
        case "let":
            exLet(args)
        default:
            break
        }
    }

    // MARK: Ranges

    func parseExRange(_ chars: [Character], _ i: inout Int) -> VimExRange? {
        func skipSpaces(_ index: inout Int) {
            while index < chars.count && VimChars.isBlank(chars[index]) { index += 1 }
        }
        let last = buffer.lineCount - 1
        skipSpaces(&i)
        if i < chars.count, chars[i] == "%" {
            i += 1
            return VimExRange(first: 0, last: last, given: true)
        }
        var addresses: [Int] = []
        var expectingMore = false
        var currentLine = cursor.line
        while true {
            skipSpaces(&i)
            let address = parseAddress(chars, &i, currentLine: currentLine)
            switch address {
            case .error:
                return nil
            case .line(let value):
                addresses.append(value)
                expectingMore = false
            case .none:
                if expectingMore { addresses.append(currentLine) }
            }
            skipSpaces(&i)
            if i < chars.count, chars[i] == "," || chars[i] == ";" {
                let isSemicolon = chars[i] == ";"
                if addresses.isEmpty { addresses.append(currentLine) }
                if isSemicolon, let lastAddr = addresses.last {
                    currentLine = lastAddr
                }
                i += 1
                expectingMore = true
                continue
            }
            break
        }
        if addresses.isEmpty { return VimExRange(first: cursor.line, last: cursor.line, given: false) }
        var a = addresses.count >= 2 ? addresses[addresses.count - 2] : addresses[0]
        var b = addresses[addresses.count - 1]
        if a > b { swap(&a, &b) }
        return VimExRange(first: max(-1, min(a, last)), last: max(-1, min(b, last)), given: true)
    }

    private func parseAddress(_ chars: [Character], _ i: inout Int, currentLine: Int) -> VimAddress {
        guard i < chars.count else { return .none }
        let c = chars[i]
        var value = 0
        if c.isASCII && c.isNumber {
            var n = 0
            while i < chars.count, chars[i].isASCII, let d = chars[i].wholeNumberValue {
                n = min(n * 10 + d, 10_000_000)
                i += 1
            }
            value = n - 1
        } else if c == "." {
            value = currentLine
            i += 1
        } else if c == "$" {
            value = buffer.lineCount - 1
            i += 1
        } else if c == "'" {
            guard i + 1 < chars.count, let mark = markPosition(chars[i + 1]) else {
                fail("E20: Mark not set")
                return .error
            }
            value = mark.line
            i += 2
        } else if c == "/" || c == "?" {
            var pattern = ""
            var j = i + 1
            while j < chars.count && chars[j] != c {
                if chars[j] == "\\", j + 1 < chars.count, chars[j + 1] == c {
                    pattern.append(c)
                    j += 2
                    continue
                }
                pattern.append(chars[j])
                j += 1
            }
            i = min(j + 1, chars.count)
            guard let compiled = regex(for: pattern) else {
                fail("E486: Invalid pattern: \(pattern)")
                return .error
            }
            let total = buffer.lineCount
            var found: Int?
            for step in 1...total {
                let l = c == "/" ? (currentLine + step) % total : ((currentLine - step) % total + total) % total
                if !VimRegex.matches(in: buffer.line(at: l), regex: compiled).isEmpty {
                    found = l
                    break
                }
            }
            guard let hit = found else {
                fail("E486: Pattern not found: \(pattern)")
                return .error
            }
            value = hit
        } else if c == "+" || c == "-" {
            value = currentLine
        } else {
            return .none
        }
        while i < chars.count, chars[i] == "+" || chars[i] == "-" {
            let sign = chars[i] == "+" ? 1 : -1
            i += 1
            var n = 0
            var digits = false
            while i < chars.count, chars[i].isASCII, let d = chars[i].wholeNumberValue {
                n = min(n * 10 + d, 10_000_000)
                digits = true
                i += 1
            }
            value += sign * (digits ? n : 1)
        }
        return .line(value)
    }

    private func parseRegisterAndCount(_ args: String, first: Int, last: Int) -> (Character?, (first: Int, last: Int)) {
        var text = args
        var register: Character?
        if let c = text.first, c.isLetter || c == "\"" || c == "+" || c == "*" || c == "_" {
            register = c
            text.removeFirst()
        }
        text = text.trimmingCharacters(in: .whitespaces)
        if let count = Int(text), count > 0 {
            return (register, (first: last, last: min(last + count - 1, buffer.lineCount - 1)))
        }
        return (register, (first: first, last: last))
    }

    // MARK: :s

    private func splitDelimited(_ chars: [Character], from start: Int, delimiter: Character) -> (text: String, next: Int) {
        var result = ""
        var j = start
        while j < chars.count {
            let c = chars[j]
            if c == "\\", j + 1 < chars.count {
                if chars[j + 1] == delimiter {
                    result.append(delimiter)
                } else {
                    result.append(c)
                    result.append(chars[j + 1])
                }
                j += 2
                continue
            }
            if c == delimiter { return (result, j + 1) }
            result.append(c)
            j += 1
        }
        return (result, j)
    }

    private func exSubstitute(range: VimExRange, rawArguments: String) {
        let chars = Array(rawArguments.trimmingCharacters(in: .whitespaces))
        var pattern = ""
        var replacement = ""
        var flags = ""
        if let delimiter = chars.first, !(delimiter.isLetter || delimiter.isNumber || delimiter == " " || delimiter == "\\" || delimiter == "\"" || delimiter == "|" || delimiter == "&") {
            let p = splitDelimited(chars, from: 1, delimiter: delimiter)
            let r = splitDelimited(chars, from: p.next, delimiter: delimiter)
            pattern = p.text
            replacement = r.text
            flags = String(chars[min(r.next, chars.count)...]).trimmingCharacters(in: .whitespaces)
            if pattern.isEmpty, let previous = lastSubstitute?.pattern ?? searchPattern { pattern = previous }
        } else {
            // ":s", ":s g", ":&&": repeat the last substitution.
            guard let previous = lastSubstitute else {
                fail("E35: No previous regular expression")
                return
            }
            pattern = previous.pattern
            replacement = previous.replacement
            flags = String(chars).trimmingCharacters(in: .whitespaces)
            if flags.hasPrefix("&") { flags = previous.flags + flags.dropFirst() }
        }
        lastSubstitute = (pattern: pattern, replacement: replacement, flags: flags)
        searchPattern = pattern
        if options.hlsearch { highlightSearch = true }
        let global = flags.contains("g")
        let countOnly = flags.contains("n")
        let quiet = flags.contains("e")
        var ignore: Bool? = nil
        if flags.contains("i") { ignore = true }
        if flags.contains("I") { ignore = false }
        guard let re = VimRegex.compile(pattern, ignoreCase: ignore ?? options.ignoreCase,
                                        smartCase: ignore == nil ? options.smartCase : false) else {
            fail("E486: Invalid pattern: \(pattern)")
            return
        }
        let first = max(0, range.first)
        let last = min(max(first, range.last), buffer.lineCount - 1)
        var substitutions = 0
        var changedLines = 0
        var cursorLine: Int?
        var extraLines = 0
        for l in stride(from: last, through: first, by: -1) {
            let line = buffer.line(at: l)
            var matches = VimRegex.matches(in: line, regex: re)
            if matches.isEmpty { continue }
            if !global { matches = [matches[0]] }
            substitutions += matches.count
            changedLines += 1
            if countOnly { continue }
            var result = ""
            var position = 0
            for m in matches {
                result += String(line[position..<max(position, m.start)])
                result += VimRegex.expand(replacement, match: m)
                position = max(position, m.end)
            }
            result += String(line[min(position, line.count)...])
            replaceText(from: VimPosition(l, 0), to: VimPosition(l, line.count), with: result)
            if cursorLine == nil {
                cursorLine = l
                extraLines = result.filter { $0 == "\n" }.count
            }
        }
        if substitutions == 0 {
            if !quiet { fail("E486: Pattern not found: \(pattern)") }
            return
        }
        if countOnly {
            say("\(substitutions) match\(substitutions == 1 ? "" : "es") on \(changedLines) line\(changedLines == 1 ? "" : "s")")
            return
        }
        if let l = cursorLine {
            let line = min(l + extraLines, buffer.lineCount - 1)
            cursor = VimPosition(line, buffer.firstNonBlank(line: line))
        }
        if substitutions > 2 { say("\(substitutions) substitutions on \(changedLines) line\(changedLines == 1 ? "" : "s")") }
    }

    // MARK: :g and :normal

    private func exGlobal(range: VimExRange, rawArguments: String, inverted: Bool) {
        let chars = Array(rawArguments.trimmingCharacters(in: .whitespaces))
        guard let delimiter = chars.first, !(delimiter.isLetter || delimiter.isNumber || delimiter == " ") else {
            fail("E35: No previous regular expression")
            return
        }
        guard trackedLines.isEmpty else {
            fail("E147: Cannot do :global recursive")
            return
        }
        let parts = splitDelimited(chars, from: 1, delimiter: delimiter)
        var command = String(chars[min(parts.next, chars.count)...]).trimmingCharacters(in: .whitespaces)
        if command.isEmpty { command = "p" }
        let scope = range.given ? max(0, range.first)...max(0, range.last) : 0...(buffer.lineCount - 1)
        var pattern = parts.text
        if pattern.isEmpty, let previous = searchPattern { pattern = previous }
        searchPattern = pattern
        guard let lines = matchingLines(pattern: pattern, in: scope, inverted: inverted) else { return }
        if lines.isEmpty {
            fail("E486: Pattern not found: \(pattern)")
            return
        }
        trackedLines = lines
        replayDepth += 1
        defer {
            replayDepth -= 1
            trackedLines = []
        }
        var index = 0
        while index < trackedLines.count {
            let l = trackedLines[index]
            index += 1
            if l < 0 || l >= buffer.lineCount { continue }
            cursor = VimPosition(l, 0)
            executeEx(command)
        }
    }

    private func exNormal(range: VimExRange, keys: String) {
        let tokens = VimKeys.parse(keys)
        guard !tokens.isEmpty, replayDepth < 30 else { return }
        func run() {
            pending = []
            for token in tokens { process(token) }
            pending = []
            if mode.isInsertLike { process("<Esc>") }
            if mode == .commandLine { cancelCommandLine() }
            if mode.isVisual { exitVisual() }
        }
        replayDepth += 1
        defer { replayDepth -= 1 }
        guard range.given else {
            run()
            return
        }
        for l in max(0, range.first)...max(0, range.last) {
            guard l < buffer.lineCount else { break }
            cursor = VimPosition(l, 0)
            run()
        }
    }

    // MARK: :copy, :move, :sort

    private func exCopy(first: Int, last: Int, destination: String, move: Bool) {
        let chars = Array(destination)
        var i = 0
        guard case .line(let dest) = parseAddress(chars, &i, currentLine: cursor.line) else {
            fail("E14: Invalid address")
            return
        }
        let target = max(-1, min(dest, buffer.lineCount - 1))
        let text = registerValue(of: lineRegion(first, last)).text
        let count = last - first + 1
        if move {
            if target >= first - 1 && target <= last {
                cursor = VimPosition(first, buffer.firstNonBlank(line: first))
                return
            }
            if target > last {
                insertLines(text, after: target)
                deleteLines(first, last)
                cursor = VimPosition(target, buffer.firstNonBlank(line: target))
            } else {
                deleteLines(first, last)
                insertLines(text, after: target)
                let moved = target + count
                cursor = VimPosition(moved, buffer.firstNonBlank(line: moved))
            }
        } else {
            insertLines(text, after: target)
            let moved = target + count
            cursor = VimPosition(moved, buffer.firstNonBlank(line: moved))
        }
    }

    private func insertLines(_ text: String, after line: Int) {
        if line < 0 {
            insertText(text + "\n", at: VimPosition(0, 0))
        } else {
            insertText("\n" + text, at: VimPosition(line, buffer.lineLength(at: line)))
        }
    }

    private func exSort(range: VimExRange, bang: Bool, args: String) {
        let first = range.given ? max(0, range.first) : 0
        let last = range.given ? max(first, range.last) : buffer.lineCount - 1
        let numeric = args.contains("n")
        let ignoreCase = args.contains("i")
        let unique = args.contains("u")
        var lines: [(text: String, index: Int)] = []
        for l in first...last { lines.append((text: String(buffer.line(at: l)), index: l)) }
        func number(_ s: String) -> Int? {
            var digits = ""
            var started = false
            for ch in s {
                if ch.isASCII && ch.isNumber {
                    digits.append(ch)
                    started = true
                } else if started {
                    break
                } else if ch == "-" {
                    digits = "-"
                }
            }
            return Int(digits)
        }
        lines.sort { a, b in
            let order: Int
            if numeric {
                let x = number(a.text) ?? Int.min
                let y = number(b.text) ?? Int.min
                order = x < y ? -1 : (x > y ? 1 : 0)
            } else {
                let x = ignoreCase ? a.text.lowercased() : a.text
                let y = ignoreCase ? b.text.lowercased() : b.text
                order = x < y ? -1 : (x > y ? 1 : 0)
            }
            if order == 0 { return a.index < b.index }
            return bang ? order > 0 : order < 0
        }
        var texts = lines.map { $0.text }
        if unique {
            var result: [String] = []
            for t in texts {
                let same = result.last.map { ignoreCase ? $0.lowercased() == t.lowercased() : $0 == t } ?? false
                if !same { result.append(t) }
            }
            texts = result
        }
        replaceText(from: VimPosition(first, 0), to: VimPosition(last, buffer.lineLength(at: last)), with: texts.joined(separator: "\n"))
        cursor = VimPosition(first, 0)
    }

    // MARK: :set, :map, :let

    private static let optionAliases: [String: String] = [
        "ic": "ignorecase", "ignorecase": "ignorecase", "scs": "smartcase", "smartcase": "smartcase",
        "hls": "hlsearch", "hlsearch": "hlsearch", "is": "incsearch", "incsearch": "incsearch",
        "ws": "wrapscan", "wrapscan": "wrapscan", "et": "expandtab", "expandtab": "expandtab",
        "ai": "autoindent", "autoindent": "autoindent",
        "ts": "tabstop", "tabstop": "tabstop", "sw": "shiftwidth", "shiftwidth": "shiftwidth",
        "sts": "softtabstop", "softtabstop": "softtabstop", "so": "scrolloff", "scrolloff": "scrolloff",
        "tm": "timeoutlen", "timeoutlen": "timeoutlen", "cb": "clipboard", "clipboard": "clipboard",
        "nu": "number", "number": "number", "rnu": "relativenumber", "relativenumber": "relativenumber",
        "cul": "cursorline", "cursorline": "cursorline", "wrap": "wrap", "list": "list",
    ]

    private func exSet(_ args: String) {
        for token in args.split(separator: " ").map(String.init) {
            var name = token
            var value: String?
            if let eq = token.firstIndex(where: { $0 == "=" || $0 == ":" }) {
                name = String(token[token.startIndex..<eq])
                value = String(token[token.index(after: eq)...])
            }
            var toggle = false
            var negate = false
            var query = false
            if name.hasSuffix("!") { toggle = true; name.removeLast() }
            if name.hasSuffix("?") { query = true; name.removeLast() }
            if name.hasSuffix("&") { name.removeLast() }
            if VimEngine.optionAliases[name] == nil {
                if name.hasPrefix("no"), VimEngine.optionAliases[String(name.dropFirst(2))] != nil {
                    negate = true
                    name = String(name.dropFirst(2))
                } else if name.hasPrefix("inv"), VimEngine.optionAliases[String(name.dropFirst(3))] != nil {
                    toggle = true
                    name = String(name.dropFirst(3))
                }
            }
            let canonical = VimEngine.optionAliases[name] ?? name
            applyOption(canonical, value: value, toggle: toggle, negate: negate, query: query)
        }
    }

    private func applyOption(_ name: String, value: String?, toggle: Bool, negate: Bool, query: Bool) {
        func flag(_ current: Bool) -> Bool { toggle ? !current : !negate }
        func integer(_ current: Int) -> Int { value.flatMap { Int($0) } ?? current }
        switch name {
        case "ignorecase": options.ignoreCase = flag(options.ignoreCase)
        case "smartcase": options.smartCase = flag(options.smartCase)
        case "hlsearch":
            options.hlsearch = flag(options.hlsearch)
            highlightSearch = options.hlsearch && searchPattern != nil
        case "incsearch": options.incsearch = flag(options.incsearch)
        case "wrapscan": options.wrapScan = flag(options.wrapScan)
        case "expandtab": options.expandTab = flag(options.expandTab)
        case "autoindent": options.autoIndent = flag(options.autoIndent)
        case "tabstop": options.tabStop = max(1, integer(options.tabStop))
        case "shiftwidth": options.shiftWidth = max(0, integer(options.shiftWidth))
        case "softtabstop": options.softTabStop = max(0, integer(options.softTabStop))
        case "scrolloff": options.scrollOff = max(0, integer(options.scrollOff))
        case "timeoutlen": options.timeoutLen = max(0, integer(options.timeoutLen))
        case "clipboard": options.clipboard = value ?? options.clipboard
        default:
            let current = options.host[name] == "true"
            let newValue = value ?? (flag(current) ? "true" : "false")
            options.host[name] = newValue
            if query {
                say(name + "=" + (options.host[name] ?? "false"))
            } else {
                out.effects.append(.option(name: name, value: newValue))
            }
            return
        }
        if query { say("\(name) = \(describeOption(name))") }
        out.effects.append(.option(name: name, value: describeOption(name)))
    }

    private func describeOption(_ name: String) -> String {
        switch name {
        case "ignorecase": return String(options.ignoreCase)
        case "smartcase": return String(options.smartCase)
        case "hlsearch": return String(options.hlsearch)
        case "incsearch": return String(options.incsearch)
        case "wrapscan": return String(options.wrapScan)
        case "expandtab": return String(options.expandTab)
        case "autoindent": return String(options.autoIndent)
        case "tabstop": return String(options.tabStop)
        case "shiftwidth": return String(options.shiftWidth)
        case "softtabstop": return String(options.softTabStop)
        case "scrolloff": return String(options.scrollOff)
        case "timeoutlen": return String(options.timeoutLen)
        case "clipboard": return options.clipboard
        default: return options.host[name] ?? ""
        }
    }

    private func exMap(_ name: String, _ args: String) {
        var modes = "nv"
        let initial = name.first ?? " "
        if initial == "n" && name != "noremap" {
            modes = "n"
        } else if initial == "i" {
            modes = "i"
        } else if initial == "v" || initial == "x" {
            modes = "v"
        }
        let recursive = !name.contains("nore") && !name.hasPrefix("no")
        var words = args.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        while let w = words.first, ["<silent>", "<buffer>", "<nowait>", "<unique>", "<expr>", "<script>"].contains(w.lowercased()) {
            words.removeFirst()
        }
        guard let lhs = words.first else { return }
        let rhs = words.dropFirst().joined(separator: " ")
        guard !rhs.isEmpty else { return }
        addMapping(modes: modes, lhs: lhs, rhs: rhs, recursive: recursive)
    }

    private func exLet(_ args: String) {
        guard let eq = args.firstIndex(of: "=") else { return }
        var name = args[args.startIndex..<eq].trimmingCharacters(in: .whitespaces)
        if name.hasPrefix("g:") { name = String(name.dropFirst(2)) }
        var value = args[args.index(after: eq)...].trimmingCharacters(in: .whitespaces)
        if value.count >= 2, let q = value.first, q == "\"" || q == "'", value.last == q {
            value = String(value.dropFirst().dropLast())
        }
        if name == "mapleader" {
            leader = value.replacingOccurrences(of: "\\<Space>", with: " ")
                .replacingOccurrences(of: "<Space>", with: " ")
            if leader.isEmpty { leader = "\\" }
        }
    }
}
