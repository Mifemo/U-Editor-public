import Foundation
#if os(macOS)
import AppKit
#endif

/// Settings › Editor › Syntax highlighting.
enum SyntaxEngine: String, CaseIterable, Identifiable, Sendable {
    /// Tree-sitter where a grammar exists, the lexer everywhere else.
    case automatic
    /// Prefer tree-sitter (same as automatic; languages without a grammar still use the lexer).
    case treeSitter
    /// Only the lexer (fastest; never parses).
    case regex

    var id: String { rawValue }
    var title: String {
        switch self {
        case .automatic: return "Automatic (tree-sitter + lexer)"
        case .treeSitter: return "Tree-sitter where available"
        case .regex: return "Lexer only"
        }
    }
}

/// Combines the highlighters: tree-sitter for its 17 grammars (exact structure), the lexer for every other language
/// (and for TODO markers in comments), and the prose highlighters for Markdown, LaTeX and HTML/XML — with the code
/// blocks inside Markdown highlighted in their own language.
enum HighlightEngine {
    static let markdownLanguages: Set<String> = ["markdown", "md", "mdown", "mkd", "mdx"]
    static let latexLanguages: Set<String> = ["latex", "tex", "bib", "bibtex"]
    static let markupLanguages: Set<String> = ["html", "htm", "xhtml", "xml", "svg", "plist", "xsd", "xsl", "vue"]
    static let plainLanguages: Set<String> = ["text", "plain", "plaintext", "txt", "log", "output", "mermaid"]

    static func spans(for text: String, languageId: String?, engine: SyntaxEngine = .automatic) -> [HighlightSpan] {
        let language = languageId?.lowercased() ?? ""
        if language.isEmpty || plainLanguages.contains(language) { return [] }
        if markdownLanguages.contains(language) {
            // Code blocks in their own language (Markdown, LaTeX and HTML blocks included).
            return ProseHighlighter.markdown(text) { code, fenceLanguage in
                spans(for: code, languageId: normalizedFenceLanguage(fenceLanguage), engine: engine)
            }
        }
        if latexLanguages.contains(language) {
            return ProseHighlighter.latex(text)
        }
        if markupLanguages.contains(language) {
            // <script> and <style> contents as JavaScript and CSS.
            return ProseHighlighter.html(text) { code, embeddedLanguage in
                codeSpans(for: code, language: embeddedLanguage, engine: engine)
            }
        }
        return codeSpans(for: text, language: language, engine: engine)
    }

    /// Code: tree-sitter when it can (plus the lexer's TODO markers), otherwise the lexer.
    static func codeSpans(for text: String, language: String, engine: SyntaxEngine) -> [HighlightSpan] {
        guard !language.isEmpty else { return [] }
        if engine != .regex, TreeSitterHighlighter.languageName(for: language) != nil,
           let parsed = TreeSitterHighlighter.shared.spans(for: text, languageId: language) {
            let todos = CodeHighlighter.spans(for: text, languageId: language).filter { $0.token == .todo }
            return parsed + todos
        }
        return CodeHighlighter.spans(for: text, languageId: language)
    }

    /// "py" → "python", "js" → "javascript", "c++" → "cpp" … for fenced code blocks.
    static func normalizedFenceLanguage(_ raw: String) -> String {
        let word = raw.trimmingCharacters(in: .whitespaces).lowercased()
            .split(whereSeparator: { $0 == " " || $0 == "{" || $0 == "," }).first.map(String.init) ?? ""
        switch word {
        case "py", "python3": return "python"
        case "js", "node", "mjs", "cjs": return "javascript"
        case "ts": return "typescript"
        case "sh", "shell", "zsh", "console": return "bash"
        case "c++", "cc", "cxx", "hpp": return "cpp"
        case "cs", "c#": return "csharp"
        case "objective-c", "objectivec", "m", "mm": return "objc"
        case "rs": return "rust"
        case "rb": return "ruby"
        case "kt", "kts": return "kotlin"
        case "yml": return "yaml"
        case "golang": return "go"
        case "f90", "f95", "f": return "fortran"
        case "pas": return "pascal"
        default: return word
        }
    }
}

#if os(macOS)
/// How tokens look: colors from the editor theme (plus derived ones for tokens the theme has no color for) and font
/// traits for prose (headings, bold, italic).
struct HighlightStyle {
    let theme: Theme
    let font: NSFont
    /// Larger fonts for Markdown/LaTeX headings.
    var scaledHeadings = true

    private var text: NSColor { NSColor(theme.textColor) }
    private var keyword: NSColor { NSColor(theme.keywordColor) }
    private var string: NSColor { NSColor(theme.stringColor) }
    private var comment: NSColor { NSColor(theme.commentColor) }
    private var number: NSColor { NSColor(theme.numberColor) }
    private var type: NSColor { NSColor(theme.typeColor) }
    private var isDark: Bool {
        let rgb = NSColor(theme.backgroundColor).usingColorSpace(.sRGB)
        return (rgb?.brightnessComponent ?? 1) < 0.5
    }
    private var function: NSColor {
        isDark ? NSColor(srgbRed: 0.40, green: 0.82, blue: 0.86, alpha: 1) : NSColor(srgbRed: 0.10, green: 0.45, blue: 0.55, alpha: 1)
    }
    private var property: NSColor {
        isDark ? NSColor(srgbRed: 0.55, green: 0.78, blue: 0.95, alpha: 1) : NSColor(srgbRed: 0.18, green: 0.38, blue: 0.62, alpha: 1)
    }
    private var attribute: NSColor {
        isDark ? NSColor(srgbRed: 0.85, green: 0.62, blue: 0.95, alpha: 1) : NSColor(srgbRed: 0.50, green: 0.25, blue: 0.65, alpha: 1)
    }
    private var preprocessor: NSColor {
        isDark ? NSColor(srgbRed: 0.98, green: 0.62, blue: 0.40, alpha: 1) : NSColor(srgbRed: 0.62, green: 0.32, blue: 0.08, alpha: 1)
    }
    private var link: NSColor { NSColor.linkColor }

    /// Attributes to add for `token` (on top of the base attributes).
    func attributes(for token: HighlightToken) -> [NSAttributedString.Key: Any] {
        switch token {
        case .keyword: return [.foregroundColor: keyword]
        case .string, .regex: return [.foregroundColor: string]
        case .comment: return [.foregroundColor: comment]
        case .number: return [.foregroundColor: number]
        case .type: return [.foregroundColor: type]
        case .function: return [.foregroundColor: function]
        case .property: return [.foregroundColor: property]
        case .constant, .escape: return [.foregroundColor: number]
        case .builtin, .tag: return [.foregroundColor: keyword]
        case .variable: return [:]
        case .operator, .punctuation: return [.foregroundColor: text.withAlphaComponent(0.72)]
        case .attribute: return [.foregroundColor: attribute]
        case .label: return [.foregroundColor: type]
        case .preprocessor: return [.foregroundColor: preprocessor]
        case .heading1, .heading2, .heading3, .heading4, .heading5, .heading6:
            return [.foregroundColor: keyword, .font: headingFont(for: token)]
        case .strong: return [.font: converted(font, .boldFontMask)]
        case .emphasis: return [.font: converted(font, .italicFontMask)]
        case .strongEmphasis: return [.font: converted(converted(font, .boldFontMask), .italicFontMask)]
        case .highlight: return [.backgroundColor: NSColor.systemYellow.withAlphaComponent(isDark ? 0.28 : 0.35)]
        case .strikethrough:
            return [.strikethroughStyle: NSUnderlineStyle.single.rawValue, .foregroundColor: text.withAlphaComponent(0.6)]
        case .codeSpan, .codeBlock:
            return [.foregroundColor: string, .backgroundColor: text.withAlphaComponent(0.06)]
        case .link: return [.foregroundColor: link]
        case .url: return [.foregroundColor: link.withAlphaComponent(0.75), .underlineStyle: NSUnderlineStyle.single.rawValue]
        case .quote: return [.foregroundColor: comment, .font: converted(font, .italicFontMask)]
        case .listMarker: return [.foregroundColor: number, .font: converted(font, .boldFontMask)]
        case .math: return [.foregroundColor: type]
        case .command: return [.foregroundColor: keyword]
        case .environment: return [.foregroundColor: type, .font: converted(font, .boldFontMask)]
        case .rule, .frontMatter: return [.foregroundColor: comment]
        case .todo: return [.foregroundColor: NSColor.systemOrange, .font: converted(font, .boldFontMask)]
        }
    }

    private func headingFont(for token: HighlightToken) -> NSFont {
        let scale: CGFloat
        switch token {
        case .heading1: scale = 1.5
        case .heading2: scale = 1.3
        case .heading3: scale = 1.18
        case .heading4: scale = 1.08
        default: scale = 1
        }
        let sized = scaledHeadings ? (NSFont(descriptor: font.fontDescriptor, size: font.pointSize * scale) ?? font) : font
        return converted(sized, .boldFontMask)
    }

    private func converted(_ font: NSFont, _ trait: NSFontTraitMask) -> NSFont {
        NSFontManager.shared.convert(font, toHaveTrait: trait)
    }

    /// Applies `spans` in order (later spans override earlier ones) to `storage`.
    func apply(_ spans: [HighlightSpan], to storage: NSTextStorage) {
        let length = storage.length
        var cache: [HighlightToken: [NSAttributedString.Key: Any]] = [:]
        for span in spans {
            guard span.range.location >= 0, span.range.length > 0, NSMaxRange(span.range) <= length else { continue }
            let attributes: [NSAttributedString.Key: Any]
            if let cached = cache[span.token] {
                attributes = cached
            } else {
                attributes = self.attributes(for: span.token)
                cache[span.token] = attributes
            }
            if !attributes.isEmpty { storage.addAttributes(attributes, range: span.range) }
        }
    }
}
#endif
