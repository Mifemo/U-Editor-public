import Foundation

/// Pure helpers for the editor's guides: column rulers, indentation levels and trailing whitespace.
enum EditorGuides {
    /// "80, 120" → [80, 120] (invalid or duplicate entries are dropped).
    static func rulerColumns(from text: String) -> [Int] {
        var seen = Set<Int>()
        return text.split(whereSeparator: { $0 == "," || $0 == " " || $0 == ";" })
            .compactMap { Int($0) }
            .filter { $0 > 0 && $0 <= 1000 && seen.insert($0).inserted }
            .sorted()
    }

    /// The width of a line's leading whitespace in columns (a tab reaches the next multiple of `tabWidth`), or nil for
    /// a blank line.
    static func indentColumns(of line: String, tabWidth: Int) -> Int? {
        var columns = 0
        for char in line {
            switch char {
            case " ": columns += 1
            case "\t": columns += tabWidth - columns % max(1, tabWidth)
            case "\n", "\r": return nil
            default: return columns
            }
        }
        return nil
    }

    /// Indentation of every line for the guides: blank lines take the smaller indentation of the nearest non-blank
    /// lines above and below, so guides run through empty lines inside a block.
    static func guideIndents(for lines: [String], tabWidth: Int) -> [Int] {
        let raw = lines.map { indentColumns(of: $0, tabWidth: tabWidth) }
        var result = [Int](repeating: 0, count: raw.count)
        var previous = 0
        for index in raw.indices {
            if let value = raw[index] {
                result[index] = value
                previous = value
            } else {
                let next = raw[(index + 1)...].lazy.compactMap { $0 }.first ?? 0
                result[index] = min(previous, next)
            }
        }
        return result
    }

    /// The UTF-16 range of the spaces and tabs at the end of `line` (without its line break), or nil.
    static func trailingWhitespace(in line: NSString) -> NSRange? {
        var end = line.length
        while end > 0, line.character(at: end - 1) == 10 || line.character(at: end - 1) == 13 { end -= 1 }
        var start = end
        while start > 0, line.character(at: start - 1) == 32 || line.character(at: start - 1) == 9 { start -= 1 }
        return start < end ? NSRange(location: start, length: end - start) : nil
    }
}
