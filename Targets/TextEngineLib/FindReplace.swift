import Foundation

/// Options for `TextBuffer.findAll` and `TextBuffer.replaceAll`.
public struct FindOptions: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    /// Match case exactly (default is case-insensitive).
    public static let caseSensitive = FindOptions(rawValue: 1 << 0)
    /// Only match whole words (the match must not touch other letters, digits or underscores).
    public static let wholeWord = FindOptions(rawValue: 1 << 1)
    /// Treat the query as an ICU regular expression; replacements may use `$1`-style capture groups.
    public static let regularExpression = FindOptions(rawValue: 1 << 2)
}

/// Find and replace on top of the buffer.
extension TextBuffer {
    /// All matches of `query` as scalar-offset ranges (the same unit as `insert`/`delete`), in document order.
    /// Returns an empty array for an empty query or an invalid regular expression.
    public func findAll(_ query: String, options: FindOptions = []) -> [Range<Int>] {
        guard let regex = Self.makeRegex(query, options: options) else { return [] }
        let text = content
        let utf16Count = (text as NSString).length
        let matches = regex.matches(in: text, options: [], range: NSRange(location: 0, length: utf16Count))
        guard !matches.isEmpty else { return [] }

        // Map UTF-16 offsets (what NSRegularExpression reports) to Unicode scalar offsets.
        var utf16ToScalar = [Int]()
        utf16ToScalar.reserveCapacity(utf16Count + 1)
        var scalarIndex = 0
        for scalar in text.unicodeScalars {
            utf16ToScalar.append(scalarIndex)
            if scalar.value > 0xFFFF { utf16ToScalar.append(scalarIndex) } // surrogate pair: second unit
            scalarIndex += 1
        }
        utf16ToScalar.append(scalarIndex)

        return matches.compactMap { match -> Range<Int>? in
            let start = match.range.location
            let end = start + match.range.length
            guard end < utf16ToScalar.count, match.range.length > 0 else { return nil }
            return utf16ToScalar[start]..<utf16ToScalar[end]
        }
    }

    /// Replaces every match of `query` with `replacement` as ONE undoable edit and returns the number of
    /// replacements. In regular expression mode `replacement` is a template (`$1`, `\$`); otherwise it is literal.
    @discardableResult
    public func replaceAll(_ query: String, with replacement: String, options: FindOptions = []) -> Int {
        guard let regex = Self.makeRegex(query, options: options) else { return 0 }
        let text = content
        let range = NSRange(location: 0, length: (text as NSString).length)
        let count = regex.numberOfMatches(in: text, options: [], range: range)
        guard count > 0 else { return 0 }

        let template = options.contains(.regularExpression)
            ? replacement
            : NSRegularExpression.escapedTemplate(for: replacement)
        let newText = regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: template)
        replace(range: 0..<length, with: newText)
        return count
    }

    private static func makeRegex(_ query: String, options: FindOptions) -> NSRegularExpression? {
        guard !query.isEmpty else { return nil }
        var pattern = options.contains(.regularExpression) ? query : NSRegularExpression.escapedPattern(for: query)
        if options.contains(.wholeWord) {
            pattern = "(?<![\\p{L}\\p{N}_])(?:\(pattern))(?![\\p{L}\\p{N}_])"
        }
        let flags: NSRegularExpression.Options = options.contains(.caseSensitive) ? [] : [.caseInsensitive]
        return try? NSRegularExpression(pattern: pattern, options: flags)
    }
}
