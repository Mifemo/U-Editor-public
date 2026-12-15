import Foundation

// MARK: - Model

/// A completion snippet: typing `trigger` and accepting the completion inserts `body`.
///
/// Body syntax (a small subset of the TextMate / VS Code snippet syntax):
/// - `${1:default}` — tab stop 1 with default text (defaults may contain balanced `{}` and nested placeholders)
/// - `${1}` or `$1` — tab stop 1 without default; a repeated number mirrors the default of its definition
/// - `$0` — the final caret position
/// Every other `$` (e.g. `$$`, `$x$`, `"$@"`) and every backslash is literal, so LaTeX bodies need no escaping.
struct Snippet: Equatable, Identifiable {
    let trigger: String      // what the user types, e.g. "table", "\\frac", "fig"
    let title: String        // shown in the popup
    let detail: String       // short description
    let body: String         // text to insert; placeholders as ${1:default}, ${2}, $0 (final caret)
    var id: String { trigger + "|" + title }
}

/// A snippet body with its placeholders resolved.
struct ExpandedSnippet: Equatable {
    /// The body with placeholders replaced by their defaults.
    let text: String
    /// UTF-16 ranges relative to the start of `text`, in tab-stop order (1, 2, 3 ...); `$0` last
    /// (an empty range unless it has a default). Empty when the body has no placeholders.
    /// No implicit final stop is added when the body has no `$0`.
    let placeholders: [NSRange]
    /// For each placeholder (same order), the other places its number repeats (`[^${1:1}] … [^$1]:`). The editor
    /// copies the field's text there when the field is left.
    var mirrors: [[NSRange]] = []
}

extension Snippet {
    /// Resolves the placeholders. Continuation lines (everything after a newline) are prefixed with
    /// `indentation`, so a multi-line body keeps the indentation of the line it is inserted into.
    func expand(indentation: String = "") -> ExpandedSnippet {
        var firstPass = SnippetBodyParser(body: body, indentation: indentation, mirrorDefaults: [:])
        firstPass.run()
        var secondPass = SnippetBodyParser(body: body, indentation: indentation, mirrorDefaults: firstPass.defaults)
        secondPass.run()
        return secondPass.result()
    }
}

/// Parses a snippet body. Run twice: the first pass collects the defaults of every tab stop, the second
/// pass uses them for mirrors (`$1` / `${1}` repeating a stop that is defined as `${1:default}`).
private struct SnippetBodyParser {
    let chars: [Character]
    let indentation: String
    let mirrorDefaults: [Int: String]
    var output: String
    /// UTF-16 length of `output`.
    var length: Int
    var stops: [Int: NSRange]
    /// Every range each number was emitted at (definitions and repeats).
    var occurrences: [Int: [NSRange]]
    var definedStops: Set<Int>
    var defaults: [Int: String]

    init(body: String, indentation: String, mirrorDefaults: [Int: String]) {
        self.chars = Array(body)
        self.indentation = indentation
        self.mirrorDefaults = mirrorDefaults
        self.output = ""
        self.length = 0
        self.stops = [:]
        self.occurrences = [:]
        self.definedStops = []
        self.defaults = [:]
    }

    mutating func run() {
        _ = parse(from: 0, nested: false)
    }

    func result() -> ExpandedSnippet {
        let numbers = stops.keys.filter { $0 > 0 }.sorted()
        var ranges: [NSRange] = []
        var mirrors: [[NSRange]] = []
        for number in numbers {
            if let range = stops[number] {
                ranges.append(range)
                mirrors.append((occurrences[number] ?? []).filter { !NSEqualRanges($0, range) })
            }
        }
        if let finalStop = stops[0] {
            ranges.append(finalStop)
            mirrors.append([])
        }
        return ExpandedSnippet(text: output, placeholders: ranges, mirrors: mirrors)
    }

    private mutating func emit(_ string: String) {
        output += string
        length += (string as NSString).length
    }

    private mutating func emit(character: Character) {
        if character == "\n" {
            emit("\n" + indentation)
        } else {
            emit(String(character))
        }
    }

    private func readNumber(from start: Int) -> (value: Int, end: Int)? {
        var index = start
        var value = 0
        while index < chars.count {
            let character = chars[index]
            guard character.isASCII, let digit = character.wholeNumberValue else { break }
            value = min(value * 10 + digit, 100_000)
            index += 1
        }
        if index == start { return nil }
        return (value: value, end: index)
    }

    private mutating func record(_ number: Int, range: NSRange, isDefinition: Bool) {
        occurrences[number, default: []].append(range)
        if stops[number] == nil {
            stops[number] = range
            if isDefinition { definedStops.insert(number) }
        } else if isDefinition && !definedStops.contains(number) {
            // A definition wins over a mirror that appeared before it.
            stops[number] = range
            definedStops.insert(number)
        }
    }

    /// Emits text until the end of the body, or (when `nested`) until the `}` that closes the
    /// enclosing placeholder default. Returns the index after the consumed text.
    private mutating func parse(from start: Int, nested: Bool) -> Int {
        var index = start
        var depth = 0
        while index < chars.count {
            let character = chars[index]
            if character == "$", let next = parsePlaceholder(at: index) {
                index = next
                continue
            }
            if nested {
                if character == "{" {
                    depth += 1
                } else if character == "}" {
                    if depth == 0 { return index + 1 }
                    depth -= 1
                }
            }
            emit(character: character)
            index += 1
        }
        return index
    }

    /// Parses a placeholder starting at the `$` at `index`. Returns nil when the `$` is literal.
    private mutating func parsePlaceholder(at index: Int) -> Int? {
        let after = index + 1
        guard after < chars.count else { return nil }
        // $1
        if let number = readNumber(from: after) {
            let start = length
            emit(mirrorDefaults[number.value] ?? "")
            record(number.value, range: NSRange(location: start, length: length - start), isDefinition: false)
            return number.end
        }
        // ${1} or ${1:default}
        guard chars[after] == "{", let number = readNumber(from: after + 1), number.end < chars.count else {
            return nil
        }
        let terminator = chars[number.end]
        if terminator == "}" {
            let start = length
            emit(mirrorDefaults[number.value] ?? "")
            record(number.value, range: NSRange(location: start, length: length - start), isDefinition: false)
            return number.end + 1
        }
        if terminator == ":" {
            let start = length
            let next = parse(from: number.end + 1, nested: true)
            let text = (output as NSString).substring(from: start)
            if defaults[number.value] == nil && !text.isEmpty {
                defaults[number.value] = text
            }
            record(number.value, range: NSRange(location: start, length: length - start), isDefinition: true)
            return next
        }
        return nil
    }
}

// MARK: - Library

enum SnippetLibrary {

    /// Maps editor language ids and file extensions to the library's language keys
    /// ("markdown", "latex", "html", "swift", "python", "javascript", "typescript", "c", "cpp", "go",
    /// "rust", "java", "shell", "ruby", "php", "kotlin", "csharp", "dart", "lua"). Unknown languages and nil map to nil.
    static func normalizedLanguage(_ languageId: String?) -> String? {
        guard let raw = languageId?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !raw.isEmpty else {
            return nil
        }
        switch raw {
        case "markdown", "md", "mdown", "mkd", "mkdn", "gfm":
            return "markdown"
        case "latex", "tex", "ltx", "sty", "cls":
            return "latex"
        case "html", "htm", "xhtml":
            return "html"
        case "swift":
            return "swift"
        case "python", "py", "python3":
            return "python"
        case "javascript", "js", "jsx", "mjs", "cjs", "javascriptreact":
            return "javascript"
        case "typescript", "ts", "tsx", "typescriptreact":
            return "typescript"
        case "c", "h":
            return "c"
        case "cpp", "c++", "cc", "cxx", "hpp", "hh", "hxx":
            return "cpp"
        case "go", "golang":
            return "go"
        case "rust", "rs":
            return "rust"
        case "java":
            return "java"
        case "shell", "sh", "bash", "zsh", "ksh", "shellscript":
            return "shell"
        case "ruby", "rb":
            return "ruby"
        case "php":
            return "php"
        case "kotlin", "kt", "kts":
            return "kotlin"
        case "csharp", "c#", "cs":
            return "csharp"
        case "dart":
            return "dart"
        case "lua":
            return "lua"
        default:
            return nil
        }
    }

    /// All snippets for a language: the user's own (`UserSnippets`) first, then the built-in ones. Unknown languages
    /// (and nil) have no snippets.
    static func snippets(forLanguage languageId: String?) -> [Snippet] {
        UserSnippets.snippets(forLanguage: languageId) + builtInSnippets(forLanguage: languageId)
    }

    static func builtInSnippets(forLanguage languageId: String?) -> [Snippet] {
        switch normalizedLanguage(languageId) ?? "" {
        case "markdown": return markdownSnippets
        case "latex": return latexSnippets
        case "html": return htmlSnippets
        case "swift": return swiftSnippets
        case "python": return pythonSnippets
        case "javascript": return javascriptSnippets
        case "typescript": return typescriptSnippets
        case "c": return cSnippets
        case "cpp": return cppSnippets
        case "go": return goSnippets
        case "rust": return rustSnippets
        case "java": return javaSnippets
        case "shell": return shellSnippets
        case "ruby": return rubySnippets
        case "php": return phpSnippets
        case "kotlin": return kotlinSnippets
        case "csharp": return csharpSnippets
        case "dart": return dartSnippets
        case "lua": return luaSnippets
        default: return []
        }
    }

    /// Case-insensitive matching: exact matches first, then prefix matches, then triggers that merely
    /// contain the prefix; library order within each group. An empty prefix returns the whole list.
    /// LaTeX: a prefix starting with a backslash only matches triggers starting with a backslash; a prefix
    /// without one is compared with the triggers' leading backslash ignored ("fr" finds "\frac").
    static func matches(prefix: String, languageId: String?, limit: Int = 50) -> [Snippet] {
        guard limit > 0 else { return [] }
        let all = snippets(forLanguage: languageId)
        if prefix.isEmpty { return Array(all.prefix(limit)) }
        let isLatex = normalizedLanguage(languageId) == "latex"
        let query = prefix.lowercased()
        let queryHasBackslash = prefix.hasPrefix("\\")
        var ranked: [(rank: Int, index: Int, snippet: Snippet)] = []
        for (index, snippet) in all.enumerated() {
            var key = snippet.trigger
            if isLatex {
                let keyHasBackslash = key.hasPrefix("\\")
                if queryHasBackslash {
                    if !keyHasBackslash { continue }
                } else if keyHasBackslash {
                    key = String(key.dropFirst())
                }
            }
            let lowerKey = key.lowercased()
            let rank: Int
            if key == prefix {
                rank = 0
            } else if lowerKey == query {
                rank = 1
            } else if key.hasPrefix(prefix) {
                rank = 2
            } else if lowerKey.hasPrefix(query) {
                rank = 3
            } else if lowerKey.range(of: query) != nil {
                rank = 4
            } else {
                continue
            }
            ranked.append((rank: rank, index: index, snippet: snippet))
        }
        ranked.sort { lhs, rhs in
            if lhs.rank != rhs.rank { return lhs.rank < rhs.rank }
            return lhs.index < rhs.index
        }
        return ranked.prefix(limit).map { $0.snippet }
    }

    /// Package names for `\usepackage{` completion (popular packages first), with a short description.
    static func latexPackages() -> [(name: String, description: String)] {
        packageCatalog
    }

    /// Packages whose name starts with `prefix` (case-insensitive), then those containing it.
    static func packageMatches(prefix: String, limit: Int = 50) -> [(name: String, description: String)] {
        guard limit > 0 else { return [] }
        if prefix.isEmpty { return Array(packageCatalog.prefix(limit)) }
        let query = prefix.lowercased()
        var prefixed: [(name: String, description: String)] = []
        var containing: [(name: String, description: String)] = []
        for entry in packageCatalog {
            let name = entry.name.lowercased()
            if name.hasPrefix(query) {
                prefixed.append(entry)
            } else if name.range(of: query) != nil {
                containing.append(entry)
            }
        }
        return Array((prefixed + containing).prefix(limit))
    }

    /// The word being typed before the caret (`location` is a UTF-16 offset). For LaTeX a leading
    /// backslash and a trailing `*` belong to the word, and inside `\usepackage{...}` the partial
    /// package name is returned (see `packagePrefix(in:at:)`).
    static func prefix(in text: String, at location: Int, languageId: String?) -> String {
        let string = text as NSString
        let caret = max(0, min(location, string.length))
        let isLatex = normalizedLanguage(languageId) == "latex"
        if isLatex, let packageName = packagePrefix(in: text, at: caret) {
            return packageName
        }
        var start = caret
        var hasStar = false
        if isLatex, start > 0, string.character(at: start - 1) == asciiStar {
            start -= 1
            hasStar = true
        }
        let wordEnd = start
        while start > 0, isWordUnit(string.character(at: start - 1)) {
            start -= 1
        }
        if hasStar && start == wordEnd { return "" }
        if isLatex, start > 0, string.character(at: start - 1) == asciiBackslash {
            // `\\word` is a line break followed by a word, not a command.
            let isLineBreak = start > 1 && string.character(at: start - 2) == asciiBackslash
            if !isLineBreak { start -= 1 }
        }
        return string.substring(with: NSRange(location: start, length: caret - start))
    }

    /// The partial package name when the caret is inside the braces of `\usepackage{...}`,
    /// `\usepackage[...]{...}` or `\RequirePackage{...}` — the text after the last comma, trimmed
    /// ("" right after `{` or `, `). nil anywhere else.
    static func packagePrefix(in text: String, at location: Int) -> String? {
        let string = text as NSString
        let caret = max(0, min(location, string.length))
        let scanLimit = 500

        // Back to the `{` that opens the argument; only package-list characters may lie in between.
        var open = caret
        while open > 0 {
            let unit = string.character(at: open - 1)
            if unit == asciiOpenBrace { break }
            if !isPackageArgumentUnit(unit) { return nil }
            open -= 1
            if caret - open > scanLimit { return nil }
        }
        guard open > 0 else { return nil }
        let bracePosition = open - 1
        var commandEnd = bracePosition

        // Optional `[options]` between the command and the brace.
        if commandEnd > 0 && string.character(at: commandEnd - 1) == asciiCloseBracket {
            var index = commandEnd - 1
            var found = false
            while index > 0 {
                index -= 1
                let unit = string.character(at: index)
                if unit == asciiOpenBracket {
                    found = true
                    break
                }
                if unit == asciiCloseBracket || unit == asciiOpenBrace || unit == asciiCloseBrace
                    || unit == asciiBackslash || unit == asciiNewline {
                    return nil
                }
                if bracePosition - index > scanLimit { return nil }
            }
            guard found else { return nil }
            commandEnd = index
        }

        var isPackageCommand = false
        for command in ["\\usepackage", "\\RequirePackage"] {
            let commandLength = (command as NSString).length
            if commandEnd >= commandLength,
               string.substring(with: NSRange(location: commandEnd - commandLength, length: commandLength)) == command {
                isPackageCommand = true
                break
            }
        }
        guard isPackageCommand else { return nil }

        let argument = string.substring(with: NSRange(location: open, length: caret - open))
        let current = argument.components(separatedBy: ",").last ?? argument
        return current.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Character helpers

    private static let asciiBackslash: unichar = 0x5C
    private static let asciiStar: unichar = 0x2A
    private static let asciiOpenBrace: unichar = 0x7B
    private static let asciiCloseBrace: unichar = 0x7D
    private static let asciiOpenBracket: unichar = 0x5B
    private static let asciiCloseBracket: unichar = 0x5D
    private static let asciiNewline: unichar = 0x0A

    private static func isWordUnit(_ unit: unichar) -> Bool {
        if unit == 0x5F { return true } // _
        guard let scalar = Unicode.Scalar(unit) else { return false }
        return CharacterSet.alphanumerics.contains(scalar)
    }

    private static func isPackageArgumentUnit(_ unit: unichar) -> Bool {
        switch unit {
        case 0x30...0x39, 0x41...0x5A, 0x61...0x7A: // digits, letters
            return true
        case 0x2D, 0x5F, 0x2E, 0x2C, 0x20, 0x09, 0x0A, 0x0D: // - _ . , space tab newline return
            return true
        default:
            return false
        }
    }

    private static func snippet(_ trigger: String, _ title: String, _ detail: String, _ body: String) -> Snippet {
        Snippet(trigger: trigger, title: title, detail: detail, body: body)
    }

    /// Joins lines with "\n" (keeps raw-string LaTeX bodies readable).
    private static func lines(_ parts: String...) -> String {
        parts.joined(separator: "\n")
    }

    // MARK: - Markdown

    private static let markdownSnippets: [Snippet] = [
        // Headings
        snippet("h1", "Heading 1", "# Heading", "# ${1:Heading}"),
        snippet("h2", "Heading 2", "## Heading", "## ${1:Heading}"),
        snippet("h3", "Heading 3", "### Heading", "### ${1:Heading}"),
        snippet("h4", "Heading 4", "#### Heading", "#### ${1:Heading}"),
        snippet("h5", "Heading 5", "##### Heading", "##### ${1:Heading}"),
        snippet("h6", "Heading 6", "###### Heading", "###### ${1:Heading}"),
        // Inline formatting
        snippet("bold", "Bold", "**bold**", "**${1:bold}**"),
        snippet("italic", "Italic", "*italic*", "*${1:italic}*"),
        snippet("strike", "Strikethrough", "~~text~~", "~~${1:strikethrough}~~"),
        snippet("code", "Inline code", "`code`", "`${1:code}`"),
        snippet("kbd", "Keyboard key", "<kbd>key</kbd>", "<kbd>${1:key}</kbd>"),
        snippet("mark", "Highlight", "<mark>text</mark>", "<mark>${1:highlight}</mark>"),
        snippet("sup", "Superscript", "<sup>text</sup>", "<sup>${1:text}</sup>"),
        snippet("sub", "Subscript", "<sub>text</sub>", "<sub>${1:text}</sub>"),
        snippet("br", "Line break", "<br>", "<br>"),
        snippet("comment", "Comment", "<!-- comment -->", "<!-- ${1:comment} -->"),
        // Code blocks
        snippet("codeblock", "Code block", "```language", "```${1:language}\n$0\n```"),
        snippet("swift", "Swift code block", "```swift", "```swift\n$0\n```"),
        snippet("js", "JavaScript code block", "```javascript", "```javascript\n$0\n```"),
        snippet("ts", "TypeScript code block", "```typescript", "```typescript\n$0\n```"),
        snippet("typescript", "TypeScript code block", "```typescript", "```typescript\n$0\n```"),
        snippet("python", "Python code block", "```python", "```python\n$0\n```"),
        snippet("bash", "Bash code block", "```bash", "```bash\n$0\n```"),
        snippet("shell", "Shell code block", "```shell", "```shell\n$0\n```"),
        snippet("json", "JSON code block", "```json", "```json\n$0\n```"),
        snippet("html", "HTML code block", "```html", "```html\n$0\n```"),
        snippet("css", "CSS code block", "```css", "```css\n$0\n```"),
        snippet("sql", "SQL code block", "```sql", "```sql\n$0\n```"),
        snippet("rust", "Rust code block", "```rust", "```rust\n$0\n```"),
        snippet("go", "Go code block", "```go", "```go\n$0\n```"),
        snippet("c", "C code block", "```c", "```c\n$0\n```"),
        snippet("cpp", "C++ code block", "```cpp", "```cpp\n$0\n```"),
        snippet("java", "Java code block", "```java", "```java\n$0\n```"),
        snippet("kotlin", "Kotlin code block", "```kotlin", "```kotlin\n$0\n```"),
        snippet("ruby", "Ruby code block", "```ruby", "```ruby\n$0\n```"),
        snippet("php", "PHP code block", "```php", "```php\n$0\n```"),
        snippet("yml", "YAML code block", "```yaml", "```yaml\n$0\n```"),
        snippet("xml", "XML code block", "```xml", "```xml\n$0\n```"),
        snippet("mermaid", "Mermaid diagram", "```mermaid graph", "```mermaid\ngraph ${1:TD}\n    ${2:A} --> ${3:B}\n```"),
        snippet("diff", "Diff block", "```diff", "```diff\n- ${1:removed}\n+ ${2:added}\n```"),
        snippet("calc", "Calc block", "```calc — evaluated line by line",
                "```calc\nprice = ${1:12.50}\nqty = ${2:4}\nprice * qty\n$0\n```"),
        // Links and media
        snippet("link", "Link", "[text](url)", "[${1:text}](${2:url})"),
        snippet("image", "Image", "![alt](image.png)", "![${1:alt text}](${2:image.png})"),
        snippet("ref", "Reference link", "[text][ref] + definition", "[${1:text}][${2:ref}]\n\n[${2}]: ${3:url}"),
        snippet("anchor", "Anchor", "<a id=\"...\"></a>", "<a id=\"${1:anchor}\"></a>"),
        snippet("video", "Video", "<video src=\"...\">", "<video src=\"${1:video.mp4}\" controls></video>"),
        // Block elements
        snippet("quote", "Blockquote", "> quote", "> ${1:quote}"),
        snippet("ul", "Bullet list", "- item", "- ${1:item}\n- ${2:item}\n- ${3:item}"),
        snippet("ol", "Numbered list", "1. item", "1. ${1:item}\n2. ${2:item}\n3. ${3:item}"),
        snippet("task", "Task", "- [ ] task", "- [ ] ${1:task}"),
        snippet("todo", "Task list", "- [ ] task ×3", "- [ ] ${1:task}\n- [ ] ${2:task}\n- [ ] ${3:task}"),
        snippet("done", "Completed task", "- [x] task", "- [x] ${1:completed}"),
        // Tables
        snippet("table", "Table", "2 columns", "| ${1:Header} | ${2:Header} |\n| --- | --- |\n| ${3:Cell} | ${4:Cell} |"),
        snippet("table3", "Table (3 columns)", "3 columns",
                "| ${1:Col 1} | ${2:Col 2} | ${3:Col 3} |\n| --- | --- | --- |\n| ${4:Cell} | ${5:Cell} | ${6:Cell} |"),
        // Structure
        snippet("hr", "Horizontal rule", "---", "---\n"),
        snippet("toc", "Table of contents", "[TOC] marker", "[TOC]\n"),
        snippet("deflist", "Definition list", "Term + : definition", "${1:Term}\n: ${2:Definition}"),
        snippet("abbr", "Abbreviation", "*[ABBR]: expansion", "*[${1:HTML}]: ${2:HyperText Markup Language}"),
        snippet("center", "Centered block", "<div align=\"center\">", "<div align=\"center\">\n\n$0\n\n</div>"),
        snippet("pagebreak", "Page break", "Forces a page break when printing",
                "<div style=\"page-break-after: always;\"></div>\n"),
        snippet("front", "Front matter", "YAML: title, author, date, tags",
                "---\ntitle: ${1:Title}\nauthor: ${2:Author}\ndate: ${3:2024-01-01}\ntags: [${4}]\n---\n\n$0"),
        snippet("yaml", "Front matter (short)", "YAML: title, date", "---\ntitle: ${1:Title}\ndate: ${2:2024-01-01}\n---\n\n$0"),
        snippet("fn", "Footnote", "[^1] + definition", "[^${1:1}]\n\n[^${1}]: ${2:footnote text}"),
        // Math
        snippet("math", "Inline math", "$x$", "$${1:x}$"),
        snippet("mathblock", "Math block", "$$ … $$", "$$\n${1:E = mc^2}\n$$"),
        // Collapsible
        snippet("details", "Collapsible section", "<details><summary>",
                "<details>\n<summary>${1:Summary}</summary>\n\n${2:Content}\n\n</details>"),
        // Alerts / admonitions (GitHub style)
        snippet("admonition", "Admonition", "> [!TYPE]", "> [!${1:NOTE}]\n> ${2:text}"),
        snippet("note", "Note", "> [!NOTE]", "> [!NOTE]\n> ${1:Note text}"),
        snippet("tip", "Tip", "> [!TIP]", "> [!TIP]\n> ${1:Tip text}"),
        snippet("warn", "Warning", "> [!WARNING]", "> [!WARNING]\n> ${1:Warning text}"),
        snippet("important", "Important", "> [!IMPORTANT]", "> [!IMPORTANT]\n> ${1:Important text}"),
        snippet("caution", "Caution", "> [!CAUTION]", "> [!CAUTION]\n> ${1:Caution text}"),
    ]

    // MARK: - LaTeX

    private static let latexSnippets: [Snippet] = latexStructureSnippets + latexMathSnippets
        + latexTextSnippets + latexEnvironmentSnippets + latexGreekSnippets

    private static let latexStructureSnippets: [Snippet] = [
        snippet("preamble", "Document skeleton", "article with common packages", lines(
            #"\documentclass[${1:12pt,a4paper}]{${2:article}}"#,
            #"\usepackage[utf8]{inputenc}"#,
            #"\usepackage[T1]{fontenc}"#,
            #"\usepackage{amsmath, amssymb}"#,
            #"\usepackage{graphicx}"#,
            #"\usepackage{hyperref}"#,
            "",
            #"\title{${3:Title}}"#,
            #"\author{${4:Author}}"#,
            #"\date{\today}"#,
            "",
            #"\begin{document}"#,
            #"\maketitle"#,
            "",
            "$0",
            "",
            #"\end{document}"#)),
        snippet("beamer", "Beamer presentation", "beamer skeleton with title frame", lines(
            #"\documentclass{beamer}"#,
            #"\usetheme{${1:Madrid}}"#,
            "",
            #"\title{${2:Title}}"#,
            #"\author{${3:Author}}"#,
            #"\date{\today}"#,
            "",
            #"\begin{document}"#,
            "",
            #"\begin{frame}"#,
            #"  \titlepage"#,
            #"\end{frame}"#,
            "",
            "$0",
            "",
            #"\end{document}"#)),
        snippet(#"\documentclass"#, #"\documentclass"#, "Document class", #"\documentclass[${1:12pt}]{${2:article}}"#),
        snippet(#"\usepackage"#, #"\usepackage"#, "Load a package", #"\usepackage{${1:package}}"#),
        snippet(#"\newcommand"#, #"\newcommand"#, "Define a command", #"\newcommand{\${1:name}}[${2:1}]{${3:definition}}"#),
        snippet(#"\renewcommand"#, #"\renewcommand"#, "Redefine a command", #"\renewcommand{\${1:name}}{${2:definition}}"#),
        snippet(#"\newenvironment"#, #"\newenvironment"#, "Define an environment",
                #"\newenvironment{${1:name}}{${2:before}}{${3:after}}"#),
        snippet(#"\newtheorem"#, #"\newtheorem"#, "Define a theorem style",
                #"\newtheorem{${1:theorem}}{${2:Theorem}}[${3:section}]"#),
        snippet(#"\input"#, #"\input"#, "Input a file", #"\input{${1:file}}"#),
        snippet(#"\include"#, #"\include"#, "Include a file (new page)", #"\include{${1:file}}"#),
        // Sectioning
        snippet(#"\part"#, #"\part"#, "Part", #"\part{${1:Title}}"#),
        snippet(#"\chapter"#, #"\chapter"#, "Chapter", #"\chapter{${1:Title}}"#),
        snippet(#"\section"#, #"\section"#, "Section", #"\section{${1:Title}}"#),
        snippet(#"\section*"#, #"\section*"#, "Unnumbered section", #"\section*{${1:Title}}"#),
        snippet(#"\subsection"#, #"\subsection"#, "Subsection", #"\subsection{${1:Title}}"#),
        snippet(#"\subsubsection"#, #"\subsubsection"#, "Subsubsection", #"\subsubsection{${1:Title}}"#),
        snippet(#"\paragraph"#, #"\paragraph"#, "Paragraph", #"\paragraph{${1:Title}}"#),
        snippet(#"\subparagraph"#, #"\subparagraph"#, "Subparagraph", #"\subparagraph{${1:Title}}"#),
        snippet(#"\maketitle"#, #"\maketitle"#, "Typeset the title", #"\maketitle"#),
        snippet(#"\tableofcontents"#, #"\tableofcontents"#, "Table of contents", #"\tableofcontents"#),
        snippet(#"\listoffigures"#, #"\listoffigures"#, "List of figures", #"\listoffigures"#),
        snippet(#"\listoftables"#, #"\listoftables"#, "List of tables", #"\listoftables"#),
        snippet(#"\appendix"#, #"\appendix"#, "Start the appendix", #"\appendix"#),
        snippet(#"\title"#, #"\title"#, "Document title", #"\title{${1:Title}}"#),
        snippet(#"\author"#, #"\author"#, "Document author", #"\author{${1:Author}}"#),
        snippet(#"\date"#, #"\date"#, "Document date", #"\date{${1:\today}}"#),
        snippet(#"\today"#, #"\today"#, "Current date", #"\today"#),
        snippet(#"\newpage"#, #"\newpage"#, "Page break", #"\newpage"#),
        snippet(#"\clearpage"#, #"\clearpage"#, "Flush floats and break page", #"\clearpage"#),
        snippet(#"\noindent"#, #"\noindent"#, "No paragraph indent", #"\noindent"#),
        snippet(#"\vspace"#, #"\vspace"#, "Vertical space", #"\vspace{${1:1em}}"#),
        snippet(#"\hspace"#, #"\hspace"#, "Horizontal space", #"\hspace{${1:1em}}"#),
        // References & bibliography
        snippet(#"\label"#, #"\label"#, "Label", #"\label{${1:key}}"#),
        snippet(#"\ref"#, #"\ref"#, "Reference", #"\ref{${1:key}}"#),
        snippet(#"\eqref"#, #"\eqref"#, "Equation reference", #"\eqref{${1:eq:key}}"#),
        snippet(#"\pageref"#, #"\pageref"#, "Page reference", #"\pageref{${1:key}}"#),
        snippet(#"\cref"#, #"\cref"#, "Clever reference (cleveref)", #"\cref{${1:key}}"#),
        snippet(#"\cite"#, #"\cite"#, "Citation", #"\cite{${1:key}}"#),
        snippet(#"\citep"#, #"\citep"#, "Parenthetical citation (natbib)", #"\citep{${1:key}}"#),
        snippet(#"\citet"#, #"\citet"#, "Textual citation (natbib)", #"\citet{${1:key}}"#),
        snippet(#"\footnote"#, #"\footnote"#, "Footnote", #"\footnote{${1:text}}"#),
        snippet(#"\url"#, #"\url"#, "URL", #"\url{${1:https://}}"#),
        snippet(#"\href"#, #"\href"#, "Hyperlink", #"\href{${1:url}}{${2:text}}"#),
        snippet(#"\bibliography"#, #"\bibliography"#, "BibTeX bibliography", #"\bibliography{${1:references}}"#),
        snippet(#"\bibliographystyle"#, #"\bibliographystyle"#, "BibTeX style", #"\bibliographystyle{${1:plain}}"#),
        snippet(#"\addbibresource"#, #"\addbibresource"#, "biblatex resource", #"\addbibresource{${1:references.bib}}"#),
        snippet(#"\printbibliography"#, #"\printbibliography"#, "biblatex bibliography", #"\printbibliography"#),
        // Figures
        snippet(#"\includegraphics"#, #"\includegraphics"#, "Insert an image",
                #"\includegraphics[width=${1:0.8}\textwidth]{${2:file}}"#),
        snippet(#"\caption"#, #"\caption"#, "Caption", #"\caption{${1:Caption}}"#),
        snippet(#"\centering"#, #"\centering"#, "Center contents", #"\centering"#),
        snippet(#"\item"#, #"\item"#, "List item", #"\item $0"#),
        snippet(#"\begin"#, #"\begin{…}"#, "Any environment", lines(
            #"\begin{${1:environment}}"#,
            "  $0",
            #"\end{${1}}"#)),
    ]

    private static let latexTextSnippets: [Snippet] = [
        snippet(#"\textbf"#, #"\textbf"#, "Bold", #"\textbf{${1:text}}"#),
        snippet(#"\textit"#, #"\textit"#, "Italic", #"\textit{${1:text}}"#),
        snippet(#"\texttt"#, #"\texttt"#, "Monospace", #"\texttt{${1:text}}"#),
        snippet(#"\textrm"#, #"\textrm"#, "Roman", #"\textrm{${1:text}}"#),
        snippet(#"\textsf"#, #"\textsf"#, "Sans serif", #"\textsf{${1:text}}"#),
        snippet(#"\textsc"#, #"\textsc"#, "Small caps", #"\textsc{${1:text}}"#),
        snippet(#"\underline"#, #"\underline"#, "Underline", #"\underline{${1:text}}"#),
        snippet(#"\emph"#, #"\emph"#, "Emphasis", #"\emph{${1:text}}"#),
        snippet(#"\textcolor"#, #"\textcolor"#, "Colored text (xcolor)", #"\textcolor{${1:red}}{${2:text}}"#),
        snippet(#"\verb"#, #"\verb"#, "Inline verbatim", #"\verb|${1:code}|"#),
        snippet(#"\lstinline"#, #"\lstinline"#, "Inline listing", #"\lstinline|${1:code}|"#),
        snippet(#"\frametitle"#, #"\frametitle"#, "Beamer frame title", #"\frametitle{${1:Title}}"#),
        snippet(#"\pause"#, #"\pause"#, "Beamer pause", #"\pause"#),
    ]

    private static let latexEnvironmentSnippets: [Snippet] = [
        snippet("document", "document", "Document body", lines(#"\begin{document}"#, "$0", #"\end{document}"#)),
        snippet("abstract", "abstract", "Abstract", lines(#"\begin{abstract}"#, "  $0", #"\end{abstract}"#)),
        // Lists
        snippet("itemize", "itemize", "Bullet list", lines(#"\begin{itemize}"#, #"  \item $0"#, #"\end{itemize}"#)),
        snippet("enumerate", "enumerate", "Numbered list", lines(#"\begin{enumerate}"#, #"  \item $0"#, #"\end{enumerate}"#)),
        snippet("description", "description", "Description list",
                lines(#"\begin{description}"#, #"  \item[${1:term}] ${2:description}"#, #"\end{description}"#)),
        // Floats
        snippet("figure", "figure", "Figure with image, caption and label", lines(
            #"\begin{figure}[${1:htbp}]"#,
            #"  \centering"#,
            #"  \includegraphics[width=${2:0.8}\textwidth]{${3:file}}"#,
            #"  \caption{${4:Caption}}"#,
            #"  \label{fig:${5:label}}"#,
            #"\end{figure}"#)),
        snippet("subfigure", "subfigure", "Sub-figure (subcaption)", lines(
            #"\begin{subfigure}{${1:0.45}\textwidth}"#,
            #"  \centering"#,
            #"  \includegraphics[width=\textwidth]{${2:file}}"#,
            #"  \caption{${3:Caption}}"#,
            #"\end{subfigure}"#)),
        snippet("table", "table", "Table float with tabular", lines(
            #"\begin{table}[${1:htbp}]"#,
            #"  \centering"#,
            #"  \begin{tabular}{${2:cc}}"#,
            #"    \hline"#,
            #"    ${3:Col 1} & ${4:Col 2} \\"#,
            #"    \hline"#,
            #"    ${5:Cell 1} & ${6:Cell 2} \\"#,
            #"    \hline"#,
            #"  \end{tabular}"#,
            #"  \caption{${7:Caption}}"#,
            #"  \label{tab:${8:label}}"#,
            #"\end{table}"#)),
        snippet("tabular", "tabular", "Tabular", lines(
            #"\begin{tabular}{${1:cc}}"#,
            #"  \hline"#,
            #"  ${2:a} & ${3:b} \\"#,
            #"  \hline"#,
            #"\end{tabular}"#)),
        // Math
        snippet("equation", "equation", "Numbered equation", lines(#"\begin{equation}"#, "  $0", #"\end{equation}"#)),
        snippet("equation*", "equation*", "Unnumbered equation", lines(#"\begin{equation*}"#, "  $0", #"\end{equation*}"#)),
        snippet("align", "align", "Aligned equations", lines(#"\begin{align}"#, #"  ${1:a} &= ${2:b} \\"#, "  $0", #"\end{align}"#)),
        snippet("align*", "align*", "Unnumbered aligned equations",
                lines(#"\begin{align*}"#, #"  ${1:a} &= ${2:b} \\"#, "  $0", #"\end{align*}"#)),
        snippet("gather", "gather", "Gathered equations", lines(#"\begin{gather}"#, "  $0", #"\end{gather}"#)),
        snippet("multline", "multline", "Multi-line equation", lines(#"\begin{multline}"#, "  $0", #"\end{multline}"#)),
        snippet("cases", "cases", "Piecewise definition", lines(
            #"\begin{cases}"#,
            #"  ${1:a} & \text{if } ${2:x > 0} \\"#,
            #"  ${3:b} & \text{otherwise}"#,
            #"\end{cases}"#)),
        snippet("pmatrix", "pmatrix", "Matrix (parentheses)", lines(
            #"\begin{pmatrix}"#,
            #"  ${1:a} & ${2:b} \\"#,
            #"  ${3:c} & ${4:d}"#,
            #"\end{pmatrix}"#)),
        snippet("bmatrix", "bmatrix", "Matrix (brackets)", lines(
            #"\begin{bmatrix}"#,
            #"  ${1:a} & ${2:b} \\"#,
            #"  ${3:c} & ${4:d}"#,
            #"\end{bmatrix}"#)),
        snippet("inline", "Inline math", "$…$", #"$${1:x}$"#),
        snippet("display", "Display math", #"\[ … \]"#, lines(#"\["#, "  $0", #"\]"#)),
        // Theorems
        snippet("theorem", "theorem", "Theorem", lines(#"\begin{theorem}"#, "  $0", #"\end{theorem}"#)),
        snippet("lemma", "lemma", "Lemma", lines(#"\begin{lemma}"#, "  $0", #"\end{lemma}"#)),
        snippet("proposition", "proposition", "Proposition", lines(#"\begin{proposition}"#, "  $0", #"\end{proposition}"#)),
        snippet("corollary", "corollary", "Corollary", lines(#"\begin{corollary}"#, "  $0", #"\end{corollary}"#)),
        snippet("definition", "definition", "Definition", lines(#"\begin{definition}"#, "  $0", #"\end{definition}"#)),
        snippet("remark", "remark", "Remark", lines(#"\begin{remark}"#, "  $0", #"\end{remark}"#)),
        snippet("proof", "proof", "Proof (amsthm)", lines(#"\begin{proof}"#, "  $0", #"\end{proof}"#)),
        // Layout
        snippet("minipage", "minipage", "Mini page", lines(#"\begin{minipage}{${1:0.45}\textwidth}"#, "  $0", #"\end{minipage}"#)),
        snippet("center", "center", "Centered block", lines(#"\begin{center}"#, "  $0", #"\end{center}"#)),
        snippet("flushleft", "flushleft", "Left-aligned block", lines(#"\begin{flushleft}"#, "  $0", #"\end{flushleft}"#)),
        snippet("flushright", "flushright", "Right-aligned block", lines(#"\begin{flushright}"#, "  $0", #"\end{flushright}"#)),
        snippet("quote", "quote", "Quotation", lines(#"\begin{quote}"#, "  $0", #"\end{quote}"#)),
        snippet("multicols", "multicols", "Columns (multicol)", lines(#"\begin{multicols}{${1:2}}"#, "  $0", #"\end{multicols}"#)),
        // Code
        snippet("verbatim", "verbatim", "Verbatim text", lines(#"\begin{verbatim}"#, "$0", #"\end{verbatim}"#)),
        snippet("lstlisting", "lstlisting", "Code listing (listings)",
                lines(#"\begin{lstlisting}[language=${1:Python}]"#, "$0", #"\end{lstlisting}"#)),
        snippet("minted", "minted", "Highlighted code (minted)", lines(#"\begin{minted}{${1:python}}"#, "$0", #"\end{minted}"#)),
        // Drawing
        snippet("tikzpicture", "tikzpicture", "TikZ drawing", lines(
            #"\begin{tikzpicture}"#,
            #"  \draw (${1:0,0}) -- (${2:1,1});"#,
            "  $0",
            #"\end{tikzpicture}"#)),
        // Beamer
        snippet("frame", "frame", "Beamer slide", lines(#"\begin{frame}{${1:Title}}"#, "  $0", #"\end{frame}"#)),
        snippet("columns", "columns", "Beamer columns", lines(
            #"\begin{columns}"#,
            #"  \begin{column}{${1:0.5}\textwidth}"#,
            "    $0",
            #"  \end{column}"#,
            #"\end{columns}"#)),
        snippet("block", "block", "Beamer block", lines(#"\begin{block}{${1:Title}}"#, "  $0", #"\end{block}"#)),
        // Bibliography
        snippet("thebibliography", "thebibliography", "Manual bibliography", lines(
            #"\begin{thebibliography}{${1:9}}"#,
            #"  \bibitem{${2:key}} $0"#,
            #"\end{thebibliography}"#)),
    ]

    private static let latexMathSnippets: [Snippet] = [
        snippet(#"\frac"#, #"\frac"#, "Fraction", #"\frac{${1:a}}{${2:b}}"#),
        snippet(#"\dfrac"#, #"\dfrac"#, "Display-style fraction", #"\dfrac{${1:a}}{${2:b}}"#),
        snippet(#"\sqrt"#, #"\sqrt"#, "Square root", #"\sqrt{${1:x}}"#),
        snippet(#"\binom"#, #"\binom"#, "Binomial coefficient", #"\binom{${1:n}}{${2:k}}"#),
        snippet(#"\sum"#, #"\sum"#, "Sum with limits", #"\sum_{${1:i=1}}^{${2:n}}"#),
        snippet(#"\prod"#, #"\prod"#, "Product with limits", #"\prod_{${1:i=1}}^{${2:n}}"#),
        snippet(#"\int"#, #"\int"#, "Integral with limits", #"\int_{${1:a}}^{${2:b}} ${3:f(x)}\,d${4:x}"#),
        snippet(#"\iint"#, #"\iint"#, "Double integral", #"\iint"#),
        snippet(#"\iiint"#, #"\iiint"#, "Triple integral", #"\iiint"#),
        snippet(#"\oint"#, #"\oint"#, "Contour integral", #"\oint"#),
        snippet(#"\lim"#, #"\lim"#, "Limit", #"\lim_{${1:x} \to ${2:\infty}}"#),
        snippet(#"\left"#, #"\left( \right)"#, "Auto-sized parentheses", #"\left( ${1} \right)"#),
        snippet(#"\mathbb"#, #"\mathbb"#, "Blackboard bold", #"\mathbb{${1:R}}"#),
        snippet(#"\mathcal"#, #"\mathcal"#, "Calligraphic", #"\mathcal{${1:A}}"#),
        snippet(#"\mathrm"#, #"\mathrm"#, "Upright math", #"\mathrm{${1:d}}"#),
        snippet(#"\mathbf"#, #"\mathbf"#, "Bold math", #"\mathbf{${1:v}}"#),
        snippet(#"\text"#, #"\text"#, "Text in math", #"\text{${1:text}}"#),
        snippet(#"\vec"#, #"\vec"#, "Vector arrow", #"\vec{${1:v}}"#),
        snippet(#"\hat"#, #"\hat"#, "Hat accent", #"\hat{${1:x}}"#),
        snippet(#"\bar"#, #"\bar"#, "Bar accent", #"\bar{${1:x}}"#),
        snippet(#"\tilde"#, #"\tilde"#, "Tilde accent", #"\tilde{${1:x}}"#),
        snippet(#"\dot"#, #"\dot"#, "Dot accent", #"\dot{${1:x}}"#),
        snippet(#"\overline"#, #"\overline"#, "Overline", #"\overline{${1:x}}"#),
        snippet(#"\overbrace"#, #"\overbrace"#, "Brace above", #"\overbrace{${1:expr}}^{${2:label}}"#),
        snippet(#"\underbrace"#, #"\underbrace"#, "Brace below", #"\underbrace{${1:expr}}_{${2:label}}"#),
        snippet(#"\infty"#, #"\infty"#, "∞", #"\infty"#),
        snippet(#"\cdot"#, #"\cdot"#, "·", #"\cdot"#),
        snippet(#"\ldots"#, #"\ldots"#, "…", #"\ldots"#),
        snippet(#"\cdots"#, #"\cdots"#, "⋯", #"\cdots"#),
        snippet(#"\times"#, #"\times"#, "×", #"\times"#),
        snippet(#"\div"#, #"\div"#, "÷", #"\div"#),
        snippet(#"\pm"#, #"\pm"#, "±", #"\pm"#),
        snippet(#"\mp"#, #"\mp"#, "∓", #"\mp"#),
        snippet(#"\neq"#, #"\neq"#, "≠", #"\neq"#),
        snippet(#"\leq"#, #"\leq"#, "≤", #"\leq"#),
        snippet(#"\geq"#, #"\geq"#, "≥", #"\geq"#),
        snippet(#"\approx"#, #"\approx"#, "≈", #"\approx"#),
        snippet(#"\equiv"#, #"\equiv"#, "≡", #"\equiv"#),
        snippet(#"\in"#, #"\in"#, "∈", #"\in"#),
        snippet(#"\notin"#, #"\notin"#, "∉", #"\notin"#),
        snippet(#"\subset"#, #"\subset"#, "⊂", #"\subset"#),
        snippet(#"\subseteq"#, #"\subseteq"#, "⊆", #"\subseteq"#),
        snippet(#"\cup"#, #"\cup"#, "∪", #"\cup"#),
        snippet(#"\cap"#, #"\cap"#, "∩", #"\cap"#),
        snippet(#"\forall"#, #"\forall"#, "∀", #"\forall"#),
        snippet(#"\exists"#, #"\exists"#, "∃", #"\exists"#),
        snippet(#"\partial"#, #"\partial"#, "∂", #"\partial"#),
        snippet(#"\nabla"#, #"\nabla"#, "∇", #"\nabla"#),
        snippet(#"\to"#, #"\to"#, "→", #"\to"#),
        snippet(#"\Rightarrow"#, #"\Rightarrow"#, "⇒", #"\Rightarrow"#),
        snippet(#"\Leftrightarrow"#, #"\Leftrightarrow"#, "⇔", #"\Leftrightarrow"#),
        snippet(#"\quad"#, #"\quad"#, "Wide space", #"\quad"#),
        snippet(#"\qquad"#, #"\qquad"#, "Extra wide space", #"\qquad"#),
    ]

    private static let latexGreekSnippets: [Snippet] = {
        let letters: [(String, String)] = [
            ("alpha", "α"), ("beta", "β"), ("gamma", "γ"), ("delta", "δ"), ("epsilon", "ϵ"),
            ("varepsilon", "ε"), ("zeta", "ζ"), ("eta", "η"), ("theta", "θ"), ("iota", "ι"),
            ("kappa", "κ"), ("lambda", "λ"), ("mu", "μ"), ("nu", "ν"), ("xi", "ξ"),
            ("pi", "π"), ("rho", "ρ"), ("sigma", "σ"), ("tau", "τ"), ("upsilon", "υ"),
            ("phi", "ϕ"), ("varphi", "φ"), ("chi", "χ"), ("psi", "ψ"), ("omega", "ω"),
            ("Gamma", "Γ"), ("Delta", "Δ"), ("Theta", "Θ"), ("Lambda", "Λ"), ("Xi", "Ξ"),
            ("Pi", "Π"), ("Sigma", "Σ"), ("Upsilon", "Υ"), ("Phi", "Φ"), ("Psi", "Ψ"),
            ("Omega", "Ω"),
        ]
        return letters.map { (entry: (String, String)) -> Snippet in
            let command = "\\" + entry.0
            return Snippet(trigger: command, title: command, detail: "Greek letter " + entry.1, body: command)
        }
    }()

    // MARK: - HTML

    private static let htmlSnippets: [Snippet] = [
        snippet("html5", "HTML5 document", "<!DOCTYPE html> skeleton", lines(
            "<!DOCTYPE html>",
            "<html lang=\"${1:en}\">",
            "<head>",
            "  <meta charset=\"UTF-8\">",
            "  <meta name=\"viewport\" content=\"width=device-width, initial-scale=1.0\">",
            "  <title>${2:Document}</title>",
            "</head>",
            "<body>",
            "  $0",
            "</body>",
            "</html>")),
        snippet("div", "div", "<div class>", "<div class=\"${1:name}\">\n  $0\n</div>"),
        snippet("span", "span", "<span>", "<span>${1:text}</span>"),
        snippet("p", "p", "Paragraph", "<p>${1:text}</p>"),
        snippet("a", "a", "Link", "<a href=\"${1:#}\">${2:link}</a>"),
        snippet("img", "img", "Image", "<img src=\"${1:image.png}\" alt=\"${2:description}\">"),
        snippet("h1", "h1", "Heading 1", "<h1>${1:Heading}</h1>"),
        snippet("h2", "h2", "Heading 2", "<h2>${1:Heading}</h2>"),
        snippet("h3", "h3", "Heading 3", "<h3>${1:Heading}</h3>"),
        snippet("ul", "ul", "Unordered list", "<ul>\n  <li>${1:item}</li>\n</ul>"),
        snippet("ol", "ol", "Ordered list", "<ol>\n  <li>${1:item}</li>\n</ol>"),
        snippet("li", "li", "List item", "<li>${1:item}</li>"),
        snippet("table", "table", "Table", lines(
            "<table>",
            "  <thead>",
            "    <tr><th>${1:Header}</th><th>${2:Header}</th></tr>",
            "  </thead>",
            "  <tbody>",
            "    <tr><td>${3:Cell}</td><td>${4:Cell}</td></tr>",
            "  </tbody>",
            "</table>")),
        snippet("form", "form", "Form", "<form action=\"${1:#}\" method=\"${2:post}\">\n  $0\n</form>"),
        snippet("input", "input", "Input", "<input type=\"${1:text}\" name=\"${2:name}\">"),
        snippet("button", "button", "Button", "<button type=\"${1:button}\">${2:Label}</button>"),
        snippet("link", "link", "Stylesheet link", "<link rel=\"stylesheet\" href=\"${1:style.css}\">"),
        snippet("script", "script", "External script", "<script src=\"${1:script.js}\"></script>"),
        snippet("style", "style", "Style block", "<style>\n  $0\n</style>"),
        snippet("meta", "meta", "Meta tag", "<meta name=\"${1:description}\" content=\"${2:content}\">"),
        snippet("section", "section", "Section", "<section>\n  $0\n</section>"),
        snippet("nav", "nav", "Navigation", "<nav>\n  $0\n</nav>"),
        snippet("header", "header", "Header", "<header>\n  $0\n</header>"),
        snippet("footer", "footer", "Footer", "<footer>\n  $0\n</footer>"),
        snippet("details", "details", "Collapsible", "<details>\n  <summary>${1:Summary}</summary>\n  $0\n</details>"),
        snippet("comment", "comment", "<!-- -->", "<!-- ${1:comment} -->"),
    ]

    // MARK: - Code

    private static let swiftSnippets: [Snippet] = [
        snippet("func", "func", "Function", "func ${1:name}(${2}) {\n    $0\n}"),
        snippet("if", "if", "If statement", "if ${1:condition} {\n    $0\n}"),
        snippet("guard", "guard", "Guard statement", "guard ${1:condition} else {\n    ${2:return}\n}"),
        snippet("iflet", "if let", "Optional binding", "if let ${1:value} = ${2:optional} {\n    $0\n}"),
        snippet("for", "for-in", "For loop", "for ${1:item} in ${2:items} {\n    $0\n}"),
        snippet("while", "while", "While loop", "while ${1:condition} {\n    $0\n}"),
        snippet("switch", "switch", "Switch statement", "switch ${1:value} {\ncase ${2:pattern}:\n    $0\ndefault:\n    break\n}"),
        snippet("struct", "struct", "Structure", "struct ${1:Name} {\n    $0\n}"),
        snippet("class", "class", "Class", "final class ${1:Name} {\n    $0\n}"),
        snippet("enum", "enum", "Enumeration", "enum ${1:Name} {\n    case ${2:first}\n}"),
        snippet("main", "@main", "Program entry point",
                "@main\nstruct ${1:App} {\n    static func main() {\n        $0\n    }\n}"),
        snippet("print", "print", "Print to stdout", "print(${1:value})"),
    ]

    private static let pythonSnippets: [Snippet] = [
        snippet("def", "def", "Function", "def ${1:name}(${2}):\n    ${3:pass}"),
        snippet("class", "class", "Class", "class ${1:Name}:\n    def __init__(self${2}):\n        ${3:pass}"),
        snippet("if", "if", "If statement", "if ${1:condition}:\n    ${2:pass}"),
        snippet("for", "for", "For loop", "for ${1:item} in ${2:items}:\n    ${3:pass}"),
        snippet("while", "while", "While loop", "while ${1:condition}:\n    ${2:pass}"),
        snippet("try", "try/except", "Exception handling", "try:\n    ${1:pass}\nexcept ${2:Exception} as e:\n    ${3:raise}"),
        snippet("with", "with", "Context manager", "with ${1:open(path)} as ${2:f}:\n    ${3:pass}"),
        snippet("main", "__main__", "Script entry point", "def main():\n    ${1:pass}\n\n\nif __name__ == \"__main__\":\n    main()"),
        snippet("print", "print", "Print to stdout", "print(${1:value})"),
    ]

    private static let javascriptSnippets: [Snippet] = [
        snippet("function", "function", "Function declaration", "function ${1:name}(${2}) {\n    $0\n}"),
        snippet("fn", "arrow function", "const name = () => {}", "const ${1:name} = (${2}) => {\n    $0\n};"),
        snippet("if", "if", "If statement", "if (${1:condition}) {\n    $0\n}"),
        snippet("for", "for", "Indexed loop", "for (let ${1:i} = 0; ${1} < ${2:n}; ${1}++) {\n    $0\n}"),
        snippet("forof", "for…of", "Iterate values", "for (const ${1:item} of ${2:items}) {\n    $0\n}"),
        snippet("class", "class", "Class", "class ${1:Name} {\n    constructor(${2}) {\n        $0\n    }\n}"),
        snippet("try", "try/catch", "Exception handling", "try {\n    $0\n} catch (${1:error}) {\n    console.error(${1});\n}"),
        snippet("import", "import", "ES module import", "import ${1:name} from \"${2:module}\";"),
        snippet("async", "async function", "Async function", "async function ${1:main}(${2}) {\n    $0\n}"),
        snippet("print", "console.log", "Log to console", "console.log(${1:value});"),
        snippet("log", "console.log", "Log to console", "console.log(${1:value});"),
    ]

    private static let typescriptSnippets: [Snippet] = javascriptSnippets + [
        snippet("interface", "interface", "Interface", "interface ${1:Name} {\n    ${2:key}: ${3:string};\n}"),
        snippet("type", "type", "Type alias", "type ${1:Name} = {\n    ${2:key}: ${3:string};\n};"),
        snippet("enum", "enum", "Enum", "enum ${1:Name} {\n    ${2:First},\n}"),
    ]

    private static let cSnippets: [Snippet] = [
        snippet("main", "main", "Program entry point", "int main(int argc, char *argv[]) {\n    $0\n    return 0;\n}"),
        snippet("include", "#include", "Include a header", "#include <${1:stdio.h}>"),
        snippet("func", "function", "Function", "${1:void} ${2:name}(${3:void}) {\n    $0\n}"),
        snippet("if", "if", "If statement", "if (${1:condition}) {\n    $0\n}"),
        snippet("for", "for", "Indexed loop", "for (int ${1:i} = 0; ${1} < ${2:n}; ${1}++) {\n    $0\n}"),
        snippet("while", "while", "While loop", "while (${1:condition}) {\n    $0\n}"),
        snippet("struct", "struct", "Structure", "struct ${1:name} {\n    $0\n};"),
        snippet("print", "printf", "Formatted output", "printf(\"${1:%d}\\n\", ${2:value});"),
        snippet("printf", "printf", "Formatted output", "printf(\"${1:%s}\\n\", ${2:value});"),
    ]

    private static let cppSnippets: [Snippet] = [
        snippet("main", "main", "Program entry point", "int main() {\n    $0\n    return 0;\n}"),
        snippet("include", "#include", "Include a header", "#include <${1:iostream}>"),
        snippet("func", "function", "Function", "${1:void} ${2:name}(${3}) {\n    $0\n}"),
        snippet("if", "if", "If statement", "if (${1:condition}) {\n    $0\n}"),
        snippet("for", "for", "Indexed loop", "for (int ${1:i} = 0; ${1} < ${2:n}; ++${1}) {\n    $0\n}"),
        snippet("forr", "range for", "Range-based loop", "for (const auto& ${1:item} : ${2:items}) {\n    $0\n}"),
        snippet("while", "while", "While loop", "while (${1:condition}) {\n    $0\n}"),
        snippet("class", "class", "Class", "class ${1:Name} {\npublic:\n    ${1}() = default;\n    $0\n};"),
        snippet("print", "std::cout", "Print a line", "std::cout << ${1:value} << std::endl;"),
        snippet("vector", "std::vector", "Vector declaration", "std::vector<${1:int}> ${2:values};"),
    ]

    private static let goSnippets: [Snippet] = [
        snippet("main", "main", "Main package", "package main\n\nimport \"fmt\"\n\nfunc main() {\n    ${1:fmt.Println(\"Hello\")}\n}"),
        snippet("func", "func", "Function", "func ${1:name}(${2}) ${3:error} {\n    $0\n}"),
        snippet("if", "if", "If statement", "if ${1:condition} {\n    $0\n}"),
        snippet("iferr", "if err != nil", "Error check", "if err != nil {\n    return ${1:err}\n}"),
        snippet("for", "for", "Indexed loop", "for ${1:i} := 0; ${1} < ${2:n}; ${1}++ {\n    $0\n}"),
        snippet("range", "for range", "Range loop", "for ${1:_}, ${2:v} := range ${3:items} {\n    $0\n}"),
        snippet("struct", "struct", "Struct type", "type ${1:Name} struct {\n    $0\n}"),
        snippet("print", "fmt.Println", "Print a line", "fmt.Println(${1:value})"),
    ]

    private static let rustSnippets: [Snippet] = [
        snippet("main", "main", "Program entry point", "fn main() {\n    $0\n}"),
        snippet("fn", "fn", "Function", "fn ${1:name}(${2}) {\n    $0\n}"),
        snippet("if", "if", "If expression", "if ${1:condition} {\n    $0\n}"),
        snippet("for", "for", "For loop", "for ${1:item} in ${2:items} {\n    $0\n}"),
        snippet("match", "match", "Match expression", "match ${1:value} {\n    ${2:_} => ${3:{}}\n}"),
        snippet("struct", "struct", "Structure", "struct ${1:Name} {\n    $0\n}"),
        snippet("impl", "impl", "Implementation", "impl ${1:Name} {\n    $0\n}"),
        snippet("print", "println!", "Print a line", "println!(\"{}\", ${1:value});"),
    ]

    private static let javaSnippets: [Snippet] = [
        snippet("main", "main", "Program entry point", "public static void main(String[] args) {\n    $0\n}"),
        snippet("class", "class", "Class", "public class ${1:Name} {\n    $0\n}"),
        snippet("func", "method", "Method", "${1:public} ${2:void} ${3:name}(${4}) {\n    $0\n}"),
        snippet("if", "if", "If statement", "if (${1:condition}) {\n    $0\n}"),
        snippet("for", "for", "Indexed loop", "for (int ${1:i} = 0; ${1} < ${2:n}; ${1}++) {\n    $0\n}"),
        snippet("foreach", "for-each", "Enhanced for loop", "for (${1:String} ${2:item} : ${3:items}) {\n    $0\n}"),
        snippet("try", "try/catch", "Exception handling", "try {\n    $0\n} catch (${1:Exception} e) {\n    ${2:e.printStackTrace();}\n}"),
        snippet("print", "System.out.println", "Print a line", "System.out.println(${1:value});"),
    ]

    private static let shellSnippets: [Snippet] = [
        snippet("shebang", "#!/usr/bin/env bash", "Script header", "#!/usr/bin/env bash\nset -euo pipefail\n\n$0"),
        snippet("if", "if", "If statement", "if [[ ${1:condition} ]]; then\n    $0\nfi"),
        snippet("for", "for", "For loop", "for ${1:item} in ${2:list}; do\n    echo \"$${1}\"\ndone"),
        snippet("while", "while", "While loop", "while ${1:condition}; do\n    $0\ndone"),
        snippet("func", "function", "Function", "${1:name}() {\n    $0\n}"),
        snippet("case", "case", "Case statement", "case \"$${1:var}\" in\n    ${2:pattern})\n        $0\n        ;;\n    *)\n        ;;\nesac"),
        snippet("main", "main", "Main function", "main() {\n    $0\n}\n\nmain \"$@\""),
        snippet("print", "echo", "Print a line", "echo \"${1:text}\""),
    ]

    // MARK: - LaTeX packages

    /// Catalog of popular LaTeX packages (ported from the Xcode-Markdown package catalog): popular first,
    /// then an extended alphabetical set. Built once from whitespace-separated literals (cheap to compile).
    private static let packageCatalog: [(name: String, description: String)] = {
        var seen = Set<String>()
        var result: [(name: String, description: String)] = []
        let words = (popularPackageNames + "\n" + extendedPackageNames)
            .split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" })
        for word in words {
            let name = String(word)
            if name.isEmpty || seen.contains(name) { continue }
            seen.insert(name)
            result.append((name: name, description: packageDescriptions[name] ?? "LaTeX package"))
        }
        return result
    }()

    private static let popularPackageNames = """
    amsmath amssymb amsfonts amsthm amscd mathtools mathrsfs bm dsfont stmaryrd esint cancel braket
    physics siunitx gensymb textcomp nicefrac xfrac empheq breqn commath cases thmtools ntheorem tensor
    centernot extarrows MnSymbol wasysym graphicx graphics xcolor color tikz pgf pgfplots pgfplotstable
    tikz-cd circuitikz forest standalone tcolorbox mdframed framed adjustbox wrapfig float subcaption
    subfig caption rotating pdflscape lscape pdfpages transparent overpic epstopdf svg asymptote chemfig
    tikzpagenodes smartdiagram inputenc fontenc fontspec lmodern microtype helvet courier times mathptmx
    mathpazo palatino newtxtext newtxmath newpxtext newpxmath libertine libertinus kpfonts fourier
    charter utopia tgtermes tgheros tgpagella tgbonum tgschola tgcursor tgadventor inconsolata
    sourcecodepro sourcesanspro sourceserifpro roboto opensans lato merriweather ebgaramond cmbright
    concrete euler eulervm mathastext anyfontsize relsize type1cm fix-cm fontawesome fontawesome5
    academicons pifont marvosym bbding eurosym ifsym tipa textgreek babel polyglossia csquotes datetime2
    datetime translator ngerman luatexja xeCJK ctex arabxetex geometry fancyhdr titlesec titletoc
    tocloft setspace parskip indentfirst changepage afterpage needspace placeins multicol multirow
    pdftexcmds scrlayer-scrpage lastpage everypage atbegshi calc layout showframe ragged2e vmargin
    typearea fullpage anysize savetrees booktabs array tabularx tabulary longtable ltablex xltabular
    colortbl makecell threeparttable dcolumn hhline tabu supertabular xtab csvsimple datatool spreadtab
    diagbox bigstrut cellspace enumitem enumerate paralist mdwlist tasks listings listingsutf8 minted
    fancyvrb fvextra verbatim alltt moreverb lstautogobble spverbatim verbatimbox pythontex pyluatex
    algorithm algorithm2e algorithmic algpseudocode algorithmicx algpseudocodex clrscode3e hyperref
    bookmark cleveref varioref nameref url biblatex natbib cite biblatex-chicago apacite chapterbib
    bibunits multibib notoccite doi orcidlink xurl glossaries glossaries-extra acronym acro nomencl
    makeidx imakeidx index shadethm thmbox tikzsymbols abstract appendix appendixnumberbeamer tocbibind
    etoc minitoc titling authblk fancyref epigraph quotchap fncychap sectsty etoolbox xparse xstring
    expl3 l3keys2e ifthen xifthen environ pgfkeys kvoptions kvsetkeys keyval xkeyval amsgen trimspaces
    refcount totcount totpages assoccnt perpage chngcntr xspace letltxmacro ifoddpage currfile import
    subfiles filecontents catchfile comment version ulem soul soulutf8 lipsum blindtext mwe kantlipsum
    fmtcount stringstrings forloop multido pgffor footmisc footnote endnotes marginnote todonotes fixme
    pdfcomment changes pst-all pstricks pst-node pst-plot xy tikz-3dplot venndiagram bytefield schemata
    qtree tikzducks beamer beamerposter tikzposter a0poster powerdot media9 animate multimedia movie15
    hf-tikz xargs everysel everyhook atveryend filehook scrhack embedfile attachfile morewrites emoji
    twemojis ccicons manfnt stackengine tabto enumext wrapstuff pdfx accsupp axessibility
    """

    private static let extendedPackageNames = """
    a4wide a5comb abntex2 abraces accents achemso acmart actuarialangle actuarialsymbol addlines
    adfathge adforn adjmulticol adtrees alegreya algobox algxpar aliascnt alkalami alphalph altfont
    amsbsy amsopn amstext amsxtra answers apa6 apa7 apptools arabluatex araclip arcs arev arabtex
    arydshln asapsym ascelike ascii askmaps astro attachfile2 authoraftertitle autonum avantgar
    awesomebox babelbib backnaur balance bangorcsthesis bardiag bashful baskervald baskervaldx bbm bbold
    beamerarticle beamerswitch beaulivre beamertheme-metropolis bewerbung bezierplot bguq bibcop
    biblatex-apa biblatex-chem biblatex-ext biblatex-ieee biblatex-mla biblatex-nature biblatex-phys
    biblatex-science bibleref bibtopic bidi bigfoot bigints binomexp biolinum bitset blkarray block
    bnumexpr bohr bondgraph bophook borndinclude boxedminipage boxhandler bpchem braids breakcites
    breakurl bropd bussproofs cabin cachapter calculator calligra canoniclayout cantarell capt-of
    carlisle cascade catoptions ccaption ccfonts censor cfr-lm changebar changelog chappg cheatsheet
    chemarrow chemcompounds chemexec chemformula chemgreek chemmacros chemnum chemschemex chemstyle
    chextras chronology citeall cjhebrew cjk classicthesis clrscode cmap cmll cmtiup codedoc collcell
    collectbox colorinfo colorprofiles colortab colorwheel combelow combine comfortaa comicneue
    commonunicode complexity computational concmath concprog contour cooking cooltooltips coordsys
    copyrightbox coseoul counterz covington cprotect crbox crimson crop crossreference ctable cuted cv
    cvss cweb cyrillic dashbox dashrule dashundergaps dblfloatfix decimal decorule dejavu derivative
    dfgrule diagnose dingbat directory dirtree dnaseq doc docmute dotseqn dottedtoc dox dpfloat
    draftwatermark drawmatrix drm dtk dvgloss easylist easyreview ebproof ecclesiastic econlipsum eemeir
    efbox egameps electrum elenfont ellipsis elocalloc elpres elsarticle elteikthesis emerald emo
    emptypage endfloat endheads engord enotez epsdice eqparbox eqnarray erewhon errata esdiff esstix
    esvect etaremune etbb etex etextools ethiop euenc euro europecv everyshi exam examdesign exercise
    exercisebank expex export extdash extpfeil extramarks facsimile fancybox fancytabs fbb fdsymbol
    fetamont feyn feynmf feynmp fge fibeamer figbib fink fira firamath fixltx2e flabels flagderiv
    flashcards floatflt floatrow flowfram fnpct fontaxes footnotebackref footnotehyper footnpag forarray
    foreign formlett fouriernc fp fragments frankenstein frenchle frletter fundus-calligra gantt gauss
    gb4e gchords gender genealogytree German gettitlestring ghab gincltex gitfile gitinfo2 gitlog
    gmiflink gmp gmverb gnuplottex graphbox graphicxbox graphpaper grayhints grffile grid gridset gtl
    guitar guitarchords halloweenmath handout hanging harmony harpoon harvard hawthorne hep heplogo here
    hetex histogr hobby hpsdiss href-ul hvfloat hycolor hyperbar hypernat hyperxmp hyphenat ifmtarg
    ifthenx ifxetex inputtrc interfaces interval intopdf invoice ionumbers isodate isomath isotope issuu
    iwona jknapltx jeans jura juramisc jurabib kvdefinekeys l3packages labels lapdf latexbug latexdemo
    latexmk lcg lengthconvert leaflet leading leftidx leipzig lettre lettrine lewis lgrx libgreek lineno
    linop lisp-on-tex listing listliketab lithuanian lkproof logbox logical-markup logicproof logreq
    longfbox lpic lplfitch lstaddons ltabptch ltxgrid ltxtable luacode luainputenc luamplib luatexko
    luatextra lyluatex macroswap magaz makebase makebox makecmds makeglossaries mandi manyfoot marginfix
    markdown matc3 math-into-latex mathdesign mathdots mathpartir mathspec mattens mbenglish mcaption
    memoir menu menukeys metalogo metastr method mfirstuc mhchem mhsetup midpage minibox minifp mismath
    mlmodern mnotes modroman moderncv moderntimeline modiagram morefloats mparhack mpostinl mptopdf msc
    multibbl multienum multifig multitoc musixtex mveiledcorrect nag nameauth naturalnames nccmath
    nemcolumns neuralnetwork newcent newfile newlfm newpax newtx newunicodechar niceframe nicematrix
    nidanfloat nlctdoc nonfloat nopageno nostarch notes notomath numberedblock numprint nuc ocg-p ocgx2
    octavo oldstyle onlyamsmath optidef optional overlays pagecolor pagenote pagerange pageslts paracol
    parades parnotes parselines pas-cours pas-cv passivetex pawpict pbox pbsi pdfcol pdfcolmk
    pdfmanagement-testphase pdfprivacy pdfrender pgfgantt pgfmath pgfmolbio pgfopts physunits pict2e
    piff pinlabel plantslayout plates plex-otf plex-mono plimsoll plipsum pmboxdraw pmgraph polynom
    polynomial poltawski ppr-prv prelim2e preprint preview prftree printlen probsoln prodint progress
    proof productbox pseudo pseudocode pst-3d pst-3dplot pst-bar pst-circ pst-eucl pst-func pst-geo
    pst-grad pst-pdf pst-slpe pst-solides3d pst-text pst-tree pxfonts pythonhighlight qrcode qstest
    quoting quotmark rccol rcs rcsinfo readarray realboxes recipe rectangles refcheck reledmac
    rerunfilecheck resumecls returntogrid rexx rgltxdoc rjlparshap rotfloat roundbox roundrect rsfs
    rsfso rterface runtexshebang sagetex sankey sansmath sansmathaccent savefnmark savesym scalefnt
    scalerel schedule scontents scrartcl scrbook scrextend scrjura scrlayer scrletter scrlttr2 scrreprt
    scrwfile sdrt sectionbox selectp selinput semantic semproc sepfootnotes seqsplit shadow shapepar
    shorttoc showexpl showhyphens showkeys showlabels sidecap sidenotes sierpinski silence simplecv
    simplebnf simpleicons simpler-wick simplewick skak skull slantsc snapshot snotez songs soulpos
    spacingtricks spectralsequences splitindex spotcolor srcltx statex statmath stdclsdv storebox
    stringenc structmech subdepth subeqn subfigure substr suppl-mat svn svn-multi swungdash syntax
    syntonly tabfigures tablefootnote tableof tablists tabls tabstackengine tabularborder tabularew
    tabularray tagpdf tdclock termcal termlist tex-gyre texdraw texlogos textcase textfit textmerg
    textpos texttag theoremref thinsp threeparttablex thumbpdf thumbs tikz-bayesnet tikz-dependency
    tikz-feynman tikz-imagelabels tikz-network tikz-page tikz-palattice tikz-qtree tikz-timing
    tikzbricks tikzfill tikzlings tikzmark tikzorbital tikzpeople tikzpfeile tikzscale titlecaps
    titlepic titleref tkz-base tkz-berge tkz-euclide tkz-fct tkz-graph tkz-tab tocdata tocstyle todo
    tone toolbox tracklang trfsigns trsym truncate tucv tufte-book tufte-handout turnstile twoup txfonts
    typed-checklist typehtml ucharcat ucs uebungsblatt umoline underbracket underlin underoverlap
    underscore undolabl unicode-math unicodefonttable units unitsdef unravel upgreek upmethodology
    upquote uri urlbst utfsym vancouver varindex varsfromjobname varwidth vdmlisting verbments vhistory
    vntex vruler vwcol wallpaper was watermark widetable widows-and-orphans windycity wordlike wrapfig2
    xassoccnt xccolor xcolor-material xcolor-solarized xcomment xcpdftips xdoc xebaposter xecjk xecolor
    xeindex xellipsis xepersian xesearch xfor xhfill xindex xinttools xkcdcolors xltxtra xmpincl
    xnewcommand xpatch xpiano xpinyin xprintlen xpunctuate xr xr-hyper xsim xskak xtemplate xtuple
    xunicode xwatermark xyling xymtex yagusylo yathesis yfonts yhmath ytableau zed-csp zhlipsum zhnumber
    ziffer zip zref zref-clever zref-vario zwgetfdate zwpagelayout
    """

    private static let packageDescriptions: [String: String] = [
        "amsmath": "AMS math environments and commands (align, cases, …)",
        "amssymb": "AMS math symbols",
        "amsfonts": "AMS math fonts (\\mathbb, \\mathfrak)",
        "amsthm": "Theorem environments and proof",
        "mathtools": "Extensions and fixes for amsmath",
        "mathrsfs": "Script letters (\\mathscr)",
        "bm": "Bold math symbols",
        "dsfont": "Double-stroke fonts",
        "stmaryrd": "St Mary Road symbols",
        "esint": "Extended integral symbols",
        "cancel": "Cancel terms in math",
        "braket": "Dirac bra-ket notation",
        "physics": "Physics notation macros",
        "siunitx": "SI units and number formatting",
        "gensymb": "Generic symbols (\\degree, \\celsius)",
        "textcomp": "Text companion symbols",
        "nicefrac": "Nicely set inline fractions",
        "xfrac": "Split-level fractions",
        "empheq": "Emphasized equations",
        "breqn": "Automatic line breaking of equations",
        "thmtools": "Theorem styling front end",
        "ntheorem": "Enhanced theorem environments",
        "tensor": "Tensor indices",
        "graphicx": "Include graphics (\\includegraphics)",
        "graphics": "Basic graphics support",
        "xcolor": "Colors (\\textcolor, \\definecolor)",
        "color": "Basic color support",
        "tikz": "TikZ / PGF drawing",
        "pgf": "PGF graphics system",
        "pgfplots": "Plots with PGF/TikZ",
        "pgfplotstable": "Tables from data files",
        "tikz-cd": "Commutative diagrams",
        "circuitikz": "Electrical circuits in TikZ",
        "forest": "Trees with TikZ",
        "standalone": "Standalone documents and figures",
        "tcolorbox": "Colored and framed boxes",
        "mdframed": "Framed environments across pages",
        "framed": "Framed or shaded regions",
        "adjustbox": "Scale, trim and adjust boxes",
        "wrapfig": "Figures wrapped by text",
        "float": "Improved floats ([H] placement)",
        "subcaption": "Sub-figures and sub-captions",
        "subfig": "Sub-figures (older)",
        "caption": "Customize captions",
        "rotating": "Rotated figures and tables",
        "pdflscape": "Landscape pages in PDF",
        "lscape": "Landscape pages",
        "pdfpages": "Include PDF pages",
        "svg": "Include SVG graphics",
        "chemfig": "Chemical structure diagrams",
        "inputenc": "Input encoding (utf8)",
        "fontenc": "Font encoding (T1)",
        "fontspec": "System fonts (XeLaTeX/LuaLaTeX)",
        "lmodern": "Latin Modern fonts",
        "microtype": "Micro-typographic refinements",
        "helvet": "Helvetica as sans-serif font",
        "mathptmx": "Times for text and math",
        "mathpazo": "Palatino for text and math",
        "newtxtext": "Times-like text font",
        "newtxmath": "Times-like math font",
        "libertine": "Linux Libertine fonts",
        "libertinus": "Libertinus fonts",
        "inconsolata": "Inconsolata monospace font",
        "ebgaramond": "EB Garamond font",
        "anyfontsize": "Any font size",
        "fontawesome5": "Font Awesome 5 icons",
        "unicode-math": "Unicode math fonts (XeLaTeX/LuaLaTeX)",
        "babel": "Multilingual support",
        "polyglossia": "Multilingual support (XeLaTeX/LuaLaTeX)",
        "csquotes": "Context-sensitive quotation marks",
        "datetime2": "Date and time formatting",
        "geometry": "Page dimensions and margins",
        "fancyhdr": "Custom headers and footers",
        "titlesec": "Customize section titles",
        "titletoc": "Customize table of contents entries",
        "tocloft": "Customize lists of contents",
        "setspace": "Line spacing",
        "parskip": "Paragraph spacing instead of indentation",
        "indentfirst": "Indent first paragraph",
        "changepage": "Change page layout locally",
        "afterpage": "Execute command after page break",
        "needspace": "Reserve vertical space",
        "placeins": "Keep floats in their section (\\FloatBarrier)",
        "multicol": "Multiple columns",
        "multirow": "Cells spanning rows",
        "lastpage": "Reference the last page",
        "calc": "Arithmetic in length calculations",
        "showframe": "Show page layout frames",
        "ragged2e": "Improved ragged text",
        "typearea": "KOMA-Script page layout",
        "booktabs": "Professional table rules",
        "array": "Extended array and tabular",
        "tabularx": "Tables with flexible-width columns",
        "tabulary": "Tables with balanced columns",
        "longtable": "Tables across pages",
        "ltablex": "longtable + tabularx",
        "xltabular": "Multi-page tabularx",
        "colortbl": "Colored table cells",
        "makecell": "Multi-line table cells",
        "threeparttable": "Tables with notes",
        "dcolumn": "Decimal-aligned columns",
        "hhline": "Better horizontal lines in tables",
        "tabularray": "Modern tables (key-value interface)",
        "csvsimple": "Tables from CSV files",
        "diagbox": "Diagonal table cells",
        "enumitem": "Customize lists",
        "paralist": "Inline and compact lists",
        "tasks": "Horizontal lists of tasks",
        "listings": "Source code listings",
        "minted": "Highlighted code (Pygments)",
        "fancyvrb": "Extended verbatim",
        "fvextra": "Extensions for fancyvrb",
        "verbatim": "Improved verbatim and comment",
        "algorithm": "Algorithm float",
        "algorithm2e": "Algorithms typesetting",
        "algpseudocode": "Pseudocode (algorithmicx)",
        "algorithmicx": "Pseudocode typesetting",
        "hyperref": "Hyperlinks and PDF metadata",
        "bookmark": "PDF bookmarks",
        "cleveref": "Clever cross-references (\\cref)",
        "varioref": "Page-aware references",
        "nameref": "References by name",
        "url": "Typeset URLs",
        "xurl": "Break URLs anywhere",
        "biblatex": "Bibliographies (biber)",
        "natbib": "Author-year citations",
        "cite": "Improved numeric citations",
        "doi": "DOI links",
        "orcidlink": "ORCID logo links",
        "glossaries": "Glossaries and acronyms",
        "glossaries-extra": "Extensions for glossaries",
        "acronym": "Acronyms",
        "acro": "Acronyms (modern)",
        "nomencl": "Nomenclature lists",
        "makeidx": "Index support",
        "imakeidx": "Index support with automatic makeindex",
        "appendix": "Appendix control",
        "tocbibind": "Bibliography and index in TOC",
        "etoc": "Flexible tables of contents",
        "titling": "Customize \\maketitle",
        "authblk": "Author affiliations",
        "epigraph": "Epigraphs",
        "etoolbox": "Programming tools for LaTeX authors",
        "xparse": "Document command definitions",
        "xstring": "String manipulation",
        "ifthen": "Conditional commands",
        "xifthen": "Extended conditionals",
        "environ": "Environments with body access",
        "xspace": "Smart spacing after macros",
        "chngcntr": "Change counter resets",
        "import": "Relative file imports",
        "subfiles": "Compile parts separately",
        "comment": "Comment out sections",
        "ulem": "Underline and strike-out",
        "soul": "Letterspacing, underline, highlight",
        "lipsum": "Lorem ipsum filler text",
        "blindtext": "Filler text",
        "mwe": "Example images and text",
        "footmisc": "Footnote styles",
        "endnotes": "Endnotes",
        "marginnote": "Notes in the margin",
        "todonotes": "TODO notes in the margin",
        "fixme": "Collaborative annotations",
        "changes": "Manual change markup",
        "pstricks": "PostScript drawing macros",
        "xy": "Xy-pic diagrams",
        "beamer": "Presentations",
        "beamerposter": "Posters with beamer",
        "tikzposter": "Posters with TikZ",
        "animate": "Animations in PDF",
        "media9": "Multimedia in PDF",
        "stackengine": "Stack objects",
        "pdfx": "PDF/A and PDF/X compliance",
        "emoji": "Emoji (LuaLaTeX)",
    ]
}
