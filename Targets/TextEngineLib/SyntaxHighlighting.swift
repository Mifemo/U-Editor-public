import Foundation

// MARK: - Languages

/// Languages the `SyntaxHighlighter` understands.
public enum SupportedLanguage: String, CaseIterable, Sendable {
    case swift, python, javascript, typescript, json, markdown, yaml, html, css
    case c, cpp, java, go, rust, ruby, shell

    /// Maps a file extension (without dot, case-insensitive) to a language, or nil if unknown.
    public static func fromFileExtension(_ fileExtension: String) -> SupportedLanguage? {
        switch fileExtension.lowercased() {
        case "swift": return .swift
        case "py", "pyw": return .python
        case "js", "mjs", "cjs", "jsx": return .javascript
        case "ts", "tsx": return .typescript
        case "json", "jsonc": return .json
        case "md", "markdown": return .markdown
        case "yml", "yaml": return .yaml
        case "html", "htm", "xml": return .html
        case "css": return .css
        case "c", "h": return .c
        case "cc", "cpp", "cxx", "hpp", "hh", "mm": return .cpp
        case "java": return .java
        case "go": return .go
        case "rs": return .rust
        case "rb": return .ruby
        case "sh", "bash", "zsh": return .shell
        default: return nil
        }
    }
}

// MARK: - Highlight types and colors

/// A simple 8-bit RGB color, independent of AppKit/UIKit.
public struct RGBColor: Sendable, Equatable {
    public let red: Int
    public let green: Int
    public let blue: Int

    public init(red: Int, green: Int, blue: Int) {
        self.red = max(0, min(255, red))
        self.green = max(0, min(255, green))
        self.blue = max(0, min(255, blue))
    }
}

/// The token categories produced by the highlighter.
public enum SyntaxHighlightType: String, CaseIterable, Sendable {
    case keyword, string, comment, number, type, function, property
    case heading, emphasis, link, code

    /// Color to use on a light background.
    public func lightModeColor() -> RGBColor {
        switch self {
        case .keyword: return RGBColor(red: 155, green: 35, blue: 147)
        case .string: return RGBColor(red: 196, green: 26, blue: 22)
        case .comment: return RGBColor(red: 93, green: 108, blue: 121)
        case .number: return RGBColor(red: 28, green: 0, blue: 207)
        case .type: return RGBColor(red: 11, green: 79, blue: 121)
        case .function: return RGBColor(red: 50, green: 109, blue: 116)
        case .property: return RGBColor(red: 15, green: 104, blue: 160)
        case .heading: return RGBColor(red: 0, green: 0, blue: 0)
        case .emphasis: return RGBColor(red: 100, green: 56, blue: 32)
        case .link: return RGBColor(red: 14, green: 14, blue: 255)
        case .code: return RGBColor(red: 120, green: 72, blue: 0)
        }
    }

    /// Color to use on a dark background.
    public func darkModeColor() -> RGBColor {
        switch self {
        case .keyword: return RGBColor(red: 252, green: 95, blue: 163)
        case .string: return RGBColor(red: 252, green: 106, blue: 93)
        case .comment: return RGBColor(red: 127, green: 140, blue: 152)
        case .number: return RGBColor(red: 208, green: 191, blue: 105)
        case .type: return RGBColor(red: 93, green: 216, blue: 255)
        case .function: return RGBColor(red: 103, green: 183, blue: 164)
        case .property: return RGBColor(red: 65, green: 161, blue: 192)
        case .heading: return RGBColor(red: 255, green: 255, blue: 255)
        case .emphasis: return RGBColor(red: 217, green: 186, blue: 140)
        case .link: return RGBColor(red: 77, green: 163, blue: 255)
        case .code: return RGBColor(red: 255, green: 161, blue: 79)
        }
    }
}

/// One highlighted span. `range` is a UTF-16 `NSRange`, ready for `NSTextStorage` / `NSAttributedString`.
public struct SyntaxHighlight: Sendable, Equatable {
    public let range: NSRange
    public let type: SyntaxHighlightType
    public let color: RGBColor
}

// MARK: - Highlighter

/// Regex-based, language-aware highlighter.
///
/// Rules are applied in priority order (comments and strings first); a span claimed by an earlier rule is
/// never re-highlighted by a later one, so keywords inside strings or comments stay plain. The result is
/// sorted by location. This is a lexical approximation, not a parser: it does not understand nesting,
/// string interpolation or context-sensitive keywords.
public actor SyntaxHighlighter {
    /// One highlighting rule: a compiled regex, the token type it produces and which capture group to color.
    private struct Rule {
        let regex: NSRegularExpression
        let type: SyntaxHighlightType
        let group: Int
    }

    public let language: SupportedLanguage
    public private(set) var isDarkMode: Bool
    private let rules: [Rule]

    public init(language: SupportedLanguage, isDarkMode: Bool = false) {
        self.language = language
        self.isDarkMode = isDarkMode
        self.rules = Self.makeRules(for: language)
    }

    public func setDarkMode(_ enabled: Bool) {
        isDarkMode = enabled
    }

    /// Returns all highlights for `content`, sorted by start position and never overlapping.
    public func highlight(content: String) -> [SyntaxHighlight] {
        let text = content as NSString
        let fullRange = NSRange(location: 0, length: text.length)
        guard fullRange.length > 0 else { return [] }

        var claimed = [Bool](repeating: false, count: fullRange.length)
        var result: [SyntaxHighlight] = []

        for rule in rules {
            rule.regex.enumerateMatches(in: content, options: [], range: fullRange) { match, _, _ in
                guard let match else { return }
                let range = match.range(at: rule.group)
                guard range.location != NSNotFound, range.length > 0 else { return }
                let end = range.location + range.length
                guard !claimed[range.location..<end].contains(true) else { return }
                for index in range.location..<end { claimed[index] = true }
                let color = isDarkMode ? rule.type.darkModeColor() : rule.type.lightModeColor()
                result.append(SyntaxHighlight(range: range, type: rule.type, color: color))
            }
        }

        result.sort { $0.range.location < $1.range.location }
        return result
    }

    // MARK: Rule tables

    private static func makeRules(for language: SupportedLanguage) -> [Rule] {
        var specs: [(pattern: String, type: SyntaxHighlightType, options: NSRegularExpression.Options, group: Int)] = []

        func add(_ pattern: String, _ type: SyntaxHighlightType,
                 options: NSRegularExpression.Options = [], group: Int = 0) {
            specs.append((pattern, type, options, group))
        }

        let doubleQuoted = #""(?:[^"\\\n]|\\.)*""#
        let singleQuoted = #"'(?:[^'\\\n]|\\.)*'"#
        let number = #"\b(?:0[xX][0-9A-Fa-f_]+|0[bB][01_]+|\d[\d_]*(?:\.\d+)?(?:[eE][+-]?\d+)?)\b"#
        let blockComment = #"/\*.*?\*/"#
        let lineComment = #"//[^\n]*"#
        let hashComment = #"#[^\n]*"#
        let typeName = #"\b[A-Z][A-Za-z0-9_]*\b"#
        let call = #"\b[A-Za-z_][A-Za-z0-9_]*(?=\()"#

        func keywords(_ words: [String]) -> String { #"\b(?:"# + words.joined(separator: "|") + #")\b"# }

        switch language {
        case .markdown:
            add("```.*?```", .code, options: [.dotMatchesLineSeparators])
            add("^#{1,6}[ \\t].*$", .heading, options: [.anchorsMatchLines])
            add("`[^`\\n]+`", .code)
            add(#"\[[^\]\n]+\]\([^)\n]+\)"#, .link)
            add(#"\*\*[^*\n]+\*\*"#, .emphasis)
            add(#"__[^_\n]+__"#, .emphasis)
            add(#"(?<![*\w])\*[^*\n]+\*(?!\w)"#, .emphasis)

        case .json:
            add(#""(?:[^"\\\n]|\\.)*"(?=\s*:)"#, .property)
            add(doubleQuoted, .string)
            add(#"-?\b\d+(?:\.\d+)?(?:[eE][+-]?\d+)?\b"#, .number)
            add(keywords(["true", "false", "null"]), .keyword)

        case .yaml:
            add(hashComment, .comment)
            add(doubleQuoted, .string)
            add(singleQuoted, .string)
            add("^\\s*-?\\s*([A-Za-z0-9_.\\-]+)(?=\\s*:)", .property, options: [.anchorsMatchLines], group: 1)
            add(number, .number)
            add(keywords(["true", "false", "null", "yes", "no"]), .keyword)

        case .html:
            add("<!--.*?-->", .comment, options: [.dotMatchesLineSeparators])
            add(doubleQuoted, .string)
            add(singleQuoted, .string)
            add("</?([A-Za-z][A-Za-z0-9\\-]*)", .keyword, group: 1)
            add("\\b([A-Za-z\\-]+)(?==)", .property, group: 1)

        case .css:
            add(blockComment, .comment, options: [.dotMatchesLineSeparators])
            add(doubleQuoted, .string)
            add(singleQuoted, .string)
            add("([a-zA-Z\\-]+)(?=\\s*:)", .property, group: 1)
            add("#[0-9A-Fa-f]{3,8}\\b", .number)
            add("\\b\\d+(?:\\.\\d+)?(?:px|em|rem|%|vh|vw|s|ms)?\\b", .number)
            add("@[A-Za-z\\-]+", .keyword)

        case .python:
            add("\"\"\".*?\"\"\"", .string, options: [.dotMatchesLineSeparators])
            add("'''.*?'''", .string, options: [.dotMatchesLineSeparators])
            add(hashComment, .comment)
            add(doubleQuoted, .string)
            add(singleQuoted, .string)
            add(number, .number)
            add(keywords(["False", "None", "True", "and", "as", "assert", "async", "await", "break", "class",
                          "continue", "def", "del", "elif", "else", "except", "finally", "for", "from",
                          "global", "if", "import", "in", "is", "lambda", "nonlocal", "not", "or", "pass",
                          "raise", "return", "try", "while", "with", "yield", "match", "case"]), .keyword)
            add(typeName, .type)
            add(call, .function)

        case .ruby, .shell:
            add(hashComment, .comment)
            add(doubleQuoted, .string)
            add(singleQuoted, .string)
            add(number, .number)
            let words: [String] = language == .ruby
                ? ["BEGIN", "END", "alias", "and", "begin", "break", "case", "class", "def", "defined?", "do",
                   "else", "elsif", "end", "ensure", "false", "for", "if", "in", "module", "next", "nil",
                   "not", "or", "redo", "rescue", "retry", "return", "self", "super", "then", "true",
                   "undef", "unless", "until", "when", "while", "yield"]
                : ["if", "then", "else", "elif", "fi", "for", "while", "until", "do", "done", "case", "esac",
                   "function", "in", "return", "exit", "export", "local", "readonly", "echo", "cd", "source"]
            add(keywords(words), .keyword)
            if language == .ruby { add(typeName, .type) }

        case .swift:
            add(blockComment, .comment, options: [.dotMatchesLineSeparators])
            add(lineComment, .comment)
            add("\"\"\".*?\"\"\"", .string, options: [.dotMatchesLineSeparators])
            add(doubleQuoted, .string)
            add(number, .number)
            add(keywords(["actor", "any", "as", "associatedtype", "async", "await", "break", "case", "catch",
                          "class", "continue", "default", "defer", "deinit", "do", "else", "enum", "extension",
                          "fallthrough", "false", "fileprivate", "final", "for", "func", "guard", "if", "import",
                          "in", "indirect", "init", "inout", "internal", "is", "lazy", "let", "mutating", "nil",
                          "nonisolated", "open", "operator", "override", "private", "protocol", "public",
                          "repeat", "rethrows", "return", "self", "Self", "some", "static", "struct", "subscript",
                          "super", "switch", "throw", "throws", "true", "try", "typealias", "var", "weak",
                          "where", "while"]), .keyword)
            add("@[A-Za-z_][A-Za-z0-9_]*", .keyword)
            add(typeName, .type)
            add(call, .function)

        case .javascript, .typescript:
            add(blockComment, .comment, options: [.dotMatchesLineSeparators])
            add(lineComment, .comment)
            add("`(?:[^`\\\\]|\\\\.)*`", .string, options: [.dotMatchesLineSeparators])
            add(doubleQuoted, .string)
            add(singleQuoted, .string)
            add(number, .number)
            var words = ["async", "await", "break", "case", "catch", "class", "const", "continue", "debugger",
                         "default", "delete", "do", "else", "export", "extends", "false", "finally", "for",
                         "function", "if", "import", "in", "instanceof", "let", "new", "null", "of", "return",
                         "super", "switch", "this", "throw", "true", "try", "typeof", "undefined", "var", "void",
                         "while", "with", "yield"]
            if language == .typescript {
                words += ["abstract", "as", "declare", "enum", "implements", "interface", "keyof", "namespace",
                          "private", "protected", "public", "readonly", "type"]
            }
            add(keywords(words), .keyword)
            add(typeName, .type)
            add(call, .function)

        case .c, .cpp, .java, .go, .rust:
            add(blockComment, .comment, options: [.dotMatchesLineSeparators])
            add(lineComment, .comment)
            add(doubleQuoted, .string)
            add(singleQuoted, .string)
            add(number, .number)
            let words: [String]
            switch language {
            case .c:
                words = ["auto", "break", "case", "char", "const", "continue", "default", "do", "double", "else",
                         "enum", "extern", "float", "for", "goto", "if", "inline", "int", "long", "register",
                         "return", "short", "signed", "sizeof", "static", "struct", "switch", "typedef", "union",
                         "unsigned", "void", "volatile", "while"]
            case .cpp:
                words = ["auto", "bool", "break", "case", "catch", "char", "class", "const", "constexpr",
                         "continue", "delete", "do", "double", "else", "enum", "explicit", "false", "float",
                         "for", "if", "inline", "int", "long", "namespace", "new", "noexcept", "nullptr",
                         "operator", "private", "protected", "public", "return", "short", "static", "struct",
                         "switch", "template", "this", "throw", "true", "try", "typedef", "typename", "union",
                         "unsigned", "using", "virtual", "void", "while"]
            case .java:
                words = ["abstract", "boolean", "break", "byte", "case", "catch", "char", "class", "continue",
                         "default", "do", "double", "else", "enum", "extends", "final", "finally", "float",
                         "for", "if", "implements", "import", "instanceof", "int", "interface", "long", "new",
                         "null", "package", "private", "protected", "public", "return", "short", "static",
                         "super", "switch", "this", "throw", "throws", "true", "false", "try", "void", "while"]
            case .go:
                words = ["break", "case", "chan", "const", "continue", "default", "defer", "else", "fallthrough",
                         "for", "func", "go", "goto", "if", "import", "interface", "map", "nil", "package",
                         "range", "return", "select", "struct", "switch", "type", "var", "true", "false"]
            default:
                words = ["as", "async", "await", "break", "const", "continue", "crate", "dyn", "else", "enum",
                         "extern", "false", "fn", "for", "if", "impl", "in", "let", "loop", "match", "mod",
                         "move", "mut", "pub", "ref", "return", "self", "Self", "static", "struct", "super",
                         "trait", "true", "type", "unsafe", "use", "where", "while"]
            }
            add(keywords(words), .keyword)
            add(typeName, .type)
            add(call, .function)
        }

        return specs.compactMap { spec in
            guard let regex = try? NSRegularExpression(pattern: spec.pattern, options: spec.options) else {
                assertionFailure("Invalid highlighter pattern: \(spec.pattern)")
                return nil
            }
            return Rule(regex: regex, type: spec.type, group: spec.group)
        }
    }
}
