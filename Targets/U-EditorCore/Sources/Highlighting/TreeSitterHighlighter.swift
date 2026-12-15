import Foundation
import CTreeSitter
import CTreeSitterBash
import CTreeSitterC
import CTreeSitterCPP
import CTreeSitterCSharp
import CTreeSitterCMake
import CTreeSitterCSS
import CTreeSitterDart
import CTreeSitterElixir
import CTreeSitterFortran
import CTreeSitterGo
import CTreeSitterGraphQL
import CTreeSitterHCL
import CTreeSitterHTML
import CTreeSitterJava
import CTreeSitterJavaScript
import CTreeSitterJSON
import CTreeSitterLua
import CTreeSitterMake
import CTreeSitterMATLAB
import CTreeSitterNix
import CTreeSitterObjC
import CTreeSitterPascal
import CTreeSitterPHP
import CTreeSitterPython
import CTreeSitterR
import CTreeSitterRuby
import CTreeSitterRust
import CTreeSitterSwift
import CTreeSitterTOML
import CTreeSitterTSX
import CTreeSitterTypeScript
import CTreeSitterYAML
import CTreeSitterZig

/// Syntax highlighting with the vendored tree-sitter grammars and their `highlights.scm` queries
/// (`TreeSitterQueries`).
///
/// Thread safety: `spans(for:languageId:)` may be called from any thread. Every call creates (and deletes) its own
/// parser, tree and query cursor; the compiled queries are created once per grammar behind a lock, never freed, and
/// only read afterwards (a `TSQuery` is immutable and may be shared between threads).
///
/// Span order: the spans are sorted by start location, longer spans before shorter ones on the same start, and in
/// query pattern order for identical ranges. Applying them in array order (each span overriding the attributes the
/// previous ones set) therefore lets the innermost node win, and for the same node the later pattern in the query
/// wins - the precedence rule of tree-sitter's own highlighter and of Neovim. A token that sets no attributes
/// (`.variable` in the default style) lets an earlier color show through, like Neovim's layered highlights.
final class TreeSitterHighlighter: @unchecked Sendable {
    static let shared = TreeSitterHighlighter()

    /// Texts longer than this (in UTF-16 code units, about 2 MB) are not parsed.
    static let maximumLength = 2 * 1024 * 1024

    private let lock = NSLock()
    private var compiledQueries: [String: TreeSitterCompiledQuery] = [:]
    private var failedLanguages: Set<String> = []

    init() {}

    // MARK: - Languages

    /// The grammar for an app language id ("swift", "py", "objective-c", ...), or nil if there is none.
    static func languageName(for languageId: String?) -> String? {
        guard let id = languageId?.trimmingCharacters(in: .whitespaces).lowercased(), !id.isEmpty else { return nil }
        switch id {
        case "swift": return "swift"
        case "python", "py", "python3", "pyw", "pyi": return "python"
        case "javascript", "js", "jsx", "mjs", "cjs", "node", "javascriptreact": return "javascript"
        case "typescript", "ts", "mts", "cts": return "typescript"
        case "tsx", "typescriptreact": return "tsx"
        case "c", "h": return "c"
        case "cpp", "c++", "cc", "cxx", "hpp", "hh", "hxx", "cplusplus": return "cpp"
        case "objc", "objective-c", "objectivec", "objective-cpp", "objc++", "m", "mm": return "objc"
        case "csharp", "cs", "c#": return "csharp"
        case "java": return "java"
        case "rust", "rs": return "rust"
        case "bash", "shell", "sh", "zsh", "ksh", "shellscript": return "bash"
        case "css": return "css"
        case "html", "htm", "xhtml": return "html"
        case "json", "jsonc": return "json"
        case "fortran", "f90", "f95", "f03", "f08", "f", "for": return "fortran"
        case "pascal", "pas", "pp", "lpr", "delphi", "turbo-pascal", "objectpascal": return "pascal"
        case "go", "golang": return "go"
        case "ruby", "rb", "rake", "gemspec", "jruby": return "ruby"
        case "php", "phtml", "php3", "php4", "php5", "phps": return "php"
        case "lua", "luajit": return "lua"
        case "r", "rlang", "rscript": return "r"
        case "elixir", "ex", "exs": return "elixir"
        case "zig", "zon": return "zig"
        case "yaml", "yml", "ansible", "compose", "docker-compose", "github-actions", "gha": return "yaml"
        case "toml": return "toml"
        case "make", "makefile", "gnumake", "mk", "mak": return "make"
        case "cmake": return "cmake"
        case "hcl", "terraform", "tf", "tfvars": return "hcl"
        case "graphql", "gql", "graphqls": return "graphql"
        case "nix": return "nix"
        case "matlab", "mlab": return "matlab"
        case "dart": return "dart"
        default: return nil
        }
    }

    /// The tree-sitter language (`const TSLanguage *`) of a grammar name.
    private static func language(named name: String) -> OpaquePointer? {
        switch name {
        case "bash": return tree_sitter_bash()
        case "c": return tree_sitter_c()
        case "cpp": return tree_sitter_cpp()
        case "csharp": return tree_sitter_c_sharp()
        case "css": return tree_sitter_css()
        case "fortran": return tree_sitter_fortran()
        case "html": return tree_sitter_html()
        case "java": return tree_sitter_java()
        case "javascript": return tree_sitter_javascript()
        case "json": return tree_sitter_json()
        case "objc": return tree_sitter_objc()
        case "pascal": return tree_sitter_pascal()
        case "python": return tree_sitter_python()
        case "rust": return tree_sitter_rust()
        case "swift": return tree_sitter_swift()
        case "typescript": return tree_sitter_typescript()
        case "tsx": return tree_sitter_tsx()
        case "cmake": return tree_sitter_cmake()
        case "dart": return tree_sitter_dart()
        case "elixir": return tree_sitter_elixir()
        case "go": return tree_sitter_go()
        case "graphql": return tree_sitter_graphql()
        case "hcl": return tree_sitter_hcl()
        case "lua": return tree_sitter_lua()
        case "make": return tree_sitter_make()
        case "matlab": return tree_sitter_matlab()
        case "nix": return tree_sitter_nix()
        case "php": return tree_sitter_php()
        case "r": return tree_sitter_r()
        case "ruby": return tree_sitter_ruby()
        case "toml": return tree_sitter_toml()
        case "yaml": return tree_sitter_yaml()
        case "zig": return tree_sitter_zig()
        default: return nil
        }
    }

    // MARK: - Highlighting

    /// Highlight spans for `text`, or nil when the language has no grammar, its query does not compile, parsing
    /// fails, or the text is longer than `maximumLength` - the caller then falls back to the lexer.
    func spans(for text: String, languageId: String?) -> [HighlightSpan]? {
        guard let name = Self.languageName(for: languageId), let language = Self.language(named: name) else { return nil }
        let utf16Count = text.utf16.count
        guard utf16Count <= Self.maximumLength else { return nil }
        guard let compiled = compiledQuery(for: name, language: language) else { return nil }
        if utf16Count == 0 { return [] }

        let units: [UInt16] = Array(text.utf16)
        guard let parser = ts_parser_new() else { return nil }
        defer { ts_parser_delete(parser) }
        guard ts_parser_set_language(parser, language) else { return nil }

        let encoding = UInt16(1).littleEndian == 1 ? TSInputEncodingUTF16LE : TSInputEncodingUTF16BE
        let byteCount = UInt32(units.count * 2)
        let parsedTree: OpaquePointer? = units.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> OpaquePointer? in
            guard let base = raw.baseAddress else { return nil }
            let bytes = base.assumingMemoryBound(to: CChar.self)
            return ts_parser_parse_string_encoding(parser, nil, bytes, byteCount, encoding)
        }
        guard let tree = parsedTree else { return nil }
        defer { ts_tree_delete(tree) }
        let root = ts_tree_root_node(tree)

        guard let cursor = ts_query_cursor_new() else { return nil }
        defer { ts_query_cursor_delete(cursor) }
        ts_query_cursor_exec(cursor, compiled.query, root)

        let context = TreeSitterMatchContext(units: units)
        var collected: [TreeSitterCollectedSpan] = []
        var match = TSQueryMatch(id: 0, pattern_index: 0, capture_count: 0, captures: nil)
        while ts_query_cursor_next_match(cursor, &match) {
            let pattern = Int(match.pattern_index)
            let captureCount = Int(match.capture_count)
            guard pattern < compiled.patterns.count, captureCount > 0, let capturePointer = match.captures else { continue }
            let info = compiled.patterns[pattern]
            if info.disabled { continue }
            let captures = UnsafeBufferPointer(start: capturePointer, count: captureCount)
            if !info.predicates.isEmpty && !Self.evaluate(info.predicates, captures: captures, context: context) {
                continue
            }
            for capture in captures {
                let index = Int(capture.index)
                guard index < compiled.captureTokens.count, let token = compiled.captureTokens[index] else { continue }
                let start = Int(ts_node_start_byte(capture.node)) / 2
                let end = Int(ts_node_end_byte(capture.node)) / 2
                guard start >= 0, end > start, end <= units.count else { continue }
                collected.append(TreeSitterCollectedSpan(start: start, end: end, pattern: pattern, sequence: collected.count, token: token))
            }
        }

        collected.sort { lhs, rhs in
            if lhs.start != rhs.start { return lhs.start < rhs.start }
            if lhs.end != rhs.end { return lhs.end > rhs.end }
            if lhs.pattern != rhs.pattern { return lhs.pattern < rhs.pattern }
            return lhs.sequence < rhs.sequence
        }
        var result: [HighlightSpan] = []
        result.reserveCapacity(collected.count)
        var previous: TreeSitterCollectedSpan?
        for span in collected {
            // Drop exact repeats (same range and token right after each other): they change nothing.
            if let last = previous, last.start == span.start, last.end == span.end, last.token == span.token { continue }
            result.append(HighlightSpan(NSRange(location: span.start, length: span.end - span.start), span.token))
            previous = span
        }
        return result
    }

    // MARK: - Capture names

    /// The token for a capture name of a highlights query (`@keyword.function` -> `.keyword`), or nil for captures
    /// that should not be colored (`@spell`, `@none`, `@embedded`, private `@_name` captures, unknown names).
    static func token(forCapture name: String) -> HighlightToken? {
        if name.isEmpty || name.hasPrefix("_") { return nil }
        switch name {
        case "string.escape", "character.special": return .escape
        case "string.regex", "string.regexp", "string.special.regex": return .regex
        case "string.special.key": return .property
        case "constant.builtin": return .builtin
        case "constant.macro", "function.macro.definition", "keyword.directive", "keyword.directive.define":
            return .preprocessor
        case "variable.builtin": return .builtin
        case "variable.member": return .property
        case "constructor": return .type
        default: break
        }
        if name.hasPrefix("constant.builtin.") || name.hasPrefix("variable.builtin.") { return .builtin }
        let head = name.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false).first.map { String($0) } ?? name
        switch head {
        case "keyword", "conditional", "repeat", "include", "import", "exception", "storageclass", "debug":
            return .keyword
        case "string", "character": return .string
        case "comment": return .comment
        case "number", "float": return .number
        case "boolean": return .constant
        case "function", "method": return .function
        case "type", "namespace", "module": return .type
        case "constant": return .constant
        case "property", "field": return .property
        case "variable", "parameter": return .variable
        case "attribute": return .attribute
        case "tag": return .tag
        case "label": return .label
        case "operator": return .operator
        case "punctuation", "delimiter": return .punctuation
        case "escape": return .escape
        case "preproc", "define", "macro", "custom_directive": return .preprocessor
        default: return nil
        }
    }

    // MARK: - Query compilation

    private func compiledQuery(for name: String, language: OpaquePointer) -> TreeSitterCompiledQuery? {
        lock.lock()
        defer { lock.unlock() }
        if let cached = compiledQueries[name] { return cached }
        if failedLanguages.contains(name) { return nil }
        guard let source = TreeSitterQueries.highlights(for: name) else {
            failedLanguages.insert(name)
            return nil
        }
        var errorOffset: UInt32 = 0
        var errorType = TSQueryErrorNone
        let length = UInt32(source.utf8.count)
        let created: OpaquePointer? = source.withCString { (pointer: UnsafePointer<CChar>) -> OpaquePointer? in
            return ts_query_new(language, pointer, length, &errorOffset, &errorType)
        }
        guard let query = created else {
            failedLanguages.insert(name)
            print("TreeSitterHighlighter: the highlights query for \(name) does not compile "
                + "(TSQueryError \(errorType.rawValue) at byte offset \(errorOffset)); using the lexer instead.")
            return nil
        }
        let compiled = TreeSitterCompiledQuery(query: query)
        compiledQueries[name] = compiled
        return compiled
    }

    // MARK: - Predicates

    private static func evaluate(_ predicates: [TreeSitterPredicate], captures: UnsafeBufferPointer<TSQueryCapture>,
                                 context: TreeSitterMatchContext) -> Bool {
        for predicate in predicates where !predicate.holds(captures: captures, context: context) {
            return false
        }
        return true
    }

    /// Converts a Lua pattern (`#lua-match?`) to an ICU regular expression, or nil if it uses features without a
    /// safe equivalent (`%b`, `%f`, back references, ...).
    static func icuPattern(fromLuaPattern lua: String) -> String? {
        let chars = Array(lua)
        var output = ""
        var index = 0
        var inSet = false
        while index < chars.count {
            let char = chars[index]
            if char == "%" {
                guard index + 1 < chars.count else { return nil }
                let next = chars[index + 1]
                index += 2
                if let mapped = luaClass(next, inSet: inSet) {
                    output += mapped
                } else if next.isLetter || next.isNumber {
                    return nil
                } else {
                    output += icuLiteral(next, inSet: inSet)
                }
                continue
            }
            if inSet {
                if char == "]" {
                    inSet = false
                    output += "]"
                } else if char == "-" || char == "^" {
                    output.append(char)
                } else {
                    output += icuLiteral(char, inSet: true)
                }
                index += 1
                continue
            }
            switch char {
            case "[":
                inSet = true
                output += "["
                if index + 1 < chars.count, chars[index + 1] == "^" {
                    output += "^"
                    index += 1
                }
                if index + 1 < chars.count, chars[index + 1] == "]" {
                    output += "\\]"
                    index += 1
                }
            case "-":
                // Lazy `*` after an item; a leading `-` (nothing to repeat) is a literal in Lua.
                let previous: Character? = index > 0 ? chars[index - 1] : nil
                if previous == nil || previous == "(" || (previous == "^" && index == 1) {
                    output += "-"
                } else {
                    output += "*?"
                }
            case "\\", "{", "}", "|":
                output += icuLiteral(char, inSet: false)
            default:
                output.append(char)
            }
            index += 1
        }
        return inSet ? nil : output
    }

    /// `char` as a literal in an ICU pattern (inside or outside a bracket expression).
    private static func icuLiteral(_ char: Character, inSet: Bool) -> String {
        let special: String
        if inSet {
            special = "\\[]^-&{}$"
        } else {
            special = "\\*?+[](){}^$|."
        }
        if special.contains(char) {
            return "\\" + String(char)
        }
        return String(char)
    }

    private static func luaClass(_ name: Character, inSet: Bool) -> String? {
        let body: String
        var negated = false
        switch name {
        case "a": body = "A-Za-z"
        case "A": body = "A-Za-z"; negated = true
        case "d": body = "0-9"
        case "D": body = "0-9"; negated = true
        case "l": body = "a-z"
        case "L": body = "a-z"; negated = true
        case "u": body = "A-Z"
        case "U": body = "A-Z"; negated = true
        case "w": body = "A-Za-z0-9"
        case "W": body = "A-Za-z0-9"; negated = true
        case "x": body = "0-9A-Fa-f"
        case "X": body = "0-9A-Fa-f"; negated = true
        case "s": return "\\s"
        case "S": return "\\S"
        default: return nil
        }
        if inSet {
            return negated ? nil : body
        }
        return negated ? "[^" + body + "]" : "[" + body + "]"
    }
}

// MARK: - Compiled query

/// A compiled highlights query with its capture tokens and per-pattern predicates. Immutable after creation; never
/// freed (cached for the lifetime of the app).
private final class TreeSitterCompiledQuery {
    let query: OpaquePointer
    let captureTokens: [HighlightToken?]
    let patterns: [TreeSitterPatternInfo]

    init(query: OpaquePointer) {
        self.query = query
        let captureCount = ts_query_capture_count(query)
        var tokens: [HighlightToken?] = []
        tokens.reserveCapacity(Int(captureCount))
        var index: UInt32 = 0
        while index < captureCount {
            tokens.append(TreeSitterHighlighter.token(forCapture: TreeSitterCompiledQuery.captureName(query, index)))
            index += 1
        }
        captureTokens = tokens

        let patternCount = ts_query_pattern_count(query)
        var infos: [TreeSitterPatternInfo] = []
        infos.reserveCapacity(Int(patternCount))
        var pattern: UInt32 = 0
        while pattern < patternCount {
            infos.append(TreeSitterCompiledQuery.patternInfo(query, pattern))
            pattern += 1
        }
        patterns = infos
    }

    static func captureName(_ query: OpaquePointer, _ id: UInt32) -> String {
        var length: UInt32 = 0
        guard let pointer = ts_query_capture_name_for_id(query, id, &length) else { return "" }
        return string(pointer, length)
    }

    static func stringValue(_ query: OpaquePointer, _ id: UInt32) -> String {
        var length: UInt32 = 0
        guard let pointer = ts_query_string_value_for_id(query, id, &length) else { return "" }
        return string(pointer, length)
    }

    private static func string(_ pointer: UnsafePointer<CChar>, _ length: UInt32) -> String {
        let buffer = UnsafeRawBufferPointer(start: UnsafeRawPointer(pointer), count: Int(length))
        return String(decoding: buffer, as: UTF8.self)
    }

    private enum Argument {
        case capture(UInt32)
        case string(String)
    }

    /// Reads the predicates of `pattern`. A pattern whose regular expression cannot be compiled is disabled (its
    /// matches are dropped); unknown predicates and directives (`#set!`, `#is?`, ...) are ignored.
    private static func patternInfo(_ query: OpaquePointer, _ pattern: UInt32) -> TreeSitterPatternInfo {
        var stepCount: UInt32 = 0
        guard let steps = ts_query_predicates_for_pattern(query, pattern, &stepCount), stepCount > 0 else {
            return TreeSitterPatternInfo(predicates: [], disabled: false)
        }
        var predicates: [TreeSitterPredicate] = []
        var disabled = false
        var current: [Argument] = []
        var index = 0
        let count = Int(stepCount)
        while index < count {
            let step = steps[index]
            index += 1
            if step.type.rawValue == TSQueryPredicateStepTypeDone.rawValue {
                if let first = current.first, case .string(let name) = first {
                    switch makePredicate(name: name, arguments: Array(current.dropFirst())) {
                    case .some(.some(let predicate)): predicates.append(predicate)
                    case .some(.none): disabled = true
                    case .none: break
                    }
                }
                current = []
            } else if step.type.rawValue == TSQueryPredicateStepTypeCapture.rawValue {
                current.append(.capture(step.value_id))
            } else {
                current.append(.string(stringValue(query, step.value_id)))
            }
        }
        return TreeSitterPatternInfo(predicates: predicates, disabled: disabled)
    }

    /// nil: predicate not supported (ignored); .some(nil): supported but unusable (disable the pattern).
    private static func makePredicate(name: String, arguments: [Argument]) -> TreeSitterPredicate?? {
        guard let first = arguments.first, case .capture(let capture) = first else { return nil }
        let rest = Array(arguments.dropFirst())
        var strings: [String] = []
        for argument in rest {
            if case .string(let value) = argument { strings.append(value) }
        }
        switch name {
        case "eq?", "not-eq?", "any-eq?", "any-not-eq?":
            guard rest.count == 1 else { return nil }
            let negated = name.contains("not-")
            let anyNode = name.hasPrefix("any-")
            switch rest[0] {
            case .capture(let other):
                return .some(TreeSitterPredicate.capturesEqual(capture: capture, other: other, negated: negated, anyNode: anyNode))
            case .string(let value):
                return .some(TreeSitterPredicate.textEquals(capture: capture, value: value, negated: negated, anyNode: anyNode))
            }
        case "match?", "not-match?", "any-match?", "any-not-match?",
             "lua-match?", "not-lua-match?", "any-lua-match?", "any-not-lua-match?",
             "vim-match?", "not-vim-match?":
            guard rest.count == 1, strings.count == 1 else { return nil }
            var pattern = strings[0]
            if name.contains("lua-") {
                guard let converted = TreeSitterHighlighter.icuPattern(fromLuaPattern: pattern) else { return .some(nil) }
                pattern = converted
            }
            guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return .some(nil) }
            return .some(TreeSitterPredicate.matches(capture: capture, regex: regex, negated: name.contains("not-"), anyNode: name.hasPrefix("any-")))
        case "any-of?", "not-any-of?":
            guard !strings.isEmpty, strings.count == rest.count else { return nil }
            return .some(TreeSitterPredicate.anyOf(capture: capture, values: Set(strings), negated: name.hasPrefix("not-")))
        case "has-parent?", "not-has-parent?", "has-ancestor?", "not-has-ancestor?":
            guard !strings.isEmpty, strings.count == rest.count else { return nil }
            return .some(TreeSitterPredicate.parent(capture: capture, types: Set(strings), negated: name.hasPrefix("not-"),
                                 ancestor: name.hasSuffix("ancestor?")))
        default:
            return nil
        }
    }
}

private struct TreeSitterPatternInfo {
    let predicates: [TreeSitterPredicate]
    let disabled: Bool
}

/// One span before sorting.
private struct TreeSitterCollectedSpan {
    let start: Int
    let end: Int
    let pattern: Int
    let sequence: Int
    let token: HighlightToken
}

/// The text of the document being highlighted, for predicates.
private struct TreeSitterMatchContext {
    let units: [UInt16]

    func text(of node: TSNode) -> String {
        let start = Int(ts_node_start_byte(node)) / 2
        let end = Int(ts_node_end_byte(node)) / 2
        guard start >= 0, start <= end, end <= units.count else { return "" }
        return String(decoding: units[start..<end], as: UTF16.self)
    }
}

/// A text predicate of a query pattern.
private enum TreeSitterPredicate {
    case textEquals(capture: UInt32, value: String, negated: Bool, anyNode: Bool)
    case capturesEqual(capture: UInt32, other: UInt32, negated: Bool, anyNode: Bool)
    case matches(capture: UInt32, regex: NSRegularExpression, negated: Bool, anyNode: Bool)
    case anyOf(capture: UInt32, values: Set<String>, negated: Bool)
    case parent(capture: UInt32, types: Set<String>, negated: Bool, ancestor: Bool)

    func holds(captures: UnsafeBufferPointer<TSQueryCapture>, context: TreeSitterMatchContext) -> Bool {
        switch self {
        case let .textEquals(capture, value, negated, anyNode):
            return check(nodes(capture, captures), anyNode: anyNode) { node in
                (context.text(of: node) == value) != negated
            }
        case let .capturesEqual(capture, other, negated, anyNode):
            guard let otherNode = nodes(other, captures).first else { return true }
            let otherText = context.text(of: otherNode)
            return check(nodes(capture, captures), anyNode: anyNode) { node in
                (context.text(of: node) == otherText) != negated
            }
        case let .matches(capture, regex, negated, anyNode):
            return check(nodes(capture, captures), anyNode: anyNode) { node in
                let text = context.text(of: node) as NSString
                let found = regex.firstMatch(in: text as String, options: [], range: NSRange(location: 0, length: text.length)) != nil
                return found != negated
            }
        case let .anyOf(capture, values, negated):
            return check(nodes(capture, captures), anyNode: false) { node in
                values.contains(context.text(of: node)) != negated
            }
        case let .parent(capture, types, negated, ancestor):
            return check(nodes(capture, captures), anyNode: false) { node in
                var found = false
                var current = ts_node_parent(node)
                while !ts_node_is_null(current) {
                    if let type = ts_node_type(current), types.contains(String(cString: type)) {
                        found = true
                        break
                    }
                    if !ancestor { break }
                    current = ts_node_parent(current)
                }
                return found != negated
            }
        }
    }

    private func nodes(_ capture: UInt32, _ captures: UnsafeBufferPointer<TSQueryCapture>) -> [TSNode] {
        var result: [TSNode] = []
        for item in captures where item.index == capture {
            result.append(item.node)
        }
        return result
    }

    /// All nodes must satisfy `test` (or, with `anyNode`, at least one); a capture without nodes passes.
    private func check(_ nodes: [TSNode], anyNode: Bool, _ test: (TSNode) -> Bool) -> Bool {
        if nodes.isEmpty { return true }
        if anyNode { return nodes.contains(where: test) }
        return nodes.allSatisfy(test)
    }
}
