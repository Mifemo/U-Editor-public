import Foundation
#if os(macOS)
import AppKit

extension SyntaxTextView {
    /// Colors for the nesting levels of ( ) [ ] { }, repeating (Settings › Editor › Color matching brackets).
    static let bracketPairPalette: [NSColor] = [.systemOrange, .systemPurple, .systemBlue, .systemGreen]

    /// Tokens whose text may contain brackets that aren't code.
    private static let bracketSkippedTokens: Set<HighlightToken> = [.string, .comment, .regex, .escape]

    /// Colors each bracket that has a partner by its nesting level, on top of the syntax colors. Brackets in strings
    /// and comments, and all brackets of prose languages (Markdown, LaTeX, HTML, plain text), keep their color.
    func applyBracketPairColors(spans: [HighlightSpan], to storage: NSTextStorage) {
        guard options.bracketPairColors, let language = languageId?.lowercased(), !language.isEmpty,
              !Self.isProseLanguage(language) else { return }
        let text = storage.string as NSString
        let skipped = spans.filter { Self.bracketSkippedTokens.contains($0.token) }.map { $0.range }
        let palette = Self.bracketPairPalette
        for bracket in BracketPairs.brackets(in: text, skipping: skipped) {
            storage.addAttribute(.foregroundColor, value: palette[bracket.depth % palette.count],
                                 range: NSRange(location: bracket.location, length: 1))
        }
    }

    /// Markdown, LaTeX, markup and plain text: brackets there are punctuation, not structure.
    static func isProseLanguage(_ language: String) -> Bool {
        HighlightEngine.markdownLanguages.contains(language) || HighlightEngine.latexLanguages.contains(language)
            || HighlightEngine.markupLanguages.contains(language) || HighlightEngine.plainLanguages.contains(language)
    }
}
#endif
