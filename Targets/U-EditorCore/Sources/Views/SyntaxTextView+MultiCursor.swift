import AppKit

/// Several cursors: Add Cursor Above/Below (⌃⇧↑/↓), Select All Occurrences, ⌥-drag column selection and ⌘D.
///
/// NSTextView keeps several selections only when none is empty, so extra empty cursors live in `extraCursors` and
/// are drawn here. Typing, deleting, Return, Tab and Paste apply to every cursor as one undoable change (see
/// `MultiCursor`); the arrow keys move all cursors; Esc or a click returns to one cursor.
extension SyntaxTextView {
    /// The selection and the extra cursors, sorted and merged.
    var allCursorRanges: [NSRange] {
        MultiCursor.normalized(selectedRanges.map(\.rangeValue) + extraCursors)
    }

    var hasMultipleCursors: Bool { allCursorRanges.count > 1 }

    /// Shows `ranges` as the cursors.
    func setCursors(_ ranges: [NSRange]) {
        let sorted = MultiCursor.normalized(ranges)
        isApplyingCursors = true
        defer { isApplyingCursors = false }
        if sorted.count > 1, sorted.allSatisfy({ $0.length > 0 }) {
            setSelectedRanges(sorted.map { NSValue(range: $0) }, affinity: .downstream, stillSelecting: false)
            extraCursors = []
        } else {
            setSelectedRange(sorted.first ?? NSRange(location: 0, length: 0))
            extraCursors = Array(sorted.dropFirst())
        }
        needsDisplay = true
    }

    /// Applies a multi-cursor edit as one undoable change.
    func applyMultiCursorEdit(_ edit: MultiCursor.Edit) {
        guard !edit.replacements.isEmpty, let textStorage else { return }
        let ranges = edit.replacements.map { NSValue(range: $0.range) }
        guard shouldChangeText(inRanges: ranges, replacementStrings: edit.replacements.map(\.text)) else { return }
        isApplyingCursors = true
        textStorage.beginEditing()
        for replacement in edit.replacements.reversed() {
            textStorage.replaceCharacters(in: replacement.range, with: replacement.text)
        }
        textStorage.endEditing()
        didChangeText()
        isApplyingCursors = false
        setCursors(edit.selections)
        if let last = edit.selections.last { scrollRangeToVisible(last) }
    }

    /// Typing with several cursors; false when there is only one (the normal path handles it).
    func insertAtCursors(_ text: String) -> Bool {
        guard hasMultipleCursors, !hasMarkedText() else { return false }
        applyMultiCursorEdit(MultiCursor.insert(text, at: allCursorRanges))
        return true
    }

    func deleteAtCursors(forward: Bool) -> Bool {
        guard hasMultipleCursors else { return false }
        applyMultiCursorEdit(MultiCursor.delete(at: allCursorRanges, in: string, forward: forward))
        return true
    }

    /// Return with several cursors: a new line with the indentation of each cursor's line.
    func newlineAtCursors() -> Bool {
        guard hasMultipleCursors else { return false }
        let ns = string as NSString
        let ranges = allCursorRanges
        let texts = ranges.map { range -> String in
            let line = ns.lineRange(for: NSRange(location: range.location, length: 0))
            let before = ns.substring(with: NSRange(location: line.location, length: range.location - line.location))
            return "\n" + String(before.prefix(while: { $0 == " " || $0 == "\t" }))
        }
        applyMultiCursorEdit(MultiCursor.replacing(ranges, with: texts))
        return true
    }

    func pasteAtCursors() -> Bool {
        guard hasMultipleCursors, let text = NSPasteboard.general.string(forType: .string) else { return false }
        applyMultiCursorEdit(MultiCursor.paste(TextFileFormat.normalizedLineEndings(text), at: allCursorRanges))
        return true
    }

    func moveCursors(_ direction: MultiCursor.Direction) -> Bool {
        guard hasMultipleCursors else { return false }
        setCursors(MultiCursor.moved(allCursorRanges, direction, in: string))
        return true
    }

    /// Back to the main cursor (Esc).
    func collapseCursors() -> Bool {
        guard hasMultipleCursors else { return false }
        setCursors([selectedRange()])
        return true
    }

    func addCursor(_ direction: MultiCursor.Direction) {
        let updated = MultiCursor.addingCursor(direction, to: allCursorRanges, in: string)
        guard updated.count > allCursorRanges.count else { NSSound.beep(); return }
        setCursors(updated)
        if let edge = direction == .up ? updated.first : updated.last { scrollRangeToVisible(edge) }
    }

    /// Selects every occurrence of the selection (or of the word at the caret).
    func selectAllOccurrences() {
        let ns = string as NSString
        var selection = selectedRange()
        if selection.length == 0 { selection = LineTools.wordRange(in: ns, at: selection.location) }
        guard selection.length > 0 else { NSSound.beep(); return }
        let ranges = MultiCursor.occurrences(of: ns.substring(with: selection), in: string)
        guard !ranges.isEmpty else { return }
        setCursors(ranges)
    }

    // MARK: Moving

    override func moveLeft(_ sender: Any?) { if !moveCursors(.left) { super.moveLeft(sender) } }
    override func moveRight(_ sender: Any?) { if !moveCursors(.right) { super.moveRight(sender) } }
    override func moveUp(_ sender: Any?) { if !moveCursors(.up) { super.moveUp(sender) } }
    override func moveDown(_ sender: Any?) { if !moveCursors(.down) { super.moveDown(sender) } }

    override func deleteForward(_ sender: Any?) {
        if !deleteAtCursors(forward: true) { super.deleteForward(sender) }
    }

    /// Any selection change that doesn't come from the cursor code (a click, ⌘A, find) ends multi-cursor editing.
    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        if !isApplyingCursors, !extraCursors.isEmpty {
            extraCursors = []
            needsDisplay = true
        }
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
    }

    // MARK: Drawing

    /// The extra cursors as insertion points, extra selections highlighted.
    func drawExtraCursors() {
        guard !extraCursors.isEmpty, let layoutManager, let textContainer else { return }
        let ns = string as NSString
        let origin = textContainerOrigin
        let caretColor = (insertionPointColor as NSColor?) ?? .textColor
        for range in extraCursors {
            if range.length > 0 {
                let glyphs = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
                layoutManager.enumerateEnclosingRects(forGlyphRange: glyphs,
                                                      withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0),
                                                      in: textContainer) { rect, _ in
                    NSColor.selectedTextBackgroundColor.withAlphaComponent(0.6).setFill()
                    rect.offsetBy(dx: origin.x, dy: origin.y).fill(using: .sourceOver)
                }
                continue
            }
            var caret: NSRect
            if range.location < ns.length {
                let glyph = layoutManager.glyphIndexForCharacter(at: range.location)
                let line = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
                let x = layoutManager.location(forGlyphAt: glyph).x + line.minX
                caret = NSRect(x: x, y: line.minY, width: 1.5, height: line.height)
            } else if !layoutManager.extraLineFragmentRect.isEmpty {
                let line = layoutManager.extraLineFragmentRect
                caret = NSRect(x: line.minX + textContainer.lineFragmentPadding, y: line.minY, width: 1.5, height: line.height)
            } else if ns.length > 0 {
                let glyphs = layoutManager.glyphRange(forCharacterRange: NSRange(location: ns.length - 1, length: 1),
                                                      actualCharacterRange: nil)
                let rect = layoutManager.boundingRect(forGlyphRange: glyphs, in: textContainer)
                caret = NSRect(x: rect.maxX, y: rect.minY, width: 1.5, height: rect.height)
            } else {
                continue
            }
            caretColor.setFill()
            caret.offsetBy(dx: origin.x, dy: origin.y).fill()
        }
    }
}
