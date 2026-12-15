import Foundation

/// The text the Vim engine edits: a list of lines. The engine only uses this protocol, so a host can back it with
/// its own text storage; `VimLineBuffer` is the plain implementation.
public protocol VimBuffer: AnyObject {
    var lineCount: Int { get }
    /// The characters of line `index` (without its newline). Out of range gives an empty line.
    func line(at index: Int) -> [Character]
    func lineLength(at index: Int) -> Int
    /// The text between two positions (end exclusive); lines are joined with "\n".
    func text(from start: VimPosition, to end: VimPosition) -> String
    /// Replaces the text between two positions (end exclusive) with `text` (which may contain "\n").
    func replace(from start: VimPosition, to end: VimPosition, with text: String)
}

/// An array of lines of characters. A trailing newline of the text is remembered, not stored as an empty line.
public final class VimLineBuffer: VimBuffer {
    public private(set) var lines: [[Character]] = [[]]
    public private(set) var endsWithNewline = false

    public init(_ text: String = "") {
        setText(text)
    }

    /// The whole text.
    public var text: String {
        let joined = lines.map { String($0) }.joined(separator: "\n")
        return endsWithNewline ? joined + "\n" : joined
    }

    public func setText(_ newText: String) {
        var split = VimLineBuffer.splitLines(newText)
        if split.count > 1, newText.unicodeScalars.last == "\n" {
            split.removeLast()
            endsWithNewline = true
        } else {
            endsWithNewline = false
        }
        lines = split.isEmpty ? [[]] : split
    }

    public var lineCount: Int { lines.count }

    public func line(at index: Int) -> [Character] {
        index >= 0 && index < lines.count ? lines[index] : []
    }

    public func lineLength(at index: Int) -> Int {
        index >= 0 && index < lines.count ? lines[index].count : 0
    }

    private func clamped(_ position: VimPosition) -> VimPosition {
        if position.line < 0 { return VimPosition(0, 0) }
        if position.line >= lines.count { return VimPosition(lines.count - 1, lines[lines.count - 1].count) }
        return VimPosition(position.line, max(0, min(position.column, lines[position.line].count)))
    }

    public func text(from start: VimPosition, to end: VimPosition) -> String {
        let a = clamped(start)
        let b = clamped(end)
        if b <= a { return "" }
        if a.line == b.line { return String(lines[a.line][a.column..<b.column]) }
        var parts: [String] = [String(lines[a.line][a.column...])]
        if b.line - a.line > 1 {
            for index in (a.line + 1)..<b.line { parts.append(String(lines[index])) }
        }
        parts.append(String(lines[b.line][..<b.column]))
        return parts.joined(separator: "\n")
    }

    public func replace(from start: VimPosition, to end: VimPosition, with text: String) {
        let a = clamped(start)
        var b = clamped(end)
        if b < a { b = a }
        var inserted = VimLineBuffer.splitLines(text)
        let head = Array(lines[a.line][..<a.column])
        let tail = Array(lines[b.line][b.column...])
        inserted[0] = head + inserted[0]
        inserted[inserted.count - 1] += tail
        lines.replaceSubrange(a.line...b.line, with: inserted)
    }

    /// Splits at "\n" only (a "\r\n" pair is not one character here); always at least one line.
    static func splitLines(_ text: String) -> [[Character]] {
        var result: [[Character]] = []
        var current = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            if scalar == "\n" {
                result.append(Array(String(current)))
                current = String.UnicodeScalarView()
            } else {
                current.append(scalar)
            }
        }
        result.append(Array(String(current)))
        return result
    }
}
