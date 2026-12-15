import Foundation

/// Bracket pair colorization: finds every ( ) [ ] { } that has a partner and tells how deeply it is nested, so a
/// bracket and its partner get the same color.
enum BracketPairs {
    /// One bracket: where it is (UTF-16 offset) and its nesting level (0 = outermost; a pair shares the level).
    struct Bracket: Equatable, Sendable {
        let location: Int
        let depth: Int
    }

    /// Texts longer than this are left uncolored (keeps highlighting fast in huge files).
    static let maximumLength = 400_000

    /// The brackets of `text` that have a partner, in text order. Brackets inside `skipped` ranges (strings,
    /// comments) are ignored, and so are a closing bracket that doesn't fit the open one and openers never closed.
    static func brackets(in text: NSString, skipping skipped: [NSRange] = []) -> [Bracket] {
        let length = text.length
        guard length > 0, length <= maximumLength else { return [] }
        let ranges = skipped.filter { $0.length > 0 }.sorted { $0.location < $1.location }
        var skipIndex = 0
        var index = 0
        var pending: [(character: unichar, resultIndex: Int)] = []
        var result: [Bracket] = []
        while index < length {
            while skipIndex < ranges.count, NSMaxRange(ranges[skipIndex]) <= index { skipIndex += 1 }
            if skipIndex < ranges.count, ranges[skipIndex].location <= index {
                index = NSMaxRange(ranges[skipIndex])
                continue
            }
            let character = text.character(at: index)
            switch character {
            case 40, 91, 123:   // ( [ {
                pending.append((character: character, resultIndex: result.count))
                result.append(Bracket(location: index, depth: pending.count - 1))
            case 41, 93, 125:   // ) ] }
                if let top = pending.last, partner(of: top.character) == character {
                    pending.removeLast()
                    result.append(Bracket(location: index, depth: pending.count))
                }
            default:
                break
            }
            index += 1
        }
        guard !pending.isEmpty else { return result }
        let unmatched = Set(pending.map { $0.resultIndex })
        return result.enumerated().filter { !unmatched.contains($0.offset) }.map { $0.element }
    }

    /// The closing bracket for an opening one.
    private static func partner(of opener: unichar) -> unichar {
        switch opener {
        case 40: return 41
        case 91: return 93
        default: return 125
        }
    }
}
