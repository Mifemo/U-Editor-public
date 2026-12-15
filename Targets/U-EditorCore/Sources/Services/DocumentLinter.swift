import Foundation

/// Fast structural checks for documents that have no language server (ported and tightened from
/// Xcode-Markdown's ErrorExtractor): unclosed Markdown code fences and inline code, unbalanced LaTeX environments
/// and braces, mismatched HTML tags, invalid JSON and XML, tabs in YAML indentation. Results are shown like
/// language-server diagnostics (underlines, gutter, status bar). Every check is a single pass over the text.
enum DocumentLinter {
    struct Issue: Equatable {
        var line: Int
        /// UTF-16 column in the line.
        var column: Int
        var length: Int = 1
        var message: String
        var isError: Bool
    }

    static func issues(in text: String, languageId: String?) -> [Issue] {
        switch languageId?.lowercased() ?? "" {
        case "markdown", "md", "mdown", "mkd": return markdown(text)
        case "latex", "tex": return latex(text)
        case "html", "htm", "xhtml": return html(text)
        case "json", "jsonc": return json(text, allowComments: languageId?.lowercased() == "jsonc")
        case "xml", "svg", "plist": return xml(text)
        case "yaml", "yml": return yaml(text)
        default: return []
        }
    }

    /// The issues as diagnostics for the editor.
    static func diagnostics(in text: String, languageId: String?) -> [Diagnostic] {
        issues(in: text, languageId: languageId).map { issue in
            Diagnostic(
                range: LSPRange(start: LSPPosition(line: issue.line, character: issue.column),
                                end: LSPPosition(line: issue.line, character: issue.column + max(1, issue.length))),
                severity: issue.isError ? .error : .warning,
                code: nil,
                source: "U-Editor",
                message: issue.message,
                relatedInformation: nil
            )
        }
    }

    // MARK: Markdown

    static func markdown(_ text: String) -> [Issue] {
        var issues: [Issue] = []
        var fence: (marker: String, line: Int)?
        for (index, rawLine) in text.components(separatedBy: "\n").enumerated() {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if let open = fence {
                if line.hasPrefix(open.marker) && line.trimmingCharacters(in: CharacterSet(charactersIn: "`~")).isEmpty {
                    fence = nil
                }
                continue
            }
            if line.hasPrefix("```") || line.hasPrefix("~~~") {
                let marker = String(line.prefix(while: { $0 == line.first }))
                fence = (marker, index)
                continue
            }
            // Inline code: an odd number of backtick runs leaves one open.
            var runs = 0
            var previous: Character?
            for character in rawLine {
                if character == "`" && previous != "`" { runs += 1 }
                previous = character
            }
            if runs % 2 == 1, let column = utf16Offset(of: "`", in: rawLine, last: true) {
                issues.append(Issue(line: index, column: column, message: "Inline code is not closed (`)", isError: false))
            }
        }
        if let open = fence {
            issues.append(Issue(line: open.line, column: 0, length: open.marker.count,
                                message: "Code block is not closed (\(open.marker))", isError: true))
        }
        return issues
    }

    // MARK: LaTeX

    static func latex(_ text: String) -> [Issue] {
        var issues: [Issue] = []
        var environments: [(name: String, line: Int, column: Int)] = []
        var braces: [(line: Int, column: Int)] = []
        let environment = try? NSRegularExpression(pattern: #"\\(begin|end)\{([^}]*)\}"#)

        for (index, rawLine) in text.components(separatedBy: "\n").enumerated() {
            let line = stripLaTeXComment(rawLine)
            let ns = line as NSString
            // Inside verbatim-like environments nothing but their \end counts.
            if let top = environments.last, ["verbatim", "lstlisting", "minted", "Verbatim", "comment"].contains(top.name) {
                if line.contains("\\end{\(top.name)}") { environments.removeLast() }
                continue
            }
            environment?.enumerateMatches(in: line, range: NSRange(location: 0, length: ns.length)) { match, _, _ in
                guard let match else { return }
                let kind = ns.substring(with: match.range(at: 1))
                let name = ns.substring(with: match.range(at: 2))
                if kind == "begin" {
                    environments.append((name, index, match.range.location))
                } else if let top = environments.last, top.name == name {
                    environments.removeLast()
                } else if let position = environments.lastIndex(where: { $0.name == name }) {
                    for open in environments[(position + 1)...] {
                        issues.append(Issue(line: open.line, column: open.column, length: 7 + open.name.count,
                                            message: "\\begin{\(open.name)} is not closed", isError: true))
                    }
                    environments.removeSubrange(position...)
                } else {
                    issues.append(Issue(line: index, column: match.range.location, length: match.range.length,
                                        message: "\\end{\(name)} without \\begin{\(name)}", isError: true))
                }
            }
            var column = 0
            var escaped = false
            for unit in line.utf16 {
                defer { column += 1 }
                if escaped { escaped = false; continue }
                if unit == 92 { escaped = true; continue }        // backslash
                if unit == 123 { braces.append((index, column)) }  // {
                if unit == 125 {                                    // }
                    if braces.isEmpty {
                        issues.append(Issue(line: index, column: column, message: "Unmatched }", isError: true))
                    } else {
                        braces.removeLast()
                    }
                }
            }
        }
        for open in environments {
            issues.append(Issue(line: open.line, column: open.column, length: 7 + open.name.count,
                                message: "\\begin{\(open.name)} is not closed", isError: true))
        }
        for open in braces {
            issues.append(Issue(line: open.line, column: open.column, message: "Unmatched {", isError: true))
        }
        return issues.sorted { ($0.line, $0.column) < ($1.line, $1.column) }
    }

    /// The line without its `%` comment (an escaped `\%` is text).
    static func stripLaTeXComment(_ line: String) -> String {
        var result = ""
        var previous: Character?
        for character in line {
            if character == "%" && previous != "\\" { break }
            result.append(character)
            previous = character
        }
        return result
    }

    // MARK: HTML

    static let voidTags: Set<String> = ["area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta",
                                        "param", "source", "track", "wbr", "!doctype"]
    /// Tags whose end tag HTML lets you leave out.
    static let optionalEndTags: Set<String> = ["p", "li", "dt", "dd", "tr", "td", "th", "thead", "tbody", "tfoot",
                                               "option", "optgroup", "colgroup", "caption", "rt", "rp", "html", "head", "body"]

    static func html(_ text: String) -> [Issue] {
        var issues: [Issue] = []
        var stack: [(name: String, line: Int, column: Int)] = []
        guard let tag = try? NSRegularExpression(pattern: #"<(/?)([A-Za-z!][\w:-]*)\b[^>]*?(/?)>"#) else { return [] }
        var rawTextEnd: String?   // inside <script>/<style> only their end tag counts
        var inComment = false

        for (index, line) in text.components(separatedBy: "\n").enumerated() {
            let ns = line as NSString
            var searchStart = 0
            while searchStart < ns.length {
                if inComment {
                    let end = ns.range(of: "-->", options: [], range: NSRange(location: searchStart, length: ns.length - searchStart))
                    if end.location == NSNotFound { searchStart = ns.length; break }
                    inComment = false
                    searchStart = NSMaxRange(end)
                    continue
                }
                if let closing = rawTextEnd {
                    let end = ns.range(of: closing, options: .caseInsensitive,
                                       range: NSRange(location: searchStart, length: ns.length - searchStart))
                    if end.location == NSNotFound { searchStart = ns.length; break }
                    rawTextEnd = nil
                    if !stack.isEmpty { stack.removeLast() }
                    searchStart = NSMaxRange(end)
                    continue
                }
                let rest = NSRange(location: searchStart, length: ns.length - searchStart)
                let comment = ns.range(of: "<!--", options: [], range: rest)
                guard let match = tag.firstMatch(in: line, range: rest) else {
                    if comment.location != NSNotFound { inComment = true; searchStart = NSMaxRange(comment); continue }
                    break
                }
                if comment.location != NSNotFound && comment.location <= match.range.location {
                    inComment = true
                    searchStart = NSMaxRange(comment)
                    continue
                }
                searchStart = NSMaxRange(match.range)
                let isClose = match.range(at: 1).length > 0
                let name = ns.substring(with: match.range(at: 2)).lowercased()
                let selfClosing = match.range(at: 3).length > 0 || voidTags.contains(name)
                if isClose {
                    if let position = stack.lastIndex(where: { $0.name == name }) {
                        for open in stack[(position + 1)...] where !optionalEndTags.contains(open.name) {
                            issues.append(Issue(line: open.line, column: open.column, length: open.name.count + 1,
                                                message: "<\(open.name)> is not closed", isError: false))
                        }
                        stack.removeSubrange(position...)
                    } else if !optionalEndTags.contains(name) {
                        issues.append(Issue(line: index, column: match.range.location, length: match.range.length,
                                            message: "</\(name)> without <\(name)>", isError: true))
                    }
                } else if !selfClosing {
                    stack.append((name, index, match.range.location))
                    if name == "script" || name == "style" { rawTextEnd = "</\(name)" }
                }
            }
        }
        for open in stack where !optionalEndTags.contains(open.name) {
            issues.append(Issue(line: open.line, column: open.column, length: open.name.count + 1,
                                message: "<\(open.name)> is not closed", isError: false))
        }
        return issues.sorted { ($0.line, $0.column) < ($1.line, $1.column) }
    }

    // MARK: JSON, XML, YAML

    static func json(_ text: String, allowComments: Bool = false) -> [Issue] {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !allowComments,
              let data = text.data(using: .utf8) else { return [] }
        do {
            _ = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
            return []
        } catch {
            let nsError = error as NSError
            let description = (nsError.userInfo[NSDebugDescriptionErrorKey] as? String) ?? nsError.localizedDescription
            let position = lineAndColumn(inMessage: description)
            return [Issue(line: position.line, column: position.column, message: "Invalid JSON: \(description)", isError: true)]
        }
    }

    /// Reads "line 3, column 7" (1-based) out of a parser message; 0/0 when there is none.
    static func lineAndColumn(inMessage message: String) -> (line: Int, column: Int) {
        guard let regex = try? NSRegularExpression(pattern: #"line (\d+),? column (\d+)"#, options: .caseInsensitive),
              let match = regex.firstMatch(in: message, range: NSRange(location: 0, length: (message as NSString).length)),
              let line = Int((message as NSString).substring(with: match.range(at: 1))),
              let column = Int((message as NSString).substring(with: match.range(at: 2))) else { return (0, 0) }
        return (max(0, line - 1), max(0, column - 1))
    }

    static func xml(_ text: String) -> [Issue] {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let data = text.data(using: .utf8) else { return [] }
        let parser = XMLParser(data: data)
        guard !parser.parse() else { return [] }
        let error = parser.parserError as NSError?
        let line = max(0, parser.lineNumber - 1)
        let column = max(0, parser.columnNumber - 1)
        let message = error?.localizedDescription ?? "Invalid XML"
        return [Issue(line: line, column: column, message: "Invalid XML: \(message)", isError: true)]
    }

    static func yaml(_ text: String) -> [Issue] {
        var issues: [Issue] = []
        for (index, line) in text.components(separatedBy: "\n").enumerated() {
            let indentation = line.prefix(while: { $0 == " " || $0 == "\t" })
            if let tab = indentation.firstIndex(of: "\t") {
                let column = line.utf16.distance(from: line.utf16.startIndex, to: tab.samePosition(in: line.utf16) ?? line.utf16.startIndex)
                issues.append(Issue(line: index, column: column, message: "YAML does not allow tabs for indentation", isError: true))
            }
        }
        return issues
    }

    // MARK: Helpers

    private static func utf16Offset(of character: Character, in line: String, last: Bool) -> Int? {
        let index = last ? line.lastIndex(of: character) : line.firstIndex(of: character)
        guard let index else { return nil }
        return line.utf16.distance(from: line.utf16.startIndex, to: index.samePosition(in: line.utf16) ?? line.utf16.startIndex)
    }
}
