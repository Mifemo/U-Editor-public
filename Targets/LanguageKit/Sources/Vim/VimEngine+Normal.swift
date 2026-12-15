import Foundation

extension VimEngine {
    func execute(_ cmd: VimCommand) {
        switch cmd.kind {
        case .motion(let m):
            runMotion(m, cmd: cmd)
        case .object(let kind, let target):
            selectObject(kind: kind, target: target, count: cmd.count)
        case .op(let op, let target, let count2, let surround):
            runOperator(cmd, op: op, target: target, count2: count2, surround: surround)
        case .simple(let name, let arg):
            runSimple(name, arg: arg, cmd: cmd)
        }
    }

    func runMotion(_ m: VimMotion, cmd: VimCommand) {
        if m.name == "/" || m.name == "?", m.text == nil {
            beginSearchInput(forward: m.name == "/", pending: nil)
            return
        }
        guard let result = evalMotion(m, count: cmd.count, from: cursor, operatorPending: false) else {
            commandFailed = true
            return
        }
        applyMotionResult(result)
    }

    func applyMotionResult(_ result: VimMotionResult) {
        if result.isJump { pushJump() }
        cursor = result.position
        if let desired = result.newDesired {
            desiredColumn = desired
            if mode == .visualBlock { visualBlockToEnd = desired == Int.max }
        }
        clampCursor()
    }

    // MARK: Visual mode

    func enterVisual(_ newMode: VimMode) {
        mode = newMode
        visualAnchor = cursor
        visualBlockToEnd = false
        desiredColumn = cursor.column
    }

    func exitVisual() {
        guard mode.isVisual else { return }
        let s = min(visualAnchor, cursor)
        let e = max(visualAnchor, cursor)
        lastVisual = (mode: mode, anchor: visualAnchor, cursor: cursor)
        if mode == .visualLine {
            marks["<"] = VimPosition(s.line, 0)
            marks[">"] = VimPosition(e.line, max(0, buffer.lineLength(at: e.line) - 1))
        } else {
            marks["<"] = s
            marks[">"] = e
        }
        mode = .normal
        clampCursor()
    }

    func visualExtent() -> VimVisualExtent {
        let s = min(visualAnchor, cursor)
        let e = max(visualAnchor, cursor)
        let lines = e.line - s.line + 1
        switch mode {
        case .visualLine:
            return VimVisualExtent(mode: mode, lines: lines, columns: 0)
        case .visualBlock:
            return VimVisualExtent(mode: mode, lines: lines, columns: abs(visualAnchor.column - cursor.column) + 1)
        default:
            return VimVisualExtent(mode: mode, lines: lines, columns: lines == 1 ? e.column - s.column + 1 : e.column + 1)
        }
    }

    /// Selects the same amount of text from the caret (for `.` after a visual operator).
    func reselect(_ extent: VimVisualExtent) {
        enterVisual(extent.mode)
        switch extent.mode {
        case .visualLine:
            cursor.line = min(cursor.line + extent.lines - 1, buffer.lineCount - 1)
        case .visualBlock:
            cursor = VimPosition(min(cursor.line + extent.lines - 1, buffer.lineCount - 1), cursor.column + extent.columns - 1)
        default:
            if extent.lines == 1 {
                cursor.column += extent.columns - 1
            } else {
                cursor = VimPosition(min(cursor.line + extent.lines - 1, buffer.lineCount - 1), max(0, extent.columns - 1))
            }
        }
        clampCursor()
    }

    func selectObject(kind: Character, target: Character, count: Int?) {
        guard let r = buffer.textObject(kind: kind, target: target, at: cursor, count: max(1, count ?? 1)) else {
            fail("E348: No text object found")
            return
        }
        if r.linewise {
            if mode == .visual { mode = .visualLine }
            visualAnchor = VimPosition(r.start.line, 0)
            cursor = VimPosition(r.end.line, 0)
            return
        }
        guard r.end > r.start else { return }
        visualAnchor = r.start
        if r.end.column == 0 && r.end.line > r.start.line {
            let l = r.end.line - 1
            cursor = VimPosition(l, max(0, buffer.lineLength(at: l) - 1))
        } else {
            cursor = VimPosition(r.end.line, max(0, r.end.column - 1))
        }
    }

    // MARK: Simple commands

    func runSimple(_ name: String, arg: String?, cmd: VimCommand) {
        let n = max(1, cmd.count ?? 1)
        if mode.isVisual, runVisualSimple(name, arg: arg, cmd: cmd) { return }
        let line = cursor.line
        let len = buffer.lineLength(at: line)
        switch name {
        case "x", "<Del>":
            guard len > 0 else { return }
            markRepeatable(cmd)
            deleteRegion(charRegion(cursor, VimPosition(line, min(cursor.column + n, len))), register: cmd.register)
        case "X":
            guard cursor.column > 0 else { return }
            let start = max(0, cursor.column - n)
            markRepeatable(cmd)
            deleteRegion(charRegion(VimPosition(line, start), cursor), register: cmd.register)
        case "D":
            markRepeatable(cmd)
            let endLine = min(line + n - 1, buffer.lineCount - 1)
            deleteRegion(charRegion(cursor, VimPosition(endLine, buffer.lineLength(at: endLine))), register: cmd.register)
            clampCursor()
            desiredColumn = cursor.column
        case "C":
            markRepeatable(cmd, entersInsert: true)
            let endLine = min(line + n - 1, buffer.lineCount - 1)
            changeRegion(charRegion(cursor, VimPosition(endLine, buffer.lineLength(at: endLine))), register: cmd.register)
        case "s":
            markRepeatable(cmd, entersInsert: true)
            changeRegion(charRegion(cursor, VimPosition(line, min(cursor.column + n, len))), register: cmd.register)
        case "S":
            markRepeatable(cmd, entersInsert: true)
            changeRegion(lineRegion(line, line + n - 1), register: cmd.register)
        case "Y":
            applyOperator(.yank, region: lineRegion(line, line + n - 1), cmd: cmd)
        case "p", "P", "gp", "gP":
            markRepeatable(cmd)
            paste(register: cmd.register, before: name == "P" || name == "gP", count: n, cursorAfter: name.hasPrefix("g"))
        case "J", "gJ":
            markRepeatable(cmd)
            joinLines(from: line, count: max(2, n), spaces: name == "J")
        case "u":
            undo(count: n)
        case "<C-r>":
            redo(count: n)
        case ".":
            repeatLastChange(count: cmd.count)
        case "i":
            markRepeatable(cmd, entersInsert: true)
            beginInsert(count: n)
        case "a":
            markRepeatable(cmd, entersInsert: true)
            if len > 0 { cursor.column = min(cursor.column + 1, len) }
            beginInsert(count: n)
        case "I":
            markRepeatable(cmd, entersInsert: true)
            let chars = buffer.line(at: line)
            var i = 0
            while i < chars.count && VimChars.isBlank(chars[i]) { i += 1 }
            cursor.column = i
            beginInsert(count: n)
        case "A":
            markRepeatable(cmd, entersInsert: true)
            cursor.column = len
            beginInsert(count: n)
        case "gi":
            markRepeatable(cmd, entersInsert: true)
            if let mark = marks["^"] { cursor = clampedPosition(mark) }
            beginInsert(count: n)
        case "gI":
            markRepeatable(cmd, entersInsert: true)
            cursor.column = 0
            beginInsert(count: n)
        case "o", "O":
            markRepeatable(cmd, entersInsert: true)
            let indent = options.autoIndent ? buffer.indentation(of: line) : ""
            if name == "o" {
                insertText("\n" + indent, at: VimPosition(line, len))
                cursor = VimPosition(line + 1, indent.count)
                beginInsert(count: n, kind: .openBelow)
            } else {
                insertText(indent + "\n", at: VimPosition(line, 0))
                cursor = VimPosition(line, indent.count)
                beginInsert(count: n, kind: .openAbove)
            }
        case "R":
            markRepeatable(cmd, entersInsert: true)
            beginInsert(count: n, replace: true)
        case "v":
            enterVisual(.visual)
        case "V":
            enterVisual(.visualLine)
        case "<C-v>":
            enterVisual(.visualBlock)
        case "~":
            guard len > 0 else { return }
            markRepeatable(cmd)
            let end = min(cursor.column + n, len)
            transformCase(charRegion(cursor, VimPosition(line, end)), op: .toggleCase)
            cursor.column = min(end, max(0, len - 1))
        case "r":
            replaceCharacters(count: n, with: arg ?? "", cmd: cmd)
        case "&", "g&":
            markRepeatable(cmd)
            executeEx("s")
        case "<C-a>":
            markRepeatable(cmd)
            incrementNumber(by: n)
        case "<C-x>":
            markRepeatable(cmd)
            incrementNumber(by: -n)
        case ":":
            beginCommandLine(prompt: ":", prefill: cmd.count != nil ? (n > 1 ? ".,.+\(n - 1)" : ".") : "")
        case "<C-d>", "<C-u>", "<C-f>", "<C-b>", "<C-e>", "<C-y>", "<PageDown>", "<PageUp>":
            scrollCommand(name, count: cmd.count)
        case "zz", "z.":
            out.effects.append(.scroll(.cursorToCenter))
        case "zt", "z<CR>":
            out.effects.append(.scroll(.cursorToTop))
        case "zb", "z-":
            out.effects.append(.scroll(.cursorToBottom))
        case "ZZ":
            out.effects.append(.saveAndClose)
        case "ZQ":
            out.effects.append(.close(force: true))
        case "q":
            if let reg = arg?.first { startRecording(reg) }
        case "@":
            guard let reg = arg?.first else { return }
            if reg == ":" {
                for _ in 0..<n { executeEx(lastExCommand) }
            } else {
                playMacro(reg, count: n)
            }
        case "m":
            if let mark = arg?.first { marks[mark] = cursor }
        case "gv":
            restoreLastVisual()
        case "<C-o>":
            jumpOlder(n)
        case "<Tab>":
            jumpNewer(n)
        case "ds":
            if let spec = arg { markRepeatable(cmd); deleteSurround(spec) }
        case "cs":
            if let spec = arg, let old = spec.first {
                markRepeatable(cmd)
                changeSurround(old: old, new: String(spec.dropFirst()))
            }
        case "gs":
            if let spec = arg { startJump(spec) }
        default:
            break
        }
    }

    private func restoreLastVisual() {
        guard let last = lastVisual else { return }
        mode = last.mode
        visualAnchor = clampedPosition(last.anchor)
        cursor = clampedPosition(last.cursor)
    }

    func replaceCharacters(count n: Int, with token: String, cmd: VimCommand) {
        let line = cursor.line
        let len = buffer.lineLength(at: line)
        guard cursor.column + n <= len, !token.isEmpty else { return }
        if token == "<CR>" {
            markRepeatable(cmd)
            let indent = options.autoIndent ? buffer.indentation(of: line) : ""
            replaceText(from: cursor, to: VimPosition(line, cursor.column + n), with: "\n" + indent)
            cursor = VimPosition(line + 1, indent.count)
            return
        }
        var text = token
        if token == "<Tab>" { text = "\t" }
        guard text.count == 1 else { return }
        markRepeatable(cmd)
        replaceText(from: cursor, to: VimPosition(line, cursor.column + n), with: String(repeating: text, count: n))
        cursor.column += n - 1
    }

    func scrollCommand(_ name: String, count: Int?) {
        let last = buffer.lineCount - 1
        let page = max(1, visibleLines - 2)
        let half = max(1, visibleLines / 2)
        switch name {
        case "<C-d>":
            let amount = count ?? half
            topLine = min(topLine + amount, last)
            cursor = VimPosition(min(cursor.line + amount, last), 0)
            cursor.column = buffer.firstNonBlank(line: cursor.line)
            out.effects.append(.scroll(.lines(amount)))
        case "<C-u>":
            let amount = count ?? half
            topLine = max(topLine - amount, 0)
            cursor = VimPosition(max(cursor.line - amount, 0), 0)
            cursor.column = buffer.firstNonBlank(line: cursor.line)
            out.effects.append(.scroll(.lines(-amount)))
        case "<C-f>", "<PageDown>":
            let amount = page * max(1, count ?? 1)
            topLine = min(topLine + amount, last)
            cursor = VimPosition(min(cursor.line + amount, last), 0)
            cursor.column = buffer.firstNonBlank(line: cursor.line)
            out.effects.append(.scroll(.lines(amount)))
        case "<C-b>", "<PageUp>":
            let amount = page * max(1, count ?? 1)
            topLine = max(topLine - amount, 0)
            cursor = VimPosition(max(cursor.line - amount, 0), 0)
            cursor.column = buffer.firstNonBlank(line: cursor.line)
            out.effects.append(.scroll(.lines(-amount)))
        case "<C-e>":
            let amount = max(1, count ?? 1)
            topLine = min(topLine + amount, last)
            if cursor.line < topLine { cursor.line = topLine }
            out.effects.append(.scroll(.lines(amount)))
        default:
            let amount = max(1, count ?? 1)
            topLine = max(topLine - amount, 0)
            let bottom = topLine + max(1, visibleLines) - 1
            if cursor.line > bottom { cursor.line = min(bottom, last) }
            out.effects.append(.scroll(.lines(-amount)))
        }
    }

    // MARK: Visual-mode commands

    /// Commands that mean something else in the visual modes. Returns false for the ones that behave as in normal
    /// mode (scrolling, marks, macros ...).
    private func runVisualSimple(_ name: String, arg: String?, cmd: VimCommand) -> Bool {
        let n = max(1, cmd.count ?? 1)
        switch name {
        case "o":
            let t = visualAnchor
            visualAnchor = cursor
            cursor = t
        case "O":
            if mode == .visualBlock {
                let c = cursor.column
                cursor.column = visualAnchor.column
                visualAnchor.column = c
            } else {
                let t = visualAnchor
                visualAnchor = cursor
                cursor = t
            }
        case "v", "V", "<C-v>":
            let target: VimMode = name == "v" ? .visual : (name == "V" ? .visualLine : .visualBlock)
            if mode == target { exitVisual() } else { mode = target }
        case "d", "x", "<Del>", "X", "D", "y", "Y", "c", "s", "C", "R", ">", "<", "=", "~", "u", "U", "g~", "gu", "gU":
            var region = selectionRegion()
            let extent = visualExtent()
            if ["X", "Y", "C", "R"].contains(name) || (name == "D" && mode != .visualBlock) {
                region = lineRegion(region.start.line, region.end.line)
            }
            if name == "D" && mode == .visualBlock { region.toEnd = true }
            let op: VimOperator
            switch name {
            case "d", "x", "<Del>", "X", "D": op = .delete
            case "y", "Y": op = .yank
            case "c", "s", "C", "R": op = .change
            case ">": op = .indentRight
            case "<": op = .indentLeft
            case "=": op = .reindent
            case "~", "g~": op = .toggleCase
            case "u", "gu": op = .lowercase
            default: op = .uppercase
            }
            exitVisual()
            applyOperator(op, region: region, cmd: cmd, levels: n, visual: extent)
        case "J", "gJ":
            let region = selectionRegion()
            exitVisual()
            cursor = region.start
            markRepeatable(cmd, visual: nil)
            joinLines(from: region.start.line, count: max(2, region.end.line - region.start.line + 1), spaces: name == "J")
        case "p", "P":
            visualPaste(keepRegister: name == "P", cmd: cmd)
        case "r":
            guard let token = arg, !token.isEmpty else { exitVisual(); return true }
            var text = token
            if token == "<Tab>" { text = "\t" }
            let region = selectionRegion()
            exitVisual()
            if text.count == 1 {
                markRepeatable(cmd, visual: visualExtentOf(region))
                for seg in segments(of: region).reversed() {
                    replaceText(from: VimPosition(seg.line, seg.from), to: VimPosition(seg.line, seg.to),
                                with: String(repeating: text, count: seg.to - seg.from))
                }
                cursor = region.start
            }
        case "I", "A":
            let region = selectionRegion()
            let extent = visualExtent()
            let wasBlock = mode == .visualBlock
            exitVisual()
            markRepeatable(cmd, entersInsert: true, visual: extent)
            if wasBlock {
                let first = region.start.line
                let last = region.end.line
                if name == "I" {
                    cursor = VimPosition(first, region.left)
                    beginInsert(block: VimBlockInsert(firstLine: first, lastLine: last, column: region.left, returnColumn: region.left, append: false, toEnd: false))
                } else {
                    var column = region.toEnd ? buffer.lineLength(at: first) : region.right
                    let len = buffer.lineLength(at: first)
                    if len < column {
                        insertText(String(repeating: " ", count: column - len), at: VimPosition(first, len))
                    }
                    column = region.toEnd ? buffer.lineLength(at: first) : column
                    cursor = VimPosition(first, column)
                    beginInsert(block: VimBlockInsert(firstLine: first, lastLine: last, column: region.right, returnColumn: region.left, append: true, toEnd: region.toEnd))
                }
            } else if name == "I" {
                cursor = VimPosition(region.start.line, region.kind == .linewise ? 0 : region.start.column)
                beginInsert()
            } else {
                let lastLine = region.end.line
                cursor = VimPosition(lastLine, buffer.lineLength(at: lastLine))
                beginInsert()
            }
        case ":":
            exitVisual()
            beginCommandLine(prompt: ":", prefill: "'<,'>")
        case "gv":
            guard let last = lastVisual else {
                fail("E348: No previous visual area")
                return true
            }
            let current = (mode: mode, anchor: visualAnchor, cursor: cursor)
            mode = last.mode
            visualAnchor = clampedPosition(last.anchor)
            cursor = clampedPosition(last.cursor)
            desiredColumn = cursor.column
            lastVisual = current
        case "S":
            guard let spec = arg else { return true }
            let region = selectionRegion()
            exitVisual()
            surroundRegion(region, spec: spec)
        case "gs":
            return false
        default:
            return false
        }
        return true
    }

    private func visualExtentOf(_ region: VimRegion) -> VimVisualExtent {
        let lines = region.end.line - region.start.line + 1
        switch region.kind {
        case .linewise: return VimVisualExtent(mode: .visualLine, lines: lines, columns: 0)
        case .blockwise: return VimVisualExtent(mode: .visualBlock, lines: lines, columns: region.right - region.left)
        case .charwise:
            return VimVisualExtent(mode: .visual, lines: lines,
                                   columns: lines == 1 ? region.end.column - region.start.column : region.end.column)
        }
    }

    /// `p` / `P` in visual mode: the selection is replaced by the register.
    private func visualPaste(keepRegister: Bool, cmd: VimCommand) {
        guard var value = readRegister(cmd.register) else {
            let name = cmd.register ?? "\""
            fail("E353: Nothing in register \(name)")
            exitVisual()
            return
        }
        let region = selectionRegion()
        let totalLines = buffer.lineCount
        exitVisual()
        deleteRegion(region, register: keepRegister ? "_" : nil)
        var before = true
        if region.kind == .linewise {
            if value.kind != .linewise { value = VimRegisterValue(text: value.text, kind: .linewise) }
            if region.end.line >= totalLines - 1 && region.start.line > 0 { before = false }
            if region.start.line == 0 && region.end.line >= totalLines - 1 && buffer.lineCount == 1
                && buffer.lineLength(at: 0) == 0 {
                // The whole text was replaced: put the lines in place of the empty line and drop it afterwards.
                pasteValue(value, before: true, count: 1, cursorAfter: false)
                let lastIndex = buffer.lineCount - 1
                if buffer.lineLength(at: lastIndex) == 0 && lastIndex > 0 {
                    replaceText(from: VimPosition(lastIndex - 1, buffer.lineLength(at: lastIndex - 1)),
                                to: VimPosition(lastIndex, 0), with: "")
                }
                cursor = VimPosition(0, 0)
                return
            }
        } else if value.kind == .linewise {
            // Whole lines go between the two halves of the line the selection was cut out of.
            let at = cursor
            insertText("\n" + value.text + "\n", at: at)
            cursor = VimPosition(at.line + 1, buffer.firstNonBlank(line: at.line + 1))
            return
        } else {
            let len = buffer.lineLength(at: cursor.line)
            if cursor.column >= len && cursor.column > 0 {
                cursor.column = len - 1
                before = false
            }
        }
        pasteValue(value, before: before, count: max(1, cmd.count ?? 1), cursorAfter: false)
    }

    // MARK: Dot repeat

    func repeatLastChange(count: Int?) {
        guard let change = lastChange, replayDepth < 30 else { return }
        let wasReplaying = isReplaying
        isReplaying = true
        replayDepth += 1
        defer {
            isReplaying = wasReplaying
            replayDepth -= 1
        }
        var tokens: [String] = []
        if let r = change.register {
            tokens.append("\"")
            tokens.append(String(r))
        }
        if let c = count ?? change.count {
            for ch in String(c) { tokens.append(String(ch)) }
        }
        if let extent = change.visual { reselect(extent) }
        tokens.append(contentsOf: change.keys)
        for token in tokens { process(token) }
        if mode.isInsertLike { process("<Esc>") }
        if let c = count { lastChange?.count = c }
    }
}
