import Foundation

/// Postfix templates: typing `names.for` and accepting `for` rewrites the expression, like IntelliJ's postfix
/// completion. Data-driven: add a row to `table`; `$EXPR` stands for the expression, other tokens are snippet syntax.
enum PostfixTemplates {
    /// One template: `key` is typed after the dot, `bodies` maps a normalized language (see
    /// `SnippetLibrary.normalizedLanguage`) to its snippet body.
    struct Row {
        let key: String
        let title: String
        let bodies: [String: String]
    }

    /// A match at the caret: the expression, the typed key prefix, and the range a choice replaces.
    struct Match: Equatable {
        let expression: String
        let keyPrefix: String
        /// Expression, dot and typed key.
        let range: NSRange
    }

    private static func group(_ languages: [String], _ body: String) -> [String: String] {
        Dictionary(uniqueKeysWithValues: languages.map { ($0, body) })
    }

    private static func merge(_ parts: [String: String]...) -> [String: String] {
        parts.reduce(into: [:]) { result, part in result.merge(part) { _, new in new } }
    }

    private static let braceIf = ["swift", "go", "rust"]
    private static let parenIf = ["javascript", "typescript", "java", "c", "cpp", "csharp", "php", "dart", "kotlin"]

    static let table: [Row] = [
        Row(key: "if", title: "if expr { }", bodies: merge(
            group(braceIf, "if $EXPR {\n    $0\n}"),
            group(parenIf, "if ($EXPR) {\n    $0\n}"),
            ["python": "if $EXPR:\n    $0", "ruby": "if $EXPR\n  $0\nend", "lua": "if $EXPR then\n  $0\nend"])),
        Row(key: "else", title: "if !expr { }", bodies: merge(
            group(braceIf, "if !$EXPR {\n    $0\n}"),
            group(parenIf, "if (!$EXPR) {\n    $0\n}"),
            ["python": "if not $EXPR:\n    $0", "ruby": "unless $EXPR\n  $0\nend", "lua": "if not $EXPR then\n  $0\nend"])),
        Row(key: "not", title: "!expr", bodies: merge(
            group(braceIf + parenIf, "!$EXPR"), ["python": "not $EXPR", "ruby": "!$EXPR", "lua": "not $EXPR"])),
        Row(key: "while", title: "while expr { }", bodies: merge(
            group(braceIf, "while $EXPR {\n    $0\n}"),
            group(parenIf, "while ($EXPR) {\n    $0\n}"),
            ["python": "while $EXPR:\n    $0", "ruby": "while $EXPR\n  $0\nend", "lua": "while $EXPR do\n  $0\nend"])),
        Row(key: "for", title: "for item in expr", bodies: [
            "swift": "for ${1:item} in $EXPR {\n    $0\n}",
            "rust": "for ${1:item} in $EXPR {\n    $0\n}",
            "go": "for ${1:_}, ${2:item} := range $EXPR {\n    $0\n}",
            "python": "for ${1:item} in $EXPR:\n    $0",
            "ruby": "$EXPR.each do |${1:item}|\n  $0\nend",
            "lua": "for ${1:_}, ${2:item} in ipairs($EXPR) do\n  $0\nend",
            "javascript": "for (const ${1:item} of $EXPR) {\n  $0\n}",
            "typescript": "for (const ${1:item} of $EXPR) {\n  $0\n}",
            "java": "for (var ${1:item} : $EXPR) {\n    $0\n}",
            "kotlin": "for (${1:item} in $EXPR) {\n    $0\n}",
            "csharp": "foreach (var ${1:item} in $EXPR) {\n    $0\n}",
            "dart": "for (final ${1:item} in $EXPR) {\n  $0\n}",
            "php": "foreach ($EXPR as $${1:item}) {\n    $0\n}"]),
        Row(key: "var", title: "declare a variable", bodies: [
            "swift": "let ${1:name} = $EXPR", "rust": "let ${1:name} = $EXPR;", "go": "${1:name} := $EXPR",
            "python": "${1:name} = $EXPR", "ruby": "${1:name} = $EXPR", "lua": "local ${1:name} = $EXPR",
            "javascript": "const ${1:name} = $EXPR;", "typescript": "const ${1:name} = $EXPR;",
            "java": "var ${1:name} = $EXPR;", "kotlin": "val ${1:name} = $EXPR", "csharp": "var ${1:name} = $EXPR;",
            "dart": "final ${1:name} = $EXPR;"]),
        Row(key: "return", title: "return expr", bodies: merge(
            group(["swift", "python", "ruby", "go", "lua", "kotlin"], "return $EXPR"),
            group(["rust", "javascript", "typescript", "java", "c", "cpp", "csharp", "php", "dart"], "return $EXPR;"))),
        Row(key: "print", title: "print expr", bodies: [
            "swift": "print($EXPR)", "python": "print($EXPR)", "kotlin": "println($EXPR)", "lua": "print($EXPR)",
            "ruby": "puts $EXPR", "go": "fmt.Println($EXPR)", "rust": "println!(\"{:?}\", $EXPR);",
            "javascript": "console.log($EXPR);", "typescript": "console.log($EXPR);",
            "java": "System.out.println($EXPR);", "csharp": "Console.WriteLine($EXPR);", "dart": "print($EXPR);",
            "php": "var_dump($EXPR);"]),
        Row(key: "iflet", title: "if let value = expr", bodies: ["swift": "if let ${1:value} = $EXPR {\n    $0\n}",
                                                                "rust": "if let Some(${1:value}) = $EXPR {\n    $0\n}"]),
        Row(key: "guard", title: "guard let value = expr else", bodies: ["swift": "guard let ${1:value} = $EXPR else {\n    $0\n}"]),
        Row(key: "par", title: "(expr)", bodies: group(
            ["swift", "go", "rust", "python", "ruby", "lua", "javascript", "typescript", "java", "c", "cpp", "csharp", "php", "dart", "kotlin"],
            "($EXPR)"))
    ]

    /// The expression before `.key` at `caret`, or nil. The expression is an identifier chain with balanced
    /// `()`/`[]` groups (`user.items[0]`, `make(a, b)`); it is rejected when empty, numeric only, or contains `$`.
    static func match(in text: String, caret: Int) -> Match? {
        let ns = text as NSString
        guard caret >= 0, caret <= ns.length else { return nil }
        var keyStart = caret
        while keyStart > 0, isWord(ns.character(at: keyStart - 1)) { keyStart -= 1 }
        guard keyStart > 1, ns.character(at: keyStart - 1) == dot else { return nil }
        let exprEnd = keyStart - 1
        var start = exprEnd
        var depth: [unichar] = []
        while start > 0 {
            let c = ns.character(at: start - 1)
            if c == closeParen || c == closeBracket {
                depth.append(c == closeParen ? openParen : openBracket)
            } else if c == openParen || c == openBracket {
                guard depth.last == c else { break }
                depth.removeLast()
            } else if depth.isEmpty && !(isWord(c) || c == dot || c == bang || c == question) {
                break
            } else if !depth.isEmpty && (c == 10 || c == 13) {
                return nil
            }
            start -= 1
        }
        guard depth.isEmpty, start < exprEnd else { return nil }
        let expression = ns.substring(with: NSRange(location: start, length: exprEnd - start))
        guard !expression.contains("$"), !expression.hasPrefix("."),
              expression.contains(where: { $0.isLetter || $0 == "_" || $0 == ")" || $0 == "]" }) else { return nil }
        return Match(expression: expression, keyPrefix: ns.substring(with: NSRange(location: keyStart, length: caret - keyStart)),
                     range: NSRange(location: start, length: caret - start))
    }

    /// Snippets for `match` in the language: rows whose key starts with the typed prefix and that have a body.
    static func snippets(for match: Match, languageId: String?) -> [Snippet] {
        guard let language = SnippetLibrary.normalizedLanguage(languageId) else { return [] }
        let needle = match.keyPrefix.lowercased()
        return table.compactMap { row in
            guard row.key.hasPrefix(needle), let body = row.bodies[language] else { return nil }
            return Snippet(trigger: row.key, title: row.title, detail: "Postfix template",
                           body: body.replacingOccurrences(of: "$EXPR", with: match.expression))
        }
    }

    private static let dot = unichar(UInt8(ascii: "."))
    private static let bang = unichar(UInt8(ascii: "!"))
    private static let question = unichar(UInt8(ascii: "?"))
    private static let openParen = unichar(UInt8(ascii: "("))
    private static let closeParen = unichar(UInt8(ascii: ")"))
    private static let openBracket = unichar(UInt8(ascii: "["))
    private static let closeBracket = unichar(UInt8(ascii: "]"))

    private static func isWord(_ c: unichar) -> Bool {
        (c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 95
    }
}
