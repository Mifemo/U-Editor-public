import Foundation
#if os(macOS)
import AppKit

extension SyntaxTextView {
    static let bracketPairs: [unichar: unichar] = [40: 41, 91: 93, 123: 125]   // ( ) [ ] { }
    static let closingBrackets: [unichar: unichar] = [41: 40, 93: 91, 125: 123]
    /// How far the search for a partner bracket goes (keeps huge files responsive).
    static let bracketSearchLimit = 50_000

    /// Highlights the bracket next to the caret and its partner (cleared while text is selected).
    func updateBracketHighlight() {
        guard let layoutManager else { return }
        for range in bracketHighlightRanges where NSMaxRange(range) <= (string as NSString).length {
            layoutManager.removeTemporaryAttribute(.backgroundColor, forCharacterRange: range)
        }
        bracketHighlightRanges = []
        let selection = selectedRange()
        guard selection.length == 0,
              let pair = Self.matchingBracket(in: string as NSString, caret: selection.location) else { return }
        let color = NSColor(theme.textColor).withAlphaComponent(0.18)
        for location in [pair.0, pair.1] {
            let range = NSRange(location: location, length: 1)
            layoutManager.addTemporaryAttribute(.backgroundColor, value: color, forCharacterRange: range)
            bracketHighlightRanges.append(range)
        }
    }

    /// The bracket just before or after `caret` and its partner (UTF-16 offsets), if both exist.
    static func matchingBracket(in text: NSString, caret: Int) -> (Int, Int)? {
        let length = text.length
        var candidates: [Int] = []
        if caret > 0, caret <= length { candidates.append(caret - 1) }
        if caret < length { candidates.append(caret) }
        for index in candidates {
            let character = text.character(at: index)
            if let closer = bracketPairs[character] {
                if let partner = scan(text, from: index + 1, step: 1, open: character, close: closer) {
                    return (index, partner)
                }
            } else if let opener = closingBrackets[character] {
                if let partner = scan(text, from: index - 1, step: -1, open: character, close: opener) {
                    return (index, partner)
                }
            }
        }
        return nil
    }

    /// Walks from `start` in `step` direction counting nesting; `open` is the bracket we started at, `close` its
    /// partner.
    private static func scan(_ text: NSString, from start: Int, step: Int, open: unichar, close: unichar) -> Int? {
        var depth = 0
        var index = start
        var visited = 0
        while index >= 0, index < text.length, visited < bracketSearchLimit {
            let character = text.character(at: index)
            if character == open {
                depth += 1
            } else if character == close {
                if depth == 0 { return index }
                depth -= 1
            }
            index += step
            visited += 1
        }
        return nil
    }
}
#endif
