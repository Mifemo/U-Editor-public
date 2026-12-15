import Foundation

/// A thread-safe, undoable text buffer.
///
/// - Positions are Unicode *scalar* offsets (not UTF-16 or grapheme clusters), so `"é"` typed as
///   `e` + combining accent counts as two. Convert at the UI boundary when talking to `NSTextView`.
/// - Lines and columns are zero-based; a line ends at `\n` (a preceding `\r` counts as part of the line).
/// - Out-of-range positions and ranges are clamped instead of trapping.
/// - Every mutation is recorded for undo/redo (bounded by `maxUndoDepth`); a new edit clears the redo stack.
public actor TextBuffer {
    /// One reversible edit: `removed` text was replaced by `inserted` at `position`.
    private struct Edit {
        let position: Int
        let removed: [Unicode.Scalar]
        let inserted: [Unicode.Scalar]
        let cursorBefore: Int
        let cursorAfter: Int
    }

    private var storage: GapBuffer
    private var undoStack: [Edit] = []
    private var redoStack: [Edit] = []
    private let maxUndoDepth: Int

    /// Cursor offset, updated by edits and undo/redo. Callers may also set it with `setCursor(_:)`.
    public private(set) var cursorPosition: Int

    public init(initialContent: String = "", maxUndoDepth: Int = 1000) {
        self.storage = GapBuffer(initialContent)
        self.maxUndoDepth = max(0, maxUndoDepth)
        self.cursorPosition = 0
    }

    // MARK: - Reading

    /// The whole text.
    public var content: String { storage.string(in: 0..<storage.count) }

    /// Length in Unicode scalars.
    public var length: Int { storage.count }

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    /// Number of lines (an empty buffer has one empty line; a trailing newline starts a new, empty line).
    public var lineCount: Int {
        var lines = 1
        for index in 0..<storage.count where storage[index] == "\n" { lines += 1 }
        return lines
    }

    /// Text between two offsets (clamped).
    public func substring(from start: Int, to end: Int) -> String {
        storage.string(in: start..<max(start, end))
    }

    /// Text of a zero-based line without its line terminator, or nil if the line does not exist.
    public func line(_ number: Int) -> String? {
        guard let range = lineRange(number) else { return nil }
        return storage.string(in: range)
    }

    // MARK: - Editing

    public func setCursor(_ position: Int) {
        cursorPosition = max(0, min(position, storage.count))
    }

    /// Inserts `text` at `position`; the cursor moves to the end of the inserted text.
    public func insert(_ text: String, at position: Int) {
        replace(range: position..<position, with: text)
    }

    /// Deletes `range`; the cursor moves to the start of the deleted range.
    public func delete(range: Range<Int>) {
        replace(range: range, with: "")
    }

    /// Replaces `range` with `text` as a single undoable edit.
    public func replace(range: Range<Int>, with text: String) {
        let lower = max(0, min(range.lowerBound, storage.count))
        let upper = max(lower, min(range.upperBound, storage.count))
        let inserted = Array(text.unicodeScalars)
        guard upper > lower || !inserted.isEmpty else { return }

        let before = cursorPosition
        let removed = storage.remove(lower..<upper)
        storage.insert(inserted, at: lower)
        cursorPosition = lower + inserted.count

        pushUndo(Edit(position: lower, removed: removed, inserted: inserted,
                      cursorBefore: before, cursorAfter: cursorPosition))
        redoStack.removeAll()
    }

    // MARK: - Undo / redo

    public func undo() {
        guard let edit = undoStack.popLast() else { return }
        storage.remove(edit.position..<(edit.position + edit.inserted.count))
        storage.insert(edit.removed, at: edit.position)
        cursorPosition = min(edit.cursorBefore, storage.count)
        redoStack.append(edit)
    }

    public func redo() {
        guard let edit = redoStack.popLast() else { return }
        storage.remove(edit.position..<(edit.position + edit.removed.count))
        storage.insert(edit.inserted, at: edit.position)
        cursorPosition = min(edit.cursorAfter, storage.count)
        undoStack.append(edit)
    }

    private func pushUndo(_ edit: Edit) {
        guard maxUndoDepth > 0 else { return }
        undoStack.append(edit)
        if undoStack.count > maxUndoDepth {
            undoStack.removeFirst(undoStack.count - maxUndoDepth)
        }
    }

    // MARK: - Line / column mapping

    /// Offset of `column` on zero-based `line`, or nil if the line does not exist or is shorter than `column`.
    public func lineColumnToPosition(line: Int, column: Int) -> Int? {
        guard column >= 0, let range = lineRange(line) else { return nil }
        guard column <= range.count else { return nil }
        return range.lowerBound + column
    }

    /// Zero-based line and column of `position`, or nil if the position is outside the buffer.
    public func positionToLineColumn(position: Int) -> (line: Int, column: Int)? {
        guard position >= 0, position <= storage.count else { return nil }
        var line = 0
        var lineStart = 0
        for index in 0..<position where storage[index] == "\n" {
            line += 1
            lineStart = index + 1
        }
        return (line, position - lineStart)
    }

    /// Scalar range of a line, excluding the terminating `\n`.
    private func lineRange(_ number: Int) -> Range<Int>? {
        guard number >= 0 else { return nil }
        var line = 0
        var start = 0
        var index = 0
        let total = storage.count
        while index < total {
            if storage[index] == "\n" {
                if line == number { return start..<index }
                line += 1
                start = index + 1
            }
            index += 1
        }
        return line == number ? start..<total : nil
    }
}
