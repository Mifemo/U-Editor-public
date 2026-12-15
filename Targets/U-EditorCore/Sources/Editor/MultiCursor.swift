import Foundation

/// Editing with several cursors (Add Cursor Above/Below, ⌥-drag column selection, Select All Occurrences): pure
/// functions that turn the cursors and a typing action into replacements plus the cursors afterwards. All ranges are
/// UTF-16 (`NSRange`).
enum MultiCursor {
    struct Edit: Equatable {
        struct Replacement: Equatable {
            var range: NSRange
            var text: String
        }

        /// In the original text, ascending and non-overlapping.
        var replacements: [Replacement]
        /// The cursors in the new text.
        var selections: [NSRange]
    }

    enum Direction { case up, down, left, right }

    /// `ranges` sorted, with overlapping or touching non-empty ranges merged and duplicates removed.
    static func normalized(_ ranges: [NSRange]) -> [NSRange] {
        var result: [NSRange] = []
        for range in ranges.sorted(by: { ($0.location, $0.length) < ($1.location, $1.length) }) {
            if let last = result.last,
               range.location < NSMaxRange(last) || (range.location == last.location && range.length == last.length)
                || (range.location == NSMaxRange(last) && range.length == 0 && last.length == 0) {
                result[result.count - 1] = NSUnionRange(last, range)
            } else {
                result.append(range)
            }
        }
        return result
    }

    /// Replaces every range with the text at the same index (or `texts[0]` for all); each cursor ends after its text.
    static func replacing(_ ranges: [NSRange], with texts: [String]) -> Edit {
        let sorted = normalized(ranges)
        var replacements: [Edit.Replacement] = []
        var selections: [NSRange] = []
        var offset = 0
        for (index, range) in sorted.enumerated() {
            let text = texts.count == sorted.count ? texts[index] : (texts.first ?? "")
            let length = (text as NSString).length
            replacements.append(.init(range: range, text: text))
            selections.append(NSRange(location: range.location + offset + length, length: 0))
            offset += length - range.length
        }
        return Edit(replacements: replacements, selections: selections)
    }

    /// Typing `text` at every cursor.
    static func insert(_ text: String, at ranges: [NSRange]) -> Edit {
        replacing(ranges, with: [text])
    }

    /// Paste: one line per cursor when the clipboard has exactly as many lines as there are cursors, else the whole
    /// text at every cursor.
    static func paste(_ text: String, at ranges: [NSRange]) -> Edit {
        let count = normalized(ranges).count
        var lines = text.components(separatedBy: "\n")
        if lines.count == count + 1, lines.last == "" { lines.removeLast() }
        return replacing(ranges, with: lines.count == count && count > 1 ? lines : [text])
    }

    /// Delete (⌫ forward = false) or Forward Delete: selections are deleted, empty cursors take one character.
    static func delete(at ranges: [NSRange], in text: String, forward: Bool) -> Edit {
        let ns = text as NSString
        let expanded = ranges.map { range -> NSRange in
            guard range.length == 0 else { return range }
            if forward {
                guard range.location < ns.length else { return range }
                return ns.rangeOfComposedCharacterSequence(at: range.location)
            }
            guard range.location > 0 else { return range }
            return ns.rangeOfComposedCharacterSequence(at: range.location - 1)
        }
        let merged = normalized(expanded)
        var edit = replacing(merged, with: [""])
        edit.selections = normalized(edit.selections)
        return edit
    }

    /// The cursors with one more on the line above the first (or below the last) cursor, in the same column.
    static func addingCursor(_ direction: Direction, to ranges: [NSRange], in text: String) -> [NSRange] {
        let ns = text as NSString
        let sorted = normalized(ranges)
        guard let anchor = direction == .up ? sorted.first : sorted.last else { return ranges }
        let location = direction == .up ? anchor.location : NSMaxRange(anchor)
        guard let target = verticalMove(from: location, direction == .up ? -1 : 1, in: ns) else { return sorted }
        return normalized(sorted + [NSRange(location: target, length: 0)])
    }

    /// Moves every cursor one character or line; selections collapse to their start (left/up) or end (right/down).
    static func moved(_ ranges: [NSRange], _ direction: Direction, in text: String) -> [NSRange] {
        let ns = text as NSString
        let moved = ranges.map { range -> NSRange in
            switch direction {
            case .left:
                if range.length > 0 { return NSRange(location: range.location, length: 0) }
                guard range.location > 0 else { return range }
                return NSRange(location: ns.rangeOfComposedCharacterSequence(at: range.location - 1).location, length: 0)
            case .right:
                if range.length > 0 { return NSRange(location: NSMaxRange(range), length: 0) }
                guard range.location < ns.length else { return range }
                return NSRange(location: NSMaxRange(ns.rangeOfComposedCharacterSequence(at: range.location)), length: 0)
            case .up, .down:
                let from = direction == .up ? range.location : NSMaxRange(range)
                let target = verticalMove(from: from, direction == .up ? -1 : 1, in: ns)
                    ?? (direction == .up ? 0 : ns.length)
                return NSRange(location: target, length: 0)
            }
        }
        return normalized(moved)
    }

    /// Every occurrence of `needle` (case-sensitive), for Select All Occurrences.
    static func occurrences(of needle: String, in text: String) -> [NSRange] {
        guard !needle.isEmpty else { return [] }
        let ns = text as NSString
        var result: [NSRange] = []
        var search = NSRange(location: 0, length: ns.length)
        while true {
            let found = ns.range(of: needle, options: [.literal], range: search)
            guard found.location != NSNotFound else { break }
            result.append(found)
            let next = NSMaxRange(found)
            guard next < ns.length else { break }
            search = NSRange(location: next, length: ns.length - next)
        }
        return result
    }

    /// The location on the line `delta` lines away in the same UTF-16 column (clamped to the line's end).
    private static func verticalMove(from location: Int, _ delta: Int, in ns: NSString) -> Int? {
        let line = ns.lineRange(for: NSRange(location: min(location, ns.length), length: 0))
        let column = location - line.location
        let targetLine: NSRange
        if delta < 0 {
            guard line.location > 0 else { return nil }
            targetLine = ns.lineRange(for: NSRange(location: line.location - 1, length: 0))
        } else {
            let nextStart = NSMaxRange(line)
            if nextStart >= ns.length {
                // Only the empty line after a final newline is below.
                if nextStart == ns.length, line.length > 0, ns.character(at: nextStart - 1) == 10 { return ns.length }
                return nil
            }
            targetLine = ns.lineRange(for: NSRange(location: nextStart, length: 0))
        }
        var contentLength = targetLine.length
        let end = NSMaxRange(targetLine)
        if contentLength > 0, end <= ns.length, ns.character(at: end - 1) == 10 { contentLength -= 1 }
        if contentLength > 0, ns.character(at: targetLine.location + contentLength - 1) == 13 { contentLength -= 1 }
        return targetLine.location + min(column, contentLength)
    }
}
