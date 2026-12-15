import Foundation

/// Conversions between the engine's (line, character) positions and the UTF-16 offsets of a text view, and the
/// smallest replacement that turns one text into another. The host uses them to apply the engine's changes to its
/// text storage as one edit.
public enum VimTextMap {
    private static let newline: UInt8 = 10

    /// The UTF-16 offset of `position` in `text`; a column past the end of the line gives the line end, a line past
    /// the end the text end.
    public static func utf16Offset(of position: VimPosition, in text: String) -> Int {
        guard let lineStart = lineStartIndex(of: position.line, in: text) else { return text.utf16.count }
        let lineEnd = text[lineStart...].firstIndex(of: "\n") ?? text.endIndex
        var index = lineStart
        var remaining = max(0, position.column)
        while remaining > 0 && index < lineEnd {
            index = text.index(after: index)
            remaining -= 1
        }
        return text.utf16.distance(from: text.utf16.startIndex, to: min(index, lineEnd))
    }

    /// The position of a UTF-16 offset (clamped to the text).
    public static func position(ofUTF16Offset offset: Int, in text: String) -> VimPosition {
        let total = text.utf16.count
        let clamped = max(0, min(offset, total))
        if clamped == 0 { return VimPosition(line: 0, column: 0) }
        // Lines are counted over the UTF-16 units (fast); only the line itself is walked by characters.
        var line = 0
        var lineStart = 0
        var index = 0
        for unit in text.utf16 {
            if index >= clamped { break }
            if unit == 10 {
                line += 1
                lineStart = index + 1
            }
            index += 1
        }
        let startUTF16 = text.utf16.index(text.utf16.startIndex, offsetBy: lineStart)
        let targetUTF16 = text.utf16.index(text.utf16.startIndex, offsetBy: clamped)
        guard let start = startUTF16.samePosition(in: text) else { return VimPosition(line: line, column: 0) }
        guard let target = targetUTF16.samePosition(in: text) else {
            // In the middle of a character: the position of the character.
            return position(ofUTF16Offset: clamped - 1, in: text)
        }
        return VimPosition(line: line, column: text.distance(from: start, to: target))
    }

    /// The first index of line `line`, or nil when the text has fewer lines.
    static func lineStartIndex(of line: Int, in text: String) -> String.Index? {
        if line <= 0 { return text.startIndex }
        var remaining = line
        var offset = 0
        var found: Int?
        for byte in text.utf8 {
            offset += 1
            if byte == newline {
                remaining -= 1
                if remaining == 0 {
                    found = offset
                    break
                }
            }
        }
        guard let utf8Offset = found else { return nil }
        return text.utf8.index(text.utf8.startIndex, offsetBy: utf8Offset)
    }

    /// The smallest single replacement (a UTF-16 range of `old` and its new text) that turns `old` into `new`;
    /// nil when they are equal.
    public static func replacement(from old: String, to new: String) -> (range: NSRange, text: String)? {
        if old == new { return nil }
        let a = Array(old.utf16)
        let b = Array(new.utf16)
        var prefix = 0
        let limit = min(a.count, b.count)
        while prefix < limit && a[prefix] == b[prefix] { prefix += 1 }
        // Never split a surrogate pair.
        if prefix > 0, UTF16.isLeadSurrogate(a[prefix - 1]) { prefix -= 1 }
        var suffix = 0
        while suffix < limit - prefix && a[a.count - 1 - suffix] == b[b.count - 1 - suffix] { suffix += 1 }
        if suffix > 0, UTF16.isTrailSurrogate(a[a.count - suffix]) { suffix -= 1 }
        let removedLength = a.count - prefix - suffix
        let inserted = String(decoding: b[prefix..<(b.count - suffix)], as: UTF16.self)
        return (NSRange(location: prefix, length: removedLength), inserted)
    }
}
