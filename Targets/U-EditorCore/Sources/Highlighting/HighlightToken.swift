import Foundation

/// What a highlighted piece of text is. Highlighters (tree-sitter, regex, prose) produce `HighlightSpan`s;
/// `HighlightEngine` maps the tokens to the theme's colors and fonts.
enum HighlightToken: String, CaseIterable, Sendable {
    // Code
    case keyword, string, comment, number, function, type, constant, property, variable, builtin
    case `operator`, punctuation, attribute, tag, escape, label, regex, preprocessor
    // Prose: Markdown, LaTeX, HTML
    case heading1, heading2, heading3, heading4, heading5, heading6
    case strong, emphasis, strongEmphasis, highlight, strikethrough, codeSpan, codeBlock, link, url, quote, listMarker
    case math, command, environment, rule, frontMatter, todo
}

/// A token over a UTF-16 range of the text.
struct HighlightSpan: Equatable, Sendable {
    var range: NSRange
    var token: HighlightToken

    init(_ range: NSRange, _ token: HighlightToken) {
        self.range = range
        self.token = token
    }
}
