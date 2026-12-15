import Foundation
import LanguageKit

/// The lexer used for code without a tree-sitter grammar (and as the fallback): one pass over the UTF-16 text,
/// driven by a per-language definition. Comments and strings are recognized first, so keywords inside them are
/// never colored; TODO/FIXME/… inside comments and escapes inside strings get their own spans.
enum CodeHighlighter {
    /// How a language looks to the lexer.
    struct Language {
        var lineComments: [String] = ["//"]
        var blockComments: [(open: String, close: String)] = [("/*", "*/")]
        var nestedBlockComments = false
        /// `#` starts a comment only at the start of a word (shell: `$#`, `a#b` are not comments).
        var hashCommentNeedsBoundary = false
        /// String delimiters; longer ones first (`"""` before `"`).
        var strings: [String] = ["\"", "'"]
        /// Strings that may span lines (single quotes and backticks in JS, triple quotes…).
        var multilineStrings: Set<String> = ["\"\"\"", "'''", "`"]
        var backslashEscapes = true
        /// Rust: `'a` is a lifetime, `'a'` a character.
        var rustLifetimes = false
        var keywords: Set<String> = []
        var types: Set<String> = []
        var constants: Set<String> = ["true", "false", "null"]
        var builtins: Set<String> = ["self", "this", "super", "Self"]
        var caseInsensitive = false
        /// Capitalized identifiers are types (Swift, Java, Rust, …).
        var capitalizedTypes = true
        /// Lines starting with `#` are preprocessor directives (C family).
        var preprocessor = false
        /// `@name` is an attribute / decorator / annotation.
        var attributes = false
        /// `$name` / `${name}` are variables (shell, PHP, Perl, Makefiles).
        var dollarVariables = false
        /// `:name` symbols / atoms / keywords (Ruby, Elixir, Clojure).
        var colonSymbols = false
        /// Extra characters allowed inside identifiers (CSS `-`, Lisp `-?!`).
        var identifierExtras: Set<UInt16> = []
        /// The first word of a line followed by this character is a key (YAML `key:`, TOML `key =`, Makefile
        /// `target:`), shown as `lineKeyToken`.
        var lineKeySeparator: UInt16?
        var lineKeyToken: HighlightToken = .property
        /// A string directly followed by `:` is a key (JSON).
        var stringKeys = false
        /// `[section]` lines (TOML, INI).
        var sectionHeaders = false
        /// CSS-like: selectors outside braces, properties inside.
        var css = false
    }

    static func spans(for text: String, languageId: String?) -> [HighlightSpan] {
        let units = Array(text.utf16)
        guard !units.isEmpty else { return [] }
        var lexer = Lexer(units: units, language: language(for: languageId))
        lexer.run()
        return lexer.spans
    }

    // MARK: - Scanner

    private struct Lexer {
        let u: [UInt16]
        let language: Language
        var spans: [HighlightSpan] = []
        private let lineCommentUnits: [[UInt16]]
        private let blockCommentUnits: [(open: [UInt16], close: [UInt16])]
        private let stringUnits: [[UInt16]]
        private let multilineStringUnits: Set<[UInt16]>

        init(units: [UInt16], language: Language) {
            u = units
            self.language = language
            lineCommentUnits = language.lineComments.map { Array($0.utf16) }
            blockCommentUnits = language.blockComments.map { (open: Array($0.open.utf16), close: Array($0.close.utf16)) }
            stringUnits = language.strings.map { Array($0.utf16) }.sorted { $0.count > $1.count }
            multilineStringUnits = Set(language.multilineStrings.map { Array($0.utf16) })
        }

        // Character classes (ASCII plus "any non-ASCII letter counts as a letter").
        static func isDigit(_ c: UInt16) -> Bool { c >= 48 && c <= 57 }
        static func isLetter(_ c: UInt16) -> Bool { (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 95 || c >= 0x80 }
        static func isSpace(_ c: UInt16) -> Bool { c == 32 || c == 9 || c == 13 }
        func isIdentifier(_ c: UInt16) -> Bool { Lexer.isLetter(c) || Lexer.isDigit(c) || language.identifierExtras.contains(c) }

        func matches(_ token: [UInt16], at index: Int) -> Bool {
            guard !token.isEmpty, index + token.count <= u.count else { return false }
            for offset in 0..<token.count where u[index + offset] != token[offset] { return false }
            return true
        }

        func lineEnd(from index: Int) -> Int {
            var i = index
            while i < u.count && u[i] != 10 { i += 1 }
            return i
        }

        /// True when only spaces precede `index` on its line.
        func isFirstOnLine(_ index: Int) -> Bool {
            var i = index - 1
            while i >= 0 && u[i] != 10 {
                if !Lexer.isSpace(u[i]) { return false }
                i -= 1
            }
            return true
        }

        func previousNonSpace(before index: Int) -> UInt16? {
            var i = index - 1
            while i >= 0 {
                if !Lexer.isSpace(u[i]) && u[i] != 10 { return u[i] }
                if u[i] == 10 { return nil }
                i -= 1
            }
            return nil
        }

        func nextNonSpace(from index: Int) -> UInt16? {
            var i = index
            while i < u.count && Lexer.isSpace(u[i]) { i += 1 }
            return i < u.count ? u[i] : nil
        }

        mutating func emit(_ start: Int, _ end: Int, _ token: HighlightToken) {
            guard end > start else { return }
            spans.append(HighlightSpan(NSRange(location: start, length: end - start), token))
        }

        mutating func run() {
            var i = 0
            var braceDepth = 0
            while i < u.count {
                let c = u[i]

                if c == 10 || Lexer.isSpace(c) {
                    i += 1
                    continue
                }

                // Preprocessor lines (C family): the whole directive, comments aside.
                if language.preprocessor && c == 35 && isFirstOnLine(i) {
                    var end = lineEnd(from: i)
                    for comment in lineCommentUnits {
                        var j = i
                        while j < end {
                            if matches(comment, at: j) { end = j; break }
                            j += 1
                        }
                    }
                    emit(i, end, .preprocessor)
                    i = end
                    continue
                }

                // Block comments (before line comments: Lua's "--[[" starts with "--").
                if let block = blockCommentUnits.first(where: { matches($0.open, at: i) }) {
                    let end = blockCommentEnd(from: i, block: block)
                    emitComment(i, end)
                    i = end
                    continue
                }

                // Line comments.
                if let comment = lineCommentUnits.first(where: { matches($0, at: i) }),
                   !(language.hashCommentNeedsBoundary && comment == [35] && i > 0 && !Lexer.isSpace(u[i - 1]) && u[i - 1] != 10) {
                    let end = lineEnd(from: i)
                    emitComment(i, end)
                    i = end
                    continue
                }

                // Sections: [section] at the start of a line.
                if language.sectionHeaders && c == 91 && isFirstOnLine(i) {
                    let end = lineEnd(from: i)
                    var close = i + 1
                    while close < end && u[close] != 93 { close += 1 }
                    emit(i, min(end, close + 1), .type)
                    i = min(end, close + 1)
                    continue
                }

                // Rust lifetimes and labels: 'a (not a character literal).
                if language.rustLifetimes && c == 39, i + 2 < u.count, Lexer.isLetter(u[i + 1]), u[i + 2] != 39 {
                    var end = i + 1
                    while end < u.count && isIdentifier(u[end]) { end += 1 }
                    emit(i, end, .label)
                    i = end
                    continue
                }

                // Strings.
                if let delimiter = stringUnits.first(where: { matches($0, at: i) }) {
                    let end = stringEnd(from: i, delimiter: delimiter)
                    var token: HighlightToken = .string
                    if language.stringKeys, nextNonSpace(from: end) == 58 { token = .property }
                    emit(i, end, token)
                    if language.backslashEscapes { emitEscapes(i + delimiter.count, end) }
                    i = end
                    continue
                }

                // Numbers.
                if Lexer.isDigit(c) || (c == 46 && i + 1 < u.count && Lexer.isDigit(u[i + 1])) {
                    let end = numberEnd(from: i)
                    emit(i, end, .number)
                    i = end
                    continue
                }

                // CSS colors (#fff) and selectors (.class, #id).
                if language.css {
                    if c == 123 { braceDepth += 1 }
                    if c == 125 { braceDepth = max(0, braceDepth - 1) }
                    if (c == 35 || c == 46) && i + 1 < u.count && isIdentifier(u[i + 1]) {
                        var end = i + 1
                        while end < u.count && isIdentifier(u[end]) { end += 1 }
                        emit(i, end, braceDepth > 0 ? .number : .attribute)
                        i = end
                        continue
                    }
                }

                // @attributes / ObjC @keywords / CSS @rules.
                if c == 64 && i + 1 < u.count && Lexer.isLetter(u[i + 1]) && (language.attributes || language.css || !language.keywords.isEmpty) {
                    var end = i + 1
                    while end < u.count && isIdentifier(u[end]) { end += 1 }
                    let word = String(decoding: u[i..<end], as: UTF16.self)
                    if language.keywords.contains(word) || language.css {
                        emit(i, end, .keyword)
                        i = end
                        continue
                    }
                    if language.attributes {
                        emit(i, end, .attribute)
                        i = end
                        continue
                    }
                }

                // $variables, ${variables}, $(make variables).
                if language.dollarVariables && c == 36 && i + 1 < u.count {
                    let next = u[i + 1]
                    if next == 123 || next == 40 {
                        let close: UInt16 = next == 123 ? 125 : 41
                        var end = i + 2
                        while end < u.count && u[end] != close && u[end] != 10 { end += 1 }
                        let stop = end < u.count && u[end] == close ? end + 1 : end
                        emit(i, stop, .property)
                        i = stop
                        continue
                    }
                    if isIdentifier(next) || next == 64 || next == 35 || next == 63 || next == 42 {
                        var end = i + 2
                        while end < u.count && isIdentifier(u[end]) { end += 1 }
                        emit(i, end, .property)
                        i = end
                        continue
                    }
                }

                // :symbols / :atoms.
                if language.colonSymbols && c == 58 && i + 1 < u.count && Lexer.isLetter(u[i + 1])
                    && (i == 0 || !isIdentifier(u[i - 1])) && u[max(0, i - 1)] != 58 {
                    var end = i + 1
                    while end < u.count && (isIdentifier(u[end]) || u[end] == 63 || u[end] == 33) { end += 1 }
                    emit(i, end, .constant)
                    i = end
                    continue
                }

                // Identifiers and keywords.
                if Lexer.isLetter(c) || language.identifierExtras.contains(c) && c != 45 {
                    var end = i + 1
                    while end < u.count && isIdentifier(u[end]) { end += 1 }
                    classifyWord(i, end, braceDepth: braceDepth)
                    i = end
                    continue
                }

                // Operators (runs of operator characters as one span).
                if Lexer.isOperator(c) {
                    var end = i + 1
                    while end < u.count && Lexer.isOperator(u[end]) { end += 1 }
                    emit(i, end, .operator)
                    i = end
                    continue
                }

                i += 1
            }
        }

        static func isOperator(_ c: UInt16) -> Bool {
            // + - * / % = < > ! & | ^ ~ ?
            switch c {
            case 43, 45, 42, 47, 37, 61, 60, 62, 33, 38, 124, 94, 126, 63: return true
            default: return false
            }
        }

        mutating func classifyWord(_ start: Int, _ end: Int, braceDepth: Int) {
            let word = String(decoding: u[start..<end], as: UTF16.self)
            let key = language.caseInsensitive ? word.lowercased() : word

            // Keys at the start of a line (YAML, TOML, Makefile targets).
            if let separator = language.lineKeySeparator, isFirstOnLine(start) {
                var j = end
                while j < u.count && (isIdentifier(u[j]) || u[j] == 46 || u[j] == 45 || Lexer.isSpace(u[j])) { j += 1 }
                if j < u.count && u[j] == separator {
                    emit(start, j, language.lineKeyToken)
                    return
                }
            }
            if language.css {
                if braceDepth > 0 {
                    if nextNonSpace(from: end) == 58 { emit(start, end, .property) }
                    else if language.keywords.contains(key) { emit(start, end, .keyword) }
                } else {
                    emit(start, end, .tag)
                }
                return
            }
            if language.keywords.contains(key) {
                emit(start, end, .keyword)
            } else if language.constants.contains(key) {
                emit(start, end, .constant)
            } else if language.builtins.contains(word) {
                emit(start, end, .builtin)
            } else if language.types.contains(key) {
                emit(start, end, .type)
            } else if nextNonSpace(from: end) == 40 {
                emit(start, end, .function)
            } else if previousNonSpace(before: start) == 46 {
                emit(start, end, .property)
            } else if language.capitalizedTypes, u[start] >= 65 && u[start] <= 90, end - start > 1 {
                // ALL_CAPS words are constants, CamelCase words types.
                let isAllCaps = u[start..<end].allSatisfy { ($0 >= 65 && $0 <= 90) || $0 == 95 || Lexer.isDigit($0) }
                emit(start, end, isAllCaps ? .constant : .type)
            }
        }

        func blockCommentEnd(from start: Int, block: (open: [UInt16], close: [UInt16])) -> Int {
            var depth = 1
            var i = start + block.open.count
            while i < u.count {
                if language.nestedBlockComments && matches(block.open, at: i) {
                    depth += 1
                    i += block.open.count
                    continue
                }
                if matches(block.close, at: i) {
                    depth -= 1
                    i += block.close.count
                    if depth == 0 { return i }
                    continue
                }
                i += 1
            }
            return u.count
        }

        func stringEnd(from start: Int, delimiter: [UInt16]) -> Int {
            let multiline = multilineStringUnits.contains(delimiter)
            var i = start + delimiter.count
            while i < u.count {
                let c = u[i]
                if c == 92 && language.backslashEscapes {
                    i += 2
                    continue
                }
                if c == 10 && !multiline { return i }
                if matches(delimiter, at: i) { return i + delimiter.count }
                i += 1
            }
            return u.count
        }

        mutating func emitEscapes(_ start: Int, _ end: Int) {
            var i = start
            while i < end - 1 {
                if u[i] == 92 {
                    var stop = i + 2
                    // \u{1F600} / \x{…}
                    if stop < end, u[i + 1] == 117 || u[i + 1] == 120, u[stop] == 123 {
                        while stop < end && u[stop] != 125 { stop += 1 }
                        stop = min(end, stop + 1)
                    }
                    emit(i, min(stop, end), .escape)
                    i = stop
                    continue
                }
                i += 1
            }
        }

        func numberEnd(from start: Int) -> Int {
            var i = start
            var isHex = false
            if u[i] == 48, i + 1 < u.count, u[i + 1] == 120 || u[i + 1] == 88 {
                isHex = true
                i += 2
            }
            while i < u.count {
                let c = u[i]
                if Lexer.isDigit(c) || Lexer.isLetter(c) {
                    i += 1
                } else if c == 46 && i + 1 < u.count && Lexer.isDigit(u[i + 1]) {
                    i += 1
                } else if (c == 43 || c == 45) && !isHex && i > start && (u[i - 1] == 101 || u[i - 1] == 69) {
                    i += 1
                } else {
                    break
                }
            }
            return i
        }

        static let todoWords: [[UInt16]] = ["TODO", "FIXME", "XXX", "HACK", "NOTE", "BUG"].map { Array($0.utf16) }

        mutating func emitComment(_ start: Int, _ end: Int) {
            emit(start, end, .comment)
            var i = start
            while i < end {
                if Lexer.isLetter(u[i]) && (i == start || !isIdentifier(u[i - 1])) {
                    for word in Lexer.todoWords where matches(word, at: i) {
                        let stop = i + word.count
                        if stop >= end || !isIdentifier(u[stop]) {
                            emit(i, stop, .todo)
                        }
                    }
                }
                i += 1
            }
        }
    }

    // MARK: - Languages

    private static let cTypes: Set<String> = ["int", "char", "float", "double", "void", "long", "short", "unsigned", "signed",
                                              "bool", "size_t", "uint8_t", "uint16_t", "uint32_t", "uint64_t", "int8_t",
                                              "int16_t", "int32_t", "int64_t", "FILE", "wchar_t", "ssize_t", "ptrdiff_t"]
    private static let cKeywords: Set<String> = ["auto", "break", "case", "const", "continue", "default", "do", "else", "enum",
                                                 "extern", "for", "goto", "if", "inline", "register", "restrict", "return",
                                                 "sizeof", "static", "struct", "switch", "typedef", "union", "volatile", "while",
                                                 "_Bool", "_Static_assert", "_Thread_local"]

    // swiftlint:disable:next function_body_length cyclomatic_complexity
    static func language(for languageId: String?) -> Language {
        var l = Language()
        switch languageId?.lowercased() ?? "" {
        case "swift":
            l.keywords = ["let", "var", "func", "class", "struct", "enum", "protocol", "extension", "import", "if", "else",
                          "switch", "case", "default", "for", "while", "repeat", "return", "guard", "in", "where", "throw",
                          "throws", "rethrows", "do", "catch", "try", "async", "await", "public", "private", "internal",
                          "fileprivate", "open", "static", "mutating", "nonmutating", "init", "deinit", "subscript",
                          "typealias", "associatedtype", "inout", "some", "any", "is", "as", "break", "continue",
                          "fallthrough", "defer", "lazy", "weak", "unowned", "override", "final", "required",
                          "convenience", "indirect", "operator", "actor", "nonisolated", "isolated", "get", "set",
                          "willSet", "didSet", "macro", "consuming", "borrowing"]
            l.constants = ["true", "false", "nil"]
            l.types = ["Int", "String", "Double", "Float", "Bool", "Character", "Array", "Dictionary", "Set", "Optional",
                       "Any", "AnyObject", "Void", "Never", "Error", "Result"]
            l.strings = ["\"\"\"", "\""]
            l.multilineStrings = ["\"\"\""]
            l.nestedBlockComments = true
            l.attributes = true
        case "javascript", "js", "jsx", "mjs", "cjs", "typescript", "ts", "tsx", "mts":
            l.keywords = ["function", "const", "let", "var", "if", "else", "for", "while", "do", "return", "class",
                          "extends", "import", "export", "from", "default", "async", "await", "try", "catch", "finally",
                          "throw", "new", "delete", "typeof", "instanceof", "in", "of", "switch", "case", "break",
                          "continue", "yield", "static", "get", "set", "void", "with", "debugger",
                          "interface", "type", "implements", "enum", "namespace", "declare", "readonly", "abstract",
                          "public", "private", "protected", "as", "satisfies", "keyof", "infer", "is"]
            l.constants = ["true", "false", "null", "undefined", "NaN", "Infinity"]
            l.types = ["string", "number", "boolean", "any", "unknown", "never", "object", "symbol", "bigint",
                       "Array", "Promise", "Map", "Set", "Record", "Partial", "Readonly"]
            l.strings = ["`", "\"", "'"]
            l.attributes = true
            l.identifierExtras = [36]
        case "python", "py", "pyw", "pyi":
            l.lineComments = ["#"]
            l.blockComments = []
            l.strings = ["\"\"\"", "'''", "\"", "'"]
            l.keywords = ["def", "class", "import", "from", "as", "if", "elif", "else", "for", "while", "return", "try",
                          "except", "finally", "with", "lambda", "yield", "raise", "pass", "break", "continue", "and",
                          "or", "not", "in", "is", "global", "nonlocal", "assert", "del", "async", "await", "match", "case"]
            l.constants = ["None", "True", "False"]
            l.builtins = ["self", "cls", "print", "len", "range", "str", "int", "float", "list", "dict", "set", "tuple",
                          "super", "isinstance", "open", "enumerate", "zip", "map", "filter", "sorted"]
            l.attributes = true
        case "go", "golang":
            l.keywords = ["func", "package", "import", "var", "const", "type", "struct", "interface", "if", "else",
                          "switch", "case", "default", "for", "range", "return", "go", "defer", "select", "chan", "map",
                          "break", "continue", "goto", "fallthrough"]
            l.constants = ["nil", "true", "false", "iota"]
            l.types = ["int", "int8", "int16", "int32", "int64", "uint", "uint8", "uint16", "uint32", "uint64", "float32",
                       "float64", "string", "bool", "byte", "rune", "error", "any", "complex64", "complex128", "uintptr"]
            l.strings = ["`", "\"", "'"]
            l.capitalizedTypes = false
        case "rust", "rs":
            l.keywords = ["fn", "let", "mut", "struct", "enum", "impl", "trait", "mod", "use", "pub", "if", "else", "match",
                          "for", "while", "loop", "return", "crate", "super", "as", "break", "continue", "const", "static",
                          "dyn", "extern", "in", "move", "ref", "type", "unsafe", "where", "async", "await", "macro_rules"]
            l.constants = ["true", "false", "None", "Some", "Ok", "Err"]
            l.types = ["i8", "i16", "i32", "i64", "i128", "isize", "u8", "u16", "u32", "u64", "u128", "usize", "f32",
                       "f64", "bool", "char", "str", "String", "Vec", "Option", "Result", "Box"]
            l.strings = ["\"", "'"]
            l.multilineStrings = ["\""]
            l.nestedBlockComments = true
            l.rustLifetimes = true
            l.attributes = false
        case "c", "h":
            l.keywords = cKeywords
            l.types = cTypes
            l.constants = ["NULL", "true", "false", "EOF"]
            l.preprocessor = true
            l.capitalizedTypes = false
        case "cpp", "c++", "cc", "cxx", "hpp", "objective-cpp":
            l.keywords = cKeywords.union(["class", "namespace", "template", "typename", "using", "public", "private",
                                          "protected", "virtual", "override", "final", "new", "delete", "try", "catch",
                                          "throw", "operator", "friend", "explicit", "constexpr", "consteval", "noexcept",
                                          "static_cast", "dynamic_cast", "reinterpret_cast", "const_cast", "decltype",
                                          "concept", "requires", "co_await", "co_return", "co_yield", "mutable", "this"])
            l.types = cTypes.union(["auto", "string", "vector", "map", "set", "unique_ptr", "shared_ptr", "std"])
            l.constants = ["nullptr", "true", "false", "NULL"]
            l.preprocessor = true
            l.capitalizedTypes = false
        case "objc", "objective-c", "m", "mm":
            l.keywords = cKeywords.union(["@interface", "@implementation", "@protocol", "@property", "@synthesize",
                                          "@dynamic", "@end", "@class", "@selector", "@encode", "@try", "@catch",
                                          "@finally", "@throw", "@autoreleasepool", "@import", "@optional", "@required",
                                          "nonatomic", "atomic", "strong", "weak", "assign", "copy", "readonly",
                                          "readwrite", "nullable", "nonnull", "instancetype", "id"])
            l.types = cTypes.union(["BOOL", "NSInteger", "NSUInteger", "CGFloat", "SEL", "IMP", "Class"])
            l.constants = ["nil", "Nil", "YES", "NO", "NULL", "true", "false"]
            l.builtins = ["self", "super"]
            l.preprocessor = true
        case "java", "kotlin", "kt", "kts", "scala", "groovy", "dart":
            l.keywords = ["class", "interface", "enum", "extends", "implements", "package", "import", "public", "private",
                          "protected", "static", "final", "abstract", "void", "if", "else", "switch", "case", "default",
                          "for", "while", "do", "return", "new", "try", "catch", "finally", "throw", "throws", "break",
                          "continue", "synchronized", "volatile", "transient", "native", "instanceof", "record", "sealed",
                          "permits", "var", "yield",
                          // Kotlin / Scala / Dart / Groovy
                          "fun", "val", "when", "object", "data", "companion", "override", "open", "internal", "is",
                          "as", "in", "out", "suspend", "inline", "lateinit", "def", "trait", "match", "implicit",
                          "lazy", "with", "async", "await", "late", "required", "mixin", "typealias", "init", "constructor"]
            l.constants = ["true", "false", "null", "Unit"]
            l.types = ["int", "long", "short", "byte", "double", "float", "boolean", "char", "String", "Integer", "Long",
                       "Double", "Boolean", "Object", "Int", "Any", "List", "Map", "Set"]
            l.strings = ["\"\"\"", "\"", "'"]
            l.multilineStrings = ["\"\"\""]
            l.attributes = true
        case "csharp", "cs", "c#", "fsharp", "fs":
            l.keywords = ["class", "interface", "struct", "enum", "namespace", "using", "public", "private", "protected",
                          "internal", "static", "void", "if", "else", "switch", "case", "default", "for", "foreach", "in",
                          "while", "do", "return", "new", "try", "catch", "finally", "throw", "break", "continue",
                          "virtual", "override", "abstract", "sealed", "readonly", "const", "async", "await", "var",
                          "get", "set", "init", "record", "where", "is", "as", "out", "ref", "params", "partial",
                          "yield", "lock", "event", "delegate", "operator", "implicit", "explicit", "base", "let",
                          "match", "with", "type", "module", "open", "member"]
            l.constants = ["true", "false", "null"]
            l.types = ["int", "long", "short", "byte", "double", "float", "decimal", "bool", "char", "string", "object",
                       "dynamic", "uint", "ulong"]
            l.builtins = ["this", "base"]
            l.strings = ["\"\"\"", "@\"", "$\"", "\"", "'"]
            l.preprocessor = true
        case "ruby", "rb", "crystal", "cr":
            l.lineComments = ["#"]
            l.blockComments = [("=begin", "=end")]
            l.keywords = ["def", "class", "module", "if", "elsif", "else", "unless", "end", "do", "while", "until", "for",
                          "in", "return", "yield", "begin", "rescue", "ensure", "raise", "case", "when", "then", "and",
                          "or", "not", "require", "require_relative", "include", "extend", "attr_accessor",
                          "attr_reader", "attr_writer", "private", "protected", "public", "lambda", "proc", "next",
                          "break", "redo", "retry", "alias", "defined?"]
            l.constants = ["true", "false", "nil"]
            l.builtins = ["self", "super"]
            l.colonSymbols = true
            l.identifierExtras = [63, 33]
        case "elixir", "ex", "exs":
            l.lineComments = ["#"]
            l.blockComments = []
            l.strings = ["\"\"\"", "\"", "'"]
            l.keywords = ["def", "defp", "defmodule", "defstruct", "defprotocol", "defimpl", "defmacro", "do", "end",
                          "if", "else", "unless", "case", "cond", "with", "fn", "when", "and", "or", "not", "in",
                          "import", "alias", "require", "use", "quote", "unquote", "receive", "try", "rescue", "catch",
                          "after", "raise"]
            l.constants = ["true", "false", "nil"]
            l.colonSymbols = true
            l.identifierExtras = [63, 33]
        case "shell", "bash", "sh", "zsh", "fish", "ksh", "shellscript":
            l.lineComments = ["#"]
            l.blockComments = []
            l.hashCommentNeedsBoundary = true
            l.strings = ["\"", "'"]
            l.multilineStrings = ["\"", "'"]
            l.keywords = ["if", "then", "else", "elif", "fi", "for", "in", "do", "done", "case", "esac", "function",
                          "while", "until", "return", "local", "export", "readonly", "declare", "select", "break",
                          "continue", "set", "unset", "shift", "source", "eval", "exec", "trap", "end"]
            l.builtins = ["echo", "printf", "cd", "pwd", "test", "read", "exit", "true", "false"]
            l.constants = []
            l.dollarVariables = true
            l.capitalizedTypes = false
        case "powershell", "ps1", "psm1":
            l.lineComments = ["#"]
            l.blockComments = [("<#", "#>")]
            l.caseInsensitive = true
            l.keywords = ["function", "param", "if", "elseif", "else", "foreach", "for", "while", "do", "until", "switch",
                          "return", "try", "catch", "finally", "throw", "begin", "process", "end", "in", "class"]
            l.constants = ["$true", "$false", "$null"]
            l.dollarVariables = true
            l.backslashEscapes = false
        case "php":
            l.lineComments = ["//", "#"]
            l.keywords = ["function", "class", "interface", "trait", "extends", "implements", "namespace", "use", "public",
                          "private", "protected", "static", "final", "abstract", "if", "else", "elseif", "foreach", "for",
                          "while", "do", "switch", "case", "default", "return", "new", "try", "catch", "finally",
                          "throw", "echo", "print", "require", "require_once", "include", "include_once", "as", "fn",
                          "match", "const", "enum", "readonly"]
            l.constants = ["true", "false", "null", "TRUE", "FALSE", "NULL"]
            l.dollarVariables = true
            l.caseInsensitive = false
        case "perl", "pl", "pm":
            l.lineComments = ["#"]
            l.blockComments = []
            l.keywords = ["my", "our", "local", "sub", "if", "elsif", "else", "unless", "while", "until", "for",
                          "foreach", "return", "use", "package", "require", "last", "next", "redo", "and", "or", "not"]
            l.dollarVariables = true
        case "lua":
            l.lineComments = ["--"]
            l.blockComments = [("--[[", "]]")]
            l.strings = ["[[", "\"", "'"]
            l.keywords = ["and", "break", "do", "else", "elseif", "end", "for", "function", "goto", "if", "in", "local",
                          "not", "or", "repeat", "return", "then", "until", "while"]
            l.constants = ["true", "false", "nil"]
            l.builtins = ["self"]
        case "sql", "mysql", "postgres", "postgresql", "sqlite", "plsql":
            l.lineComments = ["--", "#"]
            l.strings = ["'", "\""]
            l.caseInsensitive = true
            l.backslashEscapes = false
            l.capitalizedTypes = false
            l.keywords = ["select", "from", "where", "join", "inner", "left", "right", "outer", "full", "cross", "on",
                          "group", "by", "order", "having", "limit", "offset", "insert", "into", "values", "update",
                          "set", "delete", "create", "table", "view", "index", "alter", "drop", "and", "or", "not", "as",
                          "distinct", "union", "all", "case", "when", "then", "else", "end", "in", "is", "like",
                          "between", "exists", "primary", "key", "foreign", "references", "default", "constraint",
                          "unique", "with", "returning", "begin", "commit", "rollback", "transaction", "asc", "desc",
                          "if", "replace", "trigger", "procedure", "function", "declare", "count", "sum", "avg", "min",
                          "max"]
            l.types = ["int", "integer", "bigint", "smallint", "text", "varchar", "char", "boolean", "date", "timestamp",
                       "float", "double", "decimal", "numeric", "real", "blob", "json", "jsonb", "uuid", "serial"]
            l.constants = ["null", "true", "false"]
        case "haskell", "hs", "elm", "purescript":
            l.lineComments = ["--"]
            l.blockComments = [("{-", "-}")]
            l.nestedBlockComments = true
            l.strings = ["\""]
            l.keywords = ["module", "import", "where", "let", "in", "if", "then", "else", "case", "of", "data", "type",
                          "newtype", "class", "instance", "deriving", "do", "qualified", "as", "hiding", "forall",
                          "infixl", "infixr", "infix", "exposing", "port"]
            l.constants = ["True", "False", "Nothing", "Just"]
        case "clojure", "clj", "cljs", "lisp", "scheme", "el", "racket":
            l.lineComments = [";"]
            l.blockComments = [("#|", "|#")]
            l.strings = ["\""]
            l.keywords = ["def", "defn", "defn-", "defmacro", "defun", "defvar", "defparameter", "let", "let*", "if",
                          "when", "unless", "cond", "case", "do", "fn", "lambda", "loop", "recur", "ns", "require",
                          "import", "define", "set!", "begin", "quote", "and", "or", "not"]
            l.constants = ["nil", "true", "false", "t", "#t", "#f"]
            l.colonSymbols = true
            l.identifierExtras = [45, 63, 33, 42, 43, 62, 60, 61]
            l.capitalizedTypes = false
        case "r":
            l.lineComments = ["#"]
            l.blockComments = []
            l.keywords = ["function", "if", "else", "for", "while", "repeat", "in", "next", "break", "return", "library",
                          "require"]
            l.constants = ["TRUE", "FALSE", "NULL", "NA", "Inf", "NaN"]
        case "julia", "jl":
            l.lineComments = ["#"]
            l.blockComments = [("#=", "=#")]
            l.strings = ["\"\"\"", "\""]
            l.keywords = ["function", "end", "if", "elseif", "else", "for", "while", "return", "module", "using", "import",
                          "struct", "mutable", "abstract", "type", "begin", "let", "local", "global", "const", "do",
                          "try", "catch", "finally", "macro", "quote", "in"]
            l.constants = ["true", "false", "nothing", "missing"]
        case "fortran", "f90", "f95", "f03", "f", "for":
            l.lineComments = ["!"]
            l.blockComments = []
            l.strings = ["\"", "'"]
            l.caseInsensitive = true
            l.backslashEscapes = false
            l.capitalizedTypes = false
            l.keywords = ["program", "end", "module", "use", "implicit", "none", "integer", "real", "double", "precision",
                          "complex", "logical", "character", "parameter", "dimension", "allocatable", "intent", "in",
                          "out", "inout", "subroutine", "function", "call", "return", "if", "then", "else", "elseif",
                          "endif", "do", "enddo", "while", "select", "case", "default", "contains", "type", "print",
                          "write", "read", "allocate", "deallocate", "stop", "result", "pure", "elemental", "recursive",
                          "interface", "public", "private", "exit", "cycle", "where", "forall", "go", "to"]
            l.constants = [".true.", ".false."]
        case "pascal", "pas", "delphi", "pp":
            l.lineComments = ["//"]
            l.blockComments = [("{", "}"), ("(*", "*)")]
            l.strings = ["'"]
            l.caseInsensitive = true
            l.backslashEscapes = false
            l.capitalizedTypes = false
            l.keywords = ["program", "unit", "uses", "interface", "implementation", "begin", "end", "var", "const", "type",
                          "procedure", "function", "if", "then", "else", "for", "to", "downto", "do", "while", "repeat",
                          "until", "case", "of", "record", "array", "class", "object", "private", "public", "protected",
                          "property", "inherited", "nil", "and", "or", "not", "div", "mod", "in", "with", "try",
                          "except", "finally", "raise", "exit", "result"]
            l.types = ["integer", "real", "boolean", "char", "string", "byte", "word", "longint", "double", "single"]
            l.constants = ["true", "false", "nil"]
        case "json", "jsonc", "json5", "geojson":
            l.lineComments = ["//"]
            l.strings = ["\""]
            l.stringKeys = true
            l.capitalizedTypes = false
            l.builtins = []
        case "yaml", "yml":
            l.lineComments = ["#"]
            l.blockComments = []
            l.hashCommentNeedsBoundary = true
            l.strings = ["\"", "'"]
            l.constants = ["true", "false", "null", "yes", "no", "on", "off", "True", "False", "Null", "~"]
            l.lineKeySeparator = 58
            l.capitalizedTypes = false
            l.builtins = []
            l.identifierExtras = [45]
        case "toml", "ini", "conf", "cfg", "properties", "env", "editorconfig", "gitconfig":
            l.lineComments = ["#", ";"]
            l.blockComments = []
            l.strings = ["\"\"\"", "'''", "\"", "'"]
            l.lineKeySeparator = 61
            l.sectionHeaders = true
            l.capitalizedTypes = false
            l.builtins = []
            l.identifierExtras = [45]
        case "makefile", "make", "mk":
            l.lineComments = ["#"]
            l.blockComments = []
            l.strings = ["\"", "'"]
            l.lineKeySeparator = 58
            l.lineKeyToken = .function
            l.dollarVariables = true
            l.keywords = ["ifeq", "ifneq", "ifdef", "ifndef", "else", "endif", "include", "define", "endef", "export",
                          "override", ".PHONY"]
            l.capitalizedTypes = false
        case "dockerfile", "docker", "containerfile":
            l.lineComments = ["#"]
            l.blockComments = []
            l.caseInsensitive = true
            l.capitalizedTypes = false
            l.dollarVariables = true
            l.keywords = ["from", "run", "cmd", "label", "maintainer", "expose", "env", "add", "copy", "entrypoint",
                          "volume", "user", "workdir", "arg", "onbuild", "stopsignal", "healthcheck", "shell", "as"]
        case "css", "scss", "sass", "less":
            l.lineComments = ["//"]
            l.strings = ["\"", "'"]
            l.css = true
            l.identifierExtras = [45]
            l.capitalizedTypes = false
            l.keywords = ["important", "inherit", "initial", "unset", "none", "auto"]
        case "vim", "viml":
            l.lineComments = ["\""]
            l.blockComments = []
            l.strings = ["'"]
            l.keywords = ["function", "endfunction", "if", "endif", "else", "elseif", "for", "endfor", "while",
                          "endwhile", "let", "set", "call", "return", "map", "nnoremap", "autocmd", "augroup"]
        case "zig":
            l.keywords = ["const", "var", "fn", "pub", "return", "if", "else", "while", "for", "switch", "struct",
                          "enum", "union", "try", "catch", "defer", "errdefer", "comptime", "test", "and", "or",
                          "orelse", "break", "continue", "unreachable", "inline", "export", "extern"]
            l.constants = ["true", "false", "null", "undefined"]
            l.strings = ["\""]
            l.blockComments = []
        case "nim":
            l.lineComments = ["#"]
            l.blockComments = [("#[", "]#")]
            l.strings = ["\"\"\"", "\"", "'"]
            l.keywords = ["proc", "func", "let", "var", "const", "type", "object", "if", "elif", "else", "for", "while",
                          "return", "import", "from", "of", "in", "when", "case", "try", "except", "finally",
                          "iterator", "template", "macro", "and", "or", "not", "result"]
            l.constants = ["true", "false", "nil"]
        case "matlab", "octave":
            l.lineComments = ["%"]
            l.blockComments = [("%{", "%}")]
            l.strings = ["\"", "'"]
            l.keywords = ["function", "end", "if", "elseif", "else", "for", "while", "switch", "case", "otherwise",
                          "return", "break", "continue", "try", "catch", "global", "persistent"]
            l.constants = ["true", "false", "pi", "inf", "nan"]
        case "basic", "vb", "vbnet", "vba", "vbs", "bas", "freebasic", "qbasic":
            l.lineComments = ["'", "REM ", "Rem ", "rem "]
            l.blockComments = []
            l.strings = ["\""]
            l.backslashEscapes = false
            l.caseInsensitive = true
            l.capitalizedTypes = false
            l.keywords = ["dim", "let", "print", "input", "if", "then", "else", "elseif", "end", "endif", "for", "to",
                          "step", "next", "while", "wend", "do", "loop", "until", "goto", "gosub", "return", "sub",
                          "function", "call", "exit", "select", "case", "class", "property", "get", "set", "new",
                          "with", "byval", "byref", "optional", "as", "and", "or", "not", "xor", "mod", "imports",
                          "namespace", "module", "public", "private", "protected", "friend", "shared", "static",
                          "overrides", "overridable", "inherits", "implements", "interface", "try", "catch",
                          "finally", "throw", "using", "redim", "preserve", "const", "each", "in", "of", "me"]
            l.types = ["integer", "string", "boolean", "long", "single", "double", "byte", "char", "object", "variant",
                       "decimal", "date"]
            l.constants = ["true", "false", "nothing", "null"]
        case "assembly", "asm", "s", "nasm":
            l.lineComments = [";", "#", "//"]
            l.blockComments = []
            l.caseInsensitive = true
            l.capitalizedTypes = false
            l.keywords = ["mov", "add", "sub", "mul", "div", "jmp", "je", "jne", "jz", "jnz", "call", "ret", "push",
                          "pop", "cmp", "lea", "and", "or", "xor", "not", "inc", "dec", "section", "global", "db",
                          "dw", "dd", "dq", "ldr", "str", "bl", "b"]
        default:
            // No lexer case: the language pack's word lists and comment syntax, if the language has a pack.
            if let languageId, let pack = LanguagePackStore.shared.pack(forLanguageId: languageId),
               let configured = configure(l, from: pack) {
                return configured
            }
            // Unknown language: strings, numbers and the usual comment styles.
            l.lineComments = ["//", "#"]
            l.hashCommentNeedsBoundary = true
            l.capitalizedTypes = false
            l.builtins = []
        }
        return l
    }

    /// The lexer definition of a language pack (`lexer` and `comment` in its JSON), or nil when the pack has no word
    /// lists (prose and markup packs, which have their own highlighters).
    private static func configure(_ base: Language, from pack: LanguagePack) -> Language? {
        guard let lexer = pack.lexer,
              !(lexer.keywords.isEmpty && lexer.types.isEmpty && lexer.builtins.isEmpty) else { return nil }
        var l = base
        l.lineComments = pack.comment?.line.map { [$0] } ?? []
        if let block = pack.comment?.blockPair {
            l.blockComments = [(open: block.open, close: block.close)]
        } else {
            l.blockComments = []
        }
        l.capitalizedTypes = false
        let caseInsensitive = lexer.caseInsensitive
        l.caseInsensitive = caseInsensitive
        l.keywords = Set(lexer.keywords.map { caseInsensitive ? $0.lowercased() : $0 })
        l.types = Set(lexer.types.map { caseInsensitive ? $0.lowercased() : $0 })
        l.builtins = Set(lexer.builtins)
        if let constants = lexer.constants { l.constants = Set(constants.map { caseInsensitive ? $0.lowercased() : $0 }) }
        // Longer delimiters first, so `"""` is tried before `"`.
        l.strings = lexer.strings.sorted { $0.count > $1.count }
        return l
    }
}
