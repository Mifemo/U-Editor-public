import Foundation

/// A Vim emulation without any UI: it keeps a mode, a cursor and registers, consumes key tokens (`VimKeys`) and
/// reports the text edits and effects for the host to apply. The editor view feeds it key presses and replays the
/// edits onto its text storage.
///
/// Supported: normal, insert, replace, visual (character, line, block) modes; counts; motions; operators with
/// motions and text objects; `.` repeat; named, numbered and clipboard registers; marks; macros; undo and redo;
/// search; ex commands (`:w :q :s :g :normal :set :map ...`); `.vimrc` subset; surround; easymotion-style jumps.
public final class VimEngine {
    public let buffer: VimBuffer

    public internal(set) var mode: VimMode = .normal
    public internal(set) var cursor = VimPosition(0, 0)
    public internal(set) var visualAnchor = VimPosition(0, 0)
    public var options = VimOptions()
    /// The first visible line and the number of visible lines (for H, M, L, Ctrl-D ...; set by the host).
    public var topLine = 0
    public var visibleLines = 40
    /// `ys`, `cs`, `ds` and `S` in visual mode.
    public var surroundEnabled = true
    public var clipboardRead: (() -> String?)?
    public var clipboardWrite: ((String) -> Void)?
    /// The last message or error (cleared by the next command).
    public internal(set) var message = ""
    /// The text typed after the prompt of the command line, and the prompt (":", "/" or "?").
    public internal(set) var commandLineText = ""
    public internal(set) var commandPrompt: Character = ":"
    public internal(set) var recordingRegister: Character?
    public internal(set) var jumpLabels: [VimJumpLabel] = []
    public internal(set) var searchPattern: String?
    /// True while search matches should be highlighted (hlsearch, until `:noh`).
    public internal(set) var highlightSearch = false
    /// The key `<leader>` stands for in mappings.
    public var leader = "\\"

    // MARK: Internal state

    var pending: [String] = []
    var desiredColumn = 0
    var registers: [Character: VimRegisterValue] = [:]
    var marks: [Character: VimPosition] = [:]
    var lastFind: VimFind?
    var lastSearchForward = true
    var lastChange: VimChange?
    var changeRecord: VimChange?
    var recordedKeys: [String] = []
    var lastMacro: Character?
    var insert: VimInsertState?
    var undoStack: [VimUndoStep] = []
    var redoStack: [VimUndoStep] = []
    var openStep: VimUndoStep?
    var out = VimOutput()
    var mappings: [VimMapping] = []
    var mapBuffer: [String] = []
    var mapDepth = 0
    var isReplaying = false
    var replayDepth = 0
    var searchContext: VimCommand?
    var returnMode: VimMode = .normal
    var visualBlockToEnd = false
    var lastVisual: (mode: VimMode, anchor: VimPosition, cursor: VimPosition)?
    var trackedLines: [Int] = []
    var jumpList: [VimPosition] = []
    var jumpIndex = 0
    var regexCache: [String: NSRegularExpression] = [:]
    var lastClipboard: (text: String, value: VimRegisterValue)?
    var exHistory: [String] = []
    var searchHistory: [String] = []
    var historyIndex: Int?
    var lastSubstitute: (pattern: String, replacement: String, flags: String)?
    var lastExCommand = ""
    /// Set when a command could not do its job (a motion that did not move, a search without match); a macro stops.
    var commandFailed = false

    public init(buffer: VimBuffer) {
        self.buffer = buffer
    }

    public convenience init(text: String = "") {
        self.init(buffer: VimLineBuffer(text))
    }

    /// The keys typed so far of an unfinished command ("2d", "\"a", "ys").
    public var pendingKeys: String { VimKeys.notation(pending) }

    /// True while mapped keys are waiting for more input (the host should call `flushPendingMappings` after
    /// `options.timeoutLen` milliseconds).
    public var hasPendingMapping: Bool { !mapBuffer.isEmpty }

    /// The text of a register ("" when empty), for display.
    public func registerText(_ name: Character) -> String {
        readRegister(name)?.text ?? ""
    }

    /// The selection to draw in the visual modes.
    public var selection: VimSelection? {
        guard mode.isVisual else { return nil }
        let a = visualAnchor
        let c = cursor
        let s = min(a, c)
        let e = max(a, c)
        switch mode {
        case .visualLine:
            return VimSelection(kind: .lines, start: VimPosition(s.line, 0), end: VimPosition(e.line, 0))
        case .visualBlock:
            return VimSelection(kind: .block, start: VimPosition(s.line, 0), end: VimPosition(e.line, 0),
                                left: min(a.column, c.column), right: max(a.column, c.column) + 1, toEnd: visualBlockToEnd)
        default:
            return VimSelection(kind: .characters, start: s, end: e)
        }
    }

    // MARK: Host API

    /// Processes one key token.
    @discardableResult
    public func handle(key: String) -> VimOutput {
        commandFailed = false
        out = VimOutput()
        message = ""
        keyEntry(key)
        finishCommand()
        let result = out
        out = VimOutput()
        return result
    }

    /// Processes keys written in Vim notation ("ciw<Esc>"); the result collects all edits and effects.
    @discardableResult
    public func handle(keys notation: String) -> VimOutput {
        var all = VimOutput()
        for token in VimKeys.parse(notation) {
            let output = handle(key: token)
            all.edits += output.edits
            all.effects += output.effects
            if !output.handled { all.handled = false }
            if commandFailed { break }
        }
        return all
    }

    /// Resolves keys that wait in a mapping prefix as typed (the mapping timeout ran out).
    @discardableResult
    public func flushPendingMappings() -> VimOutput {
        out = VimOutput()
        drainMappings(flush: true)
        finishCommand()
        let result = out
        out = VimOutput()
        return result
    }

    /// The host changed the text (typing outside the engine, undo in the view): forget undo history, keep the
    /// cursor valid.
    public func textChangedExternally() {
        undoStack.removeAll()
        redoStack.removeAll()
        openStep = nil
        clampCursor()
    }

    /// The caret moved without the engine (mouse click).
    public func moveCursor(to position: VimPosition) {
        cursor = clampedPosition(position)
        clampCursor()
        desiredColumn = cursor.column
        if mode == .insert || mode == .replace { insert?.typed = "" }
    }

    /// The text view selected a range (mouse, find): the engine continues in character-wise visual mode with it.
    public func select(anchor: VimPosition, cursor newCursor: VimPosition) {
        guard mode == .normal || mode.isVisual else { return }
        visualAnchor = clampedPosition(anchor)
        cursor = clampedPosition(newCursor)
        if !mode.isVisual { mode = .visual }
        clampCursor()
        desiredColumn = cursor.column
    }

    /// Leaves insert, visual and command-line modes (the view lost focus, the document changed).
    public func resetToNormal() {
        pending = []
        mapBuffer = []
        if mode.isInsertLike { out = VimOutput(); finishInsert() }
        mode = .normal
        commandLineText = ""
        jumpLabels = []
        clampCursor()
    }

    // MARK: Key routing

    private func keyEntry(_ key: String) {
        if recordingRegister != nil {
            if key == "q", pending.isEmpty, mode == .normal, mapBuffer.isEmpty {
                stopRecording()
                return
            }
            recordedKeys.append(key)
        }
        route(key)
    }

    /// Mappings, then the mode's handler.
    func route(_ key: String) {
        if mappingMode() != nil, !mappings.isEmpty, pending.isEmpty || !mapBuffer.isEmpty {
            mapBuffer.append(key)
            drainMappings(flush: false)
        } else {
            process(key)
        }
    }

    /// The handler of the current mode.
    func process(_ key: String) {
        switch mode {
        case .insert, .replace: processInsert(key)
        case .commandLine: processCommandLine(key)
        case .jump: processJump(key)
        default: processNormal(key)
        }
    }

    func finishCommand() {
        if !mode.isInsertLike, mode != .commandLine { closeUndoStep() }
        clampCursor()
    }

    private func processNormal(_ key: String) {
        if key == "<Esc>" || key == "<C-c>" {
            let hadPending = !pending.isEmpty
            pending = []
            if !hadPending, mode.isVisual { exitVisual() }
            return
        }
        pending.append(key)
        switch parse(pending) {
        case .need:
            return
        case .invalid:
            pending = []
        case .done(let command):
            pending = []
            execute(command)
        }
    }

    // MARK: Mappings

    func mappingMode() -> Character? {
        switch mode {
        case .normal: return "n"
        case .visual, .visualLine, .visualBlock: return "v"
        case .insert, .replace: return "i"
        default: return nil
        }
    }

    private func lookup(_ keys: [String], mode m: Character) -> (exact: VimMapping?, hasLonger: Bool) {
        var exact: VimMapping?
        var longer = false
        for mapping in mappings where mapping.mode == m {
            if mapping.lhs == keys {
                exact = mapping
            } else if mapping.lhs.count > keys.count, Array(mapping.lhs.prefix(keys.count)) == keys {
                longer = true
            }
        }
        return (exact, longer)
    }

    func drainMappings(flush: Bool) {
        while !mapBuffer.isEmpty {
            guard let m = mappingMode() else {
                let rest = mapBuffer
                mapBuffer = []
                for key in rest { process(key) }
                return
            }
            let whole = lookup(mapBuffer, mode: m)
            if let exact = whole.exact, !whole.hasLonger || flush {
                mapBuffer = []
                expandMapping(exact)
                continue
            }
            if whole.hasLonger && !flush { return }
            var applied = false
            if mapBuffer.count > 1 {
                for k in stride(from: mapBuffer.count - 1, through: 1, by: -1) {
                    if let exact = lookup(Array(mapBuffer.prefix(k)), mode: m).exact {
                        mapBuffer.removeFirst(k)
                        let saved = mapBuffer
                        mapBuffer = []
                        expandMapping(exact)
                        mapBuffer = saved
                        applied = true
                        break
                    }
                }
            }
            if !applied {
                let first = mapBuffer.removeFirst()
                let saved = mapBuffer
                mapBuffer = []
                process(first)
                mapBuffer = saved
            }
        }
    }

    private func expandMapping(_ mapping: VimMapping) {
        guard mapDepth < 20 else {
            fail("E223: Recursive mapping")
            return
        }
        mapDepth += 1
        defer { mapDepth -= 1 }
        for token in mapping.rhs where token != "<Nop>" {
            if mapping.recursive { route(token) } else { process(token) }
        }
    }

    /// Adds a mapping for the modes in `modes` ("n", "v", "i" or a mix); keys in Vim notation.
    public func addMapping(modes: String, lhs: String, rhs: String, recursive: Bool) {
        let left = expandLeader(VimKeys.parse(lhs))
        let right = expandLeader(VimKeys.parse(rhs))
        guard !left.isEmpty else { return }
        for m in modes {
            mappings.removeAll { $0.mode == m && $0.lhs == left }
            mappings.append(VimMapping(lhs: left, rhs: right, recursive: recursive, mode: m))
        }
    }

    public func removeMapping(modes: String, lhs: String) {
        let left = expandLeader(VimKeys.parse(lhs))
        for m in modes { mappings.removeAll { $0.mode == m && $0.lhs == left } }
    }

    func expandLeader(_ tokens: [String]) -> [String] {
        var result: [String] = []
        for token in tokens {
            if token == "<leader>" {
                result.append(contentsOf: VimKeys.parse(leader))
            } else {
                result.append(token)
            }
        }
        return result
    }

    // MARK: Macros

    private func stopRecording() {
        guard let name = recordingRegister else { return }
        recordingRegister = nil
        let text = VimKeys.notation(recordedKeys)
        recordedKeys = []
        store(VimRegisterValue(text: text, kind: .charwise), register: name, as: .macro)
        say("recording stopped")
    }

    func startRecording(_ name: Character) {
        recordingRegister = name
        recordedKeys = []
    }

    func playMacro(_ name: Character, count: Int) {
        var key = name
        if name == "@" {
            guard let last = lastMacro else { fail("E748: No previously used register"); return }
            key = last
        }
        guard let value = readRegister(key) else { fail("E748: Register \(key) is empty"); return }
        lastMacro = key
        let tokens = VimKeys.parse(value.text)
        guard replayDepth < 30 else { fail("Macro recursion too deep"); return }
        replayDepth += 1
        defer { replayDepth -= 1 }
        let wasAborted = commandFailed
        defer { commandFailed = wasAborted }
        commandFailed = false
        outer: for _ in 0..<max(1, count) {
            for token in tokens {
                route(token)
                if commandFailed { break outer }
            }
        }
    }

    // MARK: Messages

    func say(_ text: String) {
        message = text
        out.effects.append(.message(text))
    }

    func fail(_ text: String) {
        commandFailed = true
        message = text
        out.effects.append(.error(text))
    }

    // MARK: Cursor

    func clampedPosition(_ p: VimPosition) -> VimPosition {
        let last = buffer.lineCount - 1
        if p.line < 0 { return VimPosition(0, 0) }
        if p.line > last { return VimPosition(last, buffer.lineLength(at: last)) }
        return VimPosition(p.line, max(0, min(p.column, buffer.lineLength(at: p.line))))
    }

    func clampCursor() {
        cursor.line = max(0, min(cursor.line, buffer.lineCount - 1))
        let length = buffer.lineLength(at: cursor.line)
        let maxColumn = mode.isInsertLike ? length : max(0, length - 1)
        cursor.column = max(0, min(cursor.column, maxColumn))
    }

    func pushJump() {
        if let last = jumpList.last, last.line == cursor.line {
            jumpList[jumpList.count - 1] = cursor
        } else {
            jumpList.append(cursor)
        }
        if jumpList.count > 100 { jumpList.removeFirst() }
        jumpIndex = jumpList.count
        marks["'"] = cursor
    }

    func jumpOlder(_ count: Int) {
        if jumpIndex >= jumpList.count {
            if jumpList.last?.line != cursor.line { jumpList.append(cursor) }
            jumpIndex = jumpList.count - 1
        }
        let target = jumpIndex - max(1, count)
        guard target >= 0 else { return }
        jumpIndex = target
        cursor = jumpList[target]
    }

    func jumpNewer(_ count: Int) {
        let target = jumpIndex + max(1, count)
        guard target < jumpList.count else { return }
        jumpIndex = target
        cursor = jumpList[target]
    }

    // MARK: Editing

    /// The position after `text` was inserted at `start`.
    func endPosition(after start: VimPosition, inserting text: String) -> VimPosition {
        var line = start.line
        var column = start.column
        for ch in text {
            if ch == "\n" || ch == "\r\n" {
                line += 1
                column = 0
            } else {
                column += 1
            }
        }
        return VimPosition(line, column)
    }

    /// Replaces the text between two positions (end exclusive), records the edit for undo and for the host.
    func replaceText(from rawStart: VimPosition, to rawEnd: VimPosition, with text: String, record: Bool = true) {
        let start = clampedPosition(rawStart)
        var end = clampedPosition(rawEnd)
        if end < start { end = start }
        let removed = buffer.text(from: start, to: end)
        if removed.isEmpty && text.isEmpty { return }
        buffer.replace(from: start, to: end, with: text)
        let edit = VimEdit(start: start, end: end, removed: removed, inserted: text)
        out.edits.append(edit)
        if record {
            if openStep == nil { openStep = VimUndoStep(cursorBefore: cursor) }
            openStep?.edits.append(edit)
            redoStack.removeAll()
        }
        adjustLineRefs(edit)
        marks["["] = start
        marks["]"] = endPosition(after: start, inserting: text)
    }

    func insertText(_ text: String, at position: VimPosition) {
        replaceText(from: position, to: position, with: text)
    }

    func closeUndoStep() {
        if let step = openStep, !step.edits.isEmpty {
            undoStack.append(step)
            if undoStack.count > 1000 { undoStack.removeFirst() }
        }
        openStep = nil
    }

    func undo(count: Int) {
        closeUndoStep()
        for _ in 0..<max(1, count) {
            guard let step = undoStack.popLast() else {
                say("Already at oldest change")
                return
            }
            for edit in step.edits.reversed() {
                let end = endPosition(after: edit.start, inserting: edit.inserted)
                replaceText(from: edit.start, to: end, with: edit.removed, record: false)
            }
            redoStack.append(step)
            cursor = undoLanding(step)
            clampCursor()
        }
    }

    /// Where the caret goes after a step was undone: the first changed line (on the column it was on before the
    /// change, else at the first non-blank).
    private func undoLanding(_ step: VimUndoStep) -> VimPosition {
        guard let first = step.edits.min(by: { $0.start < $1.start }) else { return step.cursorBefore }
        var line = first.start.line
        if first.removed.hasPrefix("\n"), first.start.column >= buffer.lineLength(at: line) {
            // Lines below were restored: they are the changed ones.
            line += 1
        }
        line = max(0, min(line, buffer.lineCount - 1))
        if step.cursorBefore.line == line { return VimPosition(line, step.cursorBefore.column) }
        if first.start.line == line { return VimPosition(line, first.start.column) }
        return VimPosition(line, buffer.firstNonBlank(line: line))
    }

    func redo(count: Int) {
        closeUndoStep()
        for _ in 0..<max(1, count) {
            guard let step = redoStack.popLast() else {
                say("Already at newest change")
                return
            }
            for edit in step.edits {
                replaceText(from: edit.start, to: edit.end, with: edit.inserted, record: false)
            }
            undoStack.append(step)
            cursor = step.edits.map { $0.start }.min() ?? step.cursorBefore
            clampCursor()
        }
    }

    /// Keeps marks and the lines of `:g` on the same text after an edit.
    func adjustLineRefs(_ edit: VimEdit) {
        let removedLines = edit.end.line - edit.start.line
        var insertedLines = 0
        for ch in edit.inserted where ch == "\n" { insertedLines += 1 }
        if removedLines == 0 && insertedLines == 0 { return }
        func mapped(_ line: Int) -> Int {
            if line <= edit.start.line { return line }
            if line < edit.end.line { return -1 }
            return line - removedLines + insertedLines
        }
        for (key, position) in marks {
            let line = mapped(position.line)
            if line < 0 {
                marks[key] = nil
            } else {
                marks[key] = VimPosition(line, position.column)
            }
        }
        for index in trackedLines.indices where trackedLines[index] >= 0 {
            trackedLines[index] = mapped(trackedLines[index])
        }
    }

    // MARK: Registers

    enum RegisterWrite { case yank, deleteSmall, deleteLarge, macro }

    func registerKey(_ c: Character) -> Character {
        c.isUppercase ? (c.lowercased().first ?? c) : c
    }

    func readRegister(_ name: Character?) -> VimRegisterValue? {
        guard let name = name else {
            if !options.clipboard.isEmpty, let text = clipboardRead?(), !text.isEmpty {
                return valueFromClipboard(text)
            }
            return registers["\""]
        }
        switch name {
        case "+", "*":
            guard let text = clipboardRead?(), !text.isEmpty else { return nil }
            return valueFromClipboard(text)
        case "_":
            return nil
        case "\"":
            return readRegister(nil)
        default:
            return registers[registerKey(name)]
        }
    }

    private func valueFromClipboard(_ text: String) -> VimRegisterValue {
        if let last = lastClipboard, last.text == text { return last.value }
        if text.hasSuffix("\n") {
            return VimRegisterValue(text: String(text.dropLast()), kind: .linewise)
        }
        return VimRegisterValue(text: text, kind: .charwise)
    }

    func setClipboard(_ value: VimRegisterValue) {
        let text = value.kind == .linewise ? value.text + "\n" : value.text
        lastClipboard = (text, value)
        clipboardWrite?(text)
        out.effects.append(.clipboard(text))
    }

    func store(_ value: VimRegisterValue, register: Character?, as write: RegisterWrite) {
        if register == "_" { return }
        if let r = register, r.isLetter {
            let key = registerKey(r)
            if r.isUppercase, let old = registers[key] {
                let kind: VimRegisterValue.Kind = (old.kind == .linewise || value.kind == .linewise) ? .linewise : old.kind
                let joiner = (old.kind == .linewise || value.kind == .linewise) ? "\n" : ""
                registers[key] = VimRegisterValue(text: old.text + joiner + value.text, kind: kind)
            } else {
                registers[key] = value
            }
            if write != .macro { registers["\""] = registers[key] }
            return
        }
        if let r = register, r == "+" || r == "*" {
            setClipboard(value)
            registers["\""] = value
            return
        }
        registers["\""] = value
        switch write {
        case .yank, .macro:
            registers["0"] = value
        case .deleteSmall:
            registers["-"] = value
        case .deleteLarge:
            for digit in stride(from: 9, to: 1, by: -1) {
                let from = Character(String(digit - 1))
                let to = Character(String(digit))
                registers[to] = registers[from]
            }
            registers["1"] = value
        }
        if options.clipboard.contains("unnamed") { setClipboard(value) }
    }

    // MARK: Regions

    /// The text of a region as a register value.
    func registerValue(of region: VimRegion) -> VimRegisterValue {
        switch region.kind {
        case .charwise:
            return VimRegisterValue(text: buffer.text(from: region.start, to: region.end), kind: .charwise)
        case .linewise:
            var parts: [String] = []
            if region.end.line >= region.start.line {
                for l in region.start.line...region.end.line { parts.append(String(buffer.line(at: l))) }
            }
            return VimRegisterValue(text: parts.joined(separator: "\n"), kind: .linewise)
        case .blockwise:
            var parts: [String] = []
            if region.end.line >= region.start.line {
                for l in region.start.line...region.end.line {
                    let chars = buffer.line(at: l)
                    let from = min(region.left, chars.count)
                    let to = region.toEnd ? chars.count : min(region.right, chars.count)
                    parts.append(String(chars[from..<max(from, to)]))
                }
            }
            return VimRegisterValue(text: parts.joined(separator: "\n"), kind: .blockwise)
        }
    }

    /// The region of the current visual selection.
    func selectionRegion() -> VimRegion {
        let a = visualAnchor
        let c = cursor
        let s = min(a, c)
        let e = max(a, c)
        switch mode {
        case .visualLine:
            return VimRegion(kind: .linewise, start: VimPosition(s.line, 0), end: VimPosition(e.line, 0))
        case .visualBlock:
            let left = min(a.column, c.column)
            let right = max(a.column, c.column) + 1
            return VimRegion(kind: .blockwise, start: VimPosition(s.line, left), end: VimPosition(e.line, right),
                             left: left, right: right, toEnd: visualBlockToEnd)
        default:
            var end = VimPosition(e.line, e.column + 1)
            if buffer.lineLength(at: e.line) == 0 && e.line < buffer.lineCount - 1 { end = VimPosition(e.line + 1, 0) }
            return VimRegion(kind: .charwise, start: s, end: end)
        }
    }
}
