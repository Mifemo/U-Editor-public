import Foundation

extension VimEngine {
    func beginInsert(count: Int = 1, kind: VimInsertState.Kind = .plain, replace: Bool = false, block: VimBlockInsert? = nil) {
        mode = replace ? .replace : .insert
        clampCursor()
        var state = VimInsertState(startPosition: cursor)
        state.count = max(1, count)
        state.kind = kind
        state.block = block
        insert = state
        desiredColumn = cursor.column
    }

    func processInsert(_ key: String) {
        guard insert != nil else {
            mode = .normal
            return
        }
        if insert?.awaitingRegister == true {
            insert?.awaitingRegister = false
            if changeRecord != nil && !isReplaying { changeRecord?.keys.append(key) }
            if key.count == 1, let name = key.first, let value = readRegister(name) {
                typeText(value.kind == .linewise ? value.text + "\n" : value.text)
            }
            return
        }
        if changeRecord != nil && !isReplaying { changeRecord?.keys.append(key) }
        switch key {
        case "<Esc>", "<C-c>":
            finishInsert()
        case "<CR>", "<C-j>":
            insertNewline()
        case "<BS>", "<C-h>":
            backspace()
        case "<Del>":
            let len = buffer.lineLength(at: cursor.line)
            if cursor.column < len {
                replaceText(from: cursor, to: VimPosition(cursor.line, cursor.column + 1), with: "")
            } else if cursor.line < buffer.lineCount - 1 {
                replaceText(from: cursor, to: VimPosition(cursor.line + 1, 0), with: "")
            }
        case "<C-w>":
            deleteWordBackward()
        case "<C-u>":
            deleteToLineStart()
        case "<Tab>":
            typeTab()
        case "<C-r>":
            insert?.awaitingRegister = true
        case "<C-d>", "<C-t>":
            let step = max(1, options.shiftWidth > 0 ? options.shiftWidth : options.tabStop)
            let before = buffer.lineLength(at: cursor.line)
            let width = indentWidth(String(buffer.line(at: cursor.line)))
            setIndent(line: cursor.line, width: max(0, width + (key == "<C-t>" ? step : -step)))
            cursor.column = max(0, cursor.column + buffer.lineLength(at: cursor.line) - before)
        case "<Left>", "<Right>", "<Up>", "<Down>", "<Home>", "<End>":
            moveInInsert(key)
        default:
            if key.count == 1 {
                typeText(key)
            } else {
                out.handled = false
            }
        }
    }

    private func moveInInsert(_ key: String) {
        insert?.typed = ""
        insert?.count = 1
        let len = buffer.lineLength(at: cursor.line)
        switch key {
        case "<Left>":
            if cursor.column > 0 {
                cursor.column -= 1
            } else if cursor.line > 0 {
                cursor = VimPosition(cursor.line - 1, buffer.lineLength(at: cursor.line - 1))
            }
        case "<Right>":
            if cursor.column < len {
                cursor.column += 1
            } else if cursor.line < buffer.lineCount - 1 {
                cursor = VimPosition(cursor.line + 1, 0)
            }
        case "<Up>":
            if cursor.line > 0 { cursor = VimPosition(cursor.line - 1, min(cursor.column, buffer.lineLength(at: cursor.line - 1))) }
        case "<Down>":
            if cursor.line < buffer.lineCount - 1 { cursor = VimPosition(cursor.line + 1, min(cursor.column, buffer.lineLength(at: cursor.line + 1))) }
        case "<Home>":
            cursor.column = 0
        default:
            cursor.column = len
        }
        insert?.startPosition = cursor
    }

    /// Types text at the caret (Replace mode overwrites).
    func typeText(_ text: String) {
        guard !text.isEmpty else { return }
        if mode == .replace {
            for ch in text {
                let piece = String(ch)
                if piece == "\n" {
                    insertNewline()
                    continue
                }
                let chars = buffer.line(at: cursor.line)
                if cursor.column < chars.count {
                    insert?.replaced.append(chars[cursor.column])
                    replaceText(from: cursor, to: VimPosition(cursor.line, cursor.column + 1), with: piece)
                } else {
                    insert?.replaced.append(nil)
                    insertText(piece, at: cursor)
                }
                cursor.column += 1
                insert?.typed += piece
            }
            return
        }
        insertText(text, at: cursor)
        cursor = endPosition(after: cursor, inserting: text)
        insert?.typed += text
    }

    private func typeTab() {
        if options.expandTab {
            let step = max(1, options.softTabStop > 0 ? options.softTabStop : options.tabStop)
            typeText(String(repeating: " ", count: step - cursor.column % step))
        } else {
            typeText("\t")
        }
    }

    private func insertNewline() {
        let line = cursor.line
        let chars = buffer.line(at: line)
        var indent = ""
        if options.autoIndent {
            var i = 0
            while i < chars.count && VimChars.isBlank(chars[i]) { i += 1 }
            indent = String(chars[0..<min(i, cursor.column)])
            // A line with nothing but the automatic indent loses it.
            if !chars.isEmpty, i == chars.count, cursor.column == chars.count {
                replaceText(from: VimPosition(line, 0), to: VimPosition(line, chars.count), with: "")
                cursor.column = 0
            }
        }
        let text = "\n" + indent
        insertText(text, at: cursor)
        cursor = VimPosition(line + 1, indent.count)
        insert?.typed += text
    }

    private func backspace() {
        if mode == .replace {
            guard let state = insert, let last = state.replaced.last else {
                if cursor.column > 0 { cursor.column -= 1 }
                return
            }
            insert?.replaced.removeLast()
            guard cursor.column > 0 else { return }
            let from = VimPosition(cursor.line, cursor.column - 1)
            replaceText(from: from, to: cursor, with: last.map { String($0) } ?? "")
            cursor = from
            if let typed = insert?.typed, !typed.isEmpty { insert?.typed = String(typed.dropLast()) }
            return
        }
        if cursor.column > 0 {
            let from = VimPosition(cursor.line, cursor.column - 1)
            replaceText(from: from, to: cursor, with: "")
            cursor = from
            if let typed = insert?.typed, !typed.isEmpty { insert?.typed = String(typed.dropLast()) }
        } else if cursor.line > 0 {
            let previousLength = buffer.lineLength(at: cursor.line - 1)
            replaceText(from: VimPosition(cursor.line - 1, previousLength), to: VimPosition(cursor.line, 0), with: "")
            cursor = VimPosition(cursor.line - 1, previousLength)
            if let typed = insert?.typed, typed.hasSuffix("\n") { insert?.typed = String(typed.dropLast()) }
        }
    }

    private func deleteWordBackward() {
        guard cursor.column > 0 else {
            backspace()
            return
        }
        let chars = buffer.line(at: cursor.line)
        var c = min(cursor.column, chars.count)
        while c > 0 && VimChars.isBlank(chars[c - 1]) { c -= 1 }
        if c > 0 {
            let cls = VimChars.charClass(chars[c - 1], big: false)
            while c > 0 && VimChars.charClass(chars[c - 1], big: false) == cls { c -= 1 }
        }
        // The first Ctrl-W stops where the insert started.
        if let start = insert?.startPosition, start.line == cursor.line, start.column < cursor.column, c < start.column {
            c = start.column
        }
        let removed = cursor.column - c
        replaceText(from: VimPosition(cursor.line, c), to: cursor, with: "")
        cursor.column = c
        if let typed = insert?.typed { insert?.typed = String(typed.dropLast(min(removed, typed.count))) }
    }

    private func deleteToLineStart() {
        guard cursor.column > 0 else { return }
        let chars = buffer.line(at: cursor.line)
        var indentEnd = 0
        while indentEnd < chars.count && VimChars.isBlank(chars[indentEnd]) { indentEnd += 1 }
        var target = cursor.column > indentEnd ? indentEnd : 0
        // Text typed in this insert goes first.
        if let start = insert?.startPosition, start.line == cursor.line, start.column < cursor.column {
            target = start.column
        }
        let removed = cursor.column - target
        replaceText(from: VimPosition(cursor.line, target), to: cursor, with: "")
        cursor.column = target
        if let typed = insert?.typed { insert?.typed = String(typed.dropLast(min(removed, typed.count))) }
    }

    /// Esc: repeats the typed text for a count, fills the other lines of a block insert, goes back to normal mode.
    func finishInsert() {
        guard let state = insert else {
            mode = .normal
            return
        }
        let typed = state.typed
        if state.kind != .plain, options.autoIndent {
            let chars = buffer.line(at: cursor.line)
            if !chars.isEmpty, chars.allSatisfy({ VimChars.isBlank($0) }), cursor.column == chars.count {
                replaceText(from: VimPosition(cursor.line, 0), to: VimPosition(cursor.line, chars.count), with: "")
                cursor.column = 0
            }
        }
        if state.count > 1, !typed.isEmpty, mode == .replace {
            for _ in 1..<state.count { typeText(typed) }
        } else if state.count > 1, !typed.isEmpty, mode == .insert {
            for _ in 1..<state.count {
                var text = typed
                if state.kind != .plain {
                    text = "\n" + (options.autoIndent ? buffer.indentation(of: cursor.line) : "") + typed
                }
                insertText(text, at: cursor)
                cursor = endPosition(after: cursor, inserting: text)
            }
        }
        if let block = state.block, block.lastLine > block.firstLine, !typed.isEmpty, !typed.contains("\n") {
            for l in (block.firstLine + 1)...block.lastLine where l < buffer.lineCount {
                let len = buffer.lineLength(at: l)
                if block.toEnd {
                    insertText(typed, at: VimPosition(l, len))
                } else if len >= block.column {
                    insertText(typed, at: VimPosition(l, block.column))
                } else if block.append {
                    insertText(String(repeating: " ", count: block.column - len) + typed, at: VimPosition(l, len))
                }
            }
        }
        registers["."] = VimRegisterValue(text: typed, kind: .charwise)
        marks["^"] = cursor
        if let record = changeRecord {
            lastChange = record
            changeRecord = nil
        }
        mode = .normal
        insert = nil
        if cursor.column > 0 { cursor.column -= 1 }
        if let block = state.block {
            cursor = VimPosition(block.firstLine, min(block.returnColumn, max(0, buffer.lineLength(at: block.firstLine) - 1)))
        }
        clampCursor()
        desiredColumn = cursor.column
    }
}
