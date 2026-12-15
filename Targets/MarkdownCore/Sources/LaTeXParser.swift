import Foundation

// MARK: - Regex cache (file-private, thread-safe)
//
// NSRegularExpression compilation is expensive. All patterns used in this file
// are static strings, so we compile each one at most once and reuse it for the
// lifetime of the process.

private let _ltxLock = NSLock()
// Guarded by `_ltxLock`, so the shared mutable state is safe under Swift 6.
private nonisolated(unsafe) var _ltxRegexCache: [String: NSRegularExpression] = [:]

/// Return a cached (or newly compiled) NSRegularExpression for `pattern`.
private func _ltxCachedRegex(_ pattern: String,
                              options: NSRegularExpression.Options = []) -> NSRegularExpression? {
    let key = options.rawValue == 0 ? pattern : "\(options.rawValue):\(pattern)"
    _ltxLock.lock()
    defer { _ltxLock.unlock() }
    if let cached = _ltxRegexCache[key] { return cached }
    guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return nil }
    _ltxRegexCache[key] = regex
    return regex
}

/// Converts a supported subset of LaTeX into Markdown.
///
/// Supports LaTeX structures used in notes, technical documents, and Overleaf exports.
public struct LaTeXParser {
    public init() {}

    public func convertToMarkdown(_ latex: String) -> String {
        let normalized = latex
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        // Strip % comments (not preceded by \)
        let decommented = stripComments(normalized)
        let body = extractDocumentBody(decommented)

        // Collect metadata for \maketitle
        let titleMeta = extractMeta(decommented, command: "\\title")
        let authorMeta = extractMeta(decommented, command: "\\author")
        let dateMeta = extractMeta(decommented, command: "\\date")

        // Collect \footnote{} definitions
        var footnoteDefs: [String] = []

        let lines = body.components(separatedBy: "\n")
        var output: [String] = []
        var listStack: [ListType] = []
        var inVerbatim = false
        var inQuote = false
        var inAbstract = false
        var inFigure = false
        var figureCaption = ""
        var figureImage = ""
        var inDescription = false
        var descBuffer = ""
        var mathDisplayBuffer: [String] = []
        var inMathDisplay = false
        var alignEnvName = ""
        var inTheorem = false
        var theoremName = ""
        var theoremBuffer: [String] = []
        var inCenterEnv = false

        let theoremEnvs: Set<String> = ["theorem","lemma","corollary","proposition","definition","example","remark","proof"]
        let mathDisplayEnvs: Set<String> = ["equation","equation*","align","align*","gather","gather*","multline","multline*","split","displaymath"]

        func closeListsIfNeeded() {
            if !listStack.isEmpty {
                listStack.removeAll()
                output.append("")
            }
        }

        func closeDescriptionIfNeeded() {
            if inDescription {
                output.append("</dl>")
                output.append("")
                inDescription = false
                descBuffer = ""
            }
        }

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            // --- verbatim ---
            if inVerbatim {
                if trimmed.hasPrefix("\\end{verbatim}") {
                    output.append("```")
                    output.append("")
                    inVerbatim = false
                } else {
                    output.append(line)
                }
                continue
            }

            // --- math display buffer ---
            if inMathDisplay {
                if trimmed == "$$" || trimmed == "\\]" || (trimmed == "\\end{\(alignEnvName)}" ) {
                    let content = mathDisplayBuffer.joined(separator: "\n")
                    output.append("$$")
                    output.append(content)
                    output.append("$$")
                    output.append("")
                    mathDisplayBuffer = []
                    inMathDisplay = false
                    alignEnvName = ""
                } else {
                    mathDisplayBuffer.append(line)
                }
                continue
            }

            // --- theorem buffer ---
            if inTheorem {
                if trimmed == "\\end{\(theoremName)}" {
                    let content = theoremBuffer.joined(separator: " ")
                    output.append("> **\(theoremName.capitalized).** \(convertInline(content, footnoteDefs: &footnoteDefs))")
                    output.append("")
                    theoremBuffer = []
                    inTheorem = false
                    theoremName = ""
                } else {
                    theoremBuffer.append(trimmed)
                }
                continue
            }

            // --- figure ---
            if inFigure {
                if trimmed.hasPrefix("\\end{figure}") {
                    let caption = figureCaption.isEmpty ? "" : figureCaption
                    output.append("![\(caption)](\(figureImage))")
                    output.append("")
                    inFigure = false
                    figureCaption = ""
                    figureImage = ""
                } else if trimmed.hasPrefix("\\includegraphics") {
                    if let m = matchFirst(trimmed, pattern: #"\\includegraphics(?:\[[^\]]*\])?\{([^{}]+)\}"#) {
                        figureImage = m
                    }
                } else if trimmed.hasPrefix("\\caption") {
                    figureCaption = extractArg(trimmed, command: "\\caption") ?? figureCaption
                }
                continue
            }

            // --- abstract ---
            if inAbstract {
                if trimmed.hasPrefix("\\end{abstract}") {
                    output.append("")
                    inAbstract = false
                } else {
                    output.append("> \(convertInline(trimmed, footnoteDefs: &footnoteDefs))")
                }
                continue
            }

            // --- center/flushleft/flushright ---
            if inCenterEnv {
                if trimmed.hasPrefix("\\end{center}") || trimmed.hasPrefix("\\end{flushleft}") || trimmed.hasPrefix("\\end{flushright}") {
                    output.append("</div>")
                    output.append("")
                    inCenterEnv = false
                } else {
                    output.append(convertInline(trimmed, footnoteDefs: &footnoteDefs))
                }
                continue
            }

            // --- description list ---
            if inDescription {
                if trimmed.hasPrefix("\\end{description}") {
                    closeDescriptionIfNeeded()
                    continue
                }
                if let m = matchFirst(trimmed, pattern: #"\\item\[([^\]]*)\](.*)"#, group: 1),
                   let rest2 = matchFirst(trimmed, pattern: #"\\item\[([^\]]*)\](.*)"#, group: 2) {
                    if !descBuffer.isEmpty {
                        output.append("<dd>\(convertInline(descBuffer, footnoteDefs: &footnoteDefs))</dd>")
                        descBuffer = ""
                    }
                    output.append("<dt>\(convertInline(m, footnoteDefs: &footnoteDefs))</dt>")
                    descBuffer = rest2.trimmingCharacters(in: .whitespaces)
                } else if trimmed.hasPrefix("\\item") {
                    let content = String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                    descBuffer += (descBuffer.isEmpty ? "" : " ") + content
                } else {
                    descBuffer += (descBuffer.isEmpty ? "" : " ") + trimmed
                }
                continue
            }

            if trimmed.isEmpty {
                output.append("")
                continue
            }

            // --- begin environments ---
            if trimmed.hasPrefix("\\begin{verbatim}") {
                closeListsIfNeeded()
                output.append("```")
                inVerbatim = true
                continue
            }
            if trimmed.hasPrefix("\\begin{abstract}") {
                closeListsIfNeeded()
                output.append("> **Abstract**")
                inAbstract = true
                continue
            }
            if trimmed.hasPrefix("\\begin{figure}") {
                closeListsIfNeeded()
                inFigure = true
                continue
            }
            if trimmed.hasPrefix("\\begin{center}") {
                closeListsIfNeeded()
                output.append("<div style=\"text-align: center\">")
                inCenterEnv = true; continue
            }
            if trimmed.hasPrefix("\\begin{flushleft}") {
                closeListsIfNeeded()
                output.append("<div style=\"text-align: left\">")
                inCenterEnv = true; continue
            }
            if trimmed.hasPrefix("\\begin{flushright}") {
                closeListsIfNeeded()
                output.append("<div style=\"text-align: right\">")
                inCenterEnv = true; continue
            }
            if trimmed.hasPrefix("\\begin{description}") {
                closeListsIfNeeded()
                output.append("<dl>")
                inDescription = true; continue
            }
            // Tabular
            if trimmed.hasPrefix("\\begin{tabular}") {
                let tabResult = convertTabular(lines: lines, currentLine: trimmed)
                output.append(contentsOf: tabResult.rows)
                // skip lines until \end{tabular}
                continue
            }
            // Math display environments
            if trimmed.hasPrefix("$$") && trimmed == "$$" {
                inMathDisplay = true; continue
            }
            if trimmed == "\\[" {
                inMathDisplay = true; continue
            }
            for envName in mathDisplayEnvs {
                if trimmed == "\\begin{\(envName)}" {
                    inMathDisplay = true
                    alignEnvName = envName
                    break
                }
            }
            if inMathDisplay { continue }
            // Inline $$...$$ on one line
            if trimmed.hasPrefix("$$") && trimmed.hasSuffix("$$") && trimmed.count > 4 {
                let inner = String(trimmed.dropFirst(2).dropLast(2))
                output.append("$$")
                output.append(inner)
                output.append("$$")
                output.append("")
                continue
            }
            // Theorem environments
            for envName in theoremEnvs {
                if trimmed == "\\begin{\(envName)}" {
                    inTheorem = true
                    theoremName = envName
                    break
                }
            }
            if inTheorem { continue }

            if trimmed.hasPrefix("\\begin{quote}") {
                closeListsIfNeeded()
                inQuote = true; continue
            }
            if trimmed.hasPrefix("\\end{quote}") {
                inQuote = false; output.append(""); continue
            }
            if trimmed.hasPrefix("\\begin{itemize}") {
                listStack.append(.unordered); continue
            }
            if trimmed.hasPrefix("\\begin{enumerate}") {
                listStack.append(.ordered); continue
            }
            if trimmed.hasPrefix("\\end{itemize}") || trimmed.hasPrefix("\\end{enumerate}") {
                if !listStack.isEmpty { _ = listStack.removeLast() }
                if listStack.isEmpty { output.append("") }
                continue
            }

            // Commands
            if trimmed == "\\maketitle" {
                if let t = titleMeta {
                    output.append("# \(t)")
                    output.append("")
                }
                if let a = authorMeta {
                    output.append("**Author:** \(a)")
                    output.append("")
                }
                if let d = dateMeta {
                    output.append("**Date:** \(d)")
                    output.append("")
                }
                continue
            }
            if trimmed == "\\tableofcontents" {
                output.append("<!-- toc -->")
                output.append("")
                continue
            }
            if trimmed == "\\appendix" {
                output.append("---")
                output.append("## Appendix")
                output.append("")
                continue
            }
            if trimmed == "\\newpage" || trimmed == "\\pagebreak" {
                output.append("---")
                output.append("")
                continue
            }
            if trimmed == "\\\\" || trimmed == "\\newline" {
                output.append("")
                continue
            }
            if trimmed.hasPrefix("\\vspace") {
                let amt = extractArg(trimmed, command: "\\vspace") ?? "1em"
                output.append("<div style=\"margin-top: \(amt)\"></div>")
                output.append("")
                continue
            }

            if let converted = convertHeading(trimmed) {
                closeListsIfNeeded()
                let lineValue = inQuote ? "> \(converted)" : converted
                output.append(lineValue)
                output.append("")
                continue
            }

            if let chapter = extractArg(trimmed, command: "\\chapter") {
                closeListsIfNeeded()
                output.append("# \(convertInline(chapter, footnoteDefs: &footnoteDefs))")
                output.append("")
                continue
            }

            if trimmed.hasPrefix("\\noindent\\rule{\\linewidth}{0.4pt}") {
                closeListsIfNeeded()
                output.append(inQuote ? "> ---" : "---")
                output.append("")
                continue
            }

            // Label / ref / cite cross references
            if trimmed.hasPrefix("\\label{") || trimmed.hasPrefix("\\ref{") || trimmed.hasPrefix("\\cite{") {
                let inline = convertInline(trimmed, footnoteDefs: &footnoteDefs)
                output.append(inQuote ? "> \(inline)" : inline)
                continue
            }

            // List items
            if trimmed.hasPrefix("\\item") {
                let rest = String(trimmed.dropFirst("\\item".count)).trimmingCharacters(in: .whitespaces)
                // description item with label
                if rest.hasPrefix("[") {
                    if let endBracket = rest.firstIndex(of: "]") {
                        let label = String(rest[rest.index(after: rest.startIndex)..<endBracket])
                        let content = String(rest[rest.index(after: endBracket)...]).trimmingCharacters(in: .whitespaces)
                        let inline = convertInline(content, footnoteDefs: &footnoteDefs)
                        let marker = listStack.last == .ordered ? "1." : "-"
                        let itemLine = "**\(label)**: \(marker) \(inline)"
                        output.append(inQuote ? "> \(itemLine)" : itemLine)
                        continue
                    }
                }
                let inline = convertInline(rest, footnoteDefs: &footnoteDefs)
                let marker: String = listStack.last == .ordered ? "1." : "-"
                let itemLine = "\(marker) \(inline)"
                output.append(inQuote ? "> \(itemLine)" : itemLine)
                continue
            }

            closeListsIfNeeded()
            let inline = convertInline(trimmed, footnoteDefs: &footnoteDefs)
            output.append(inQuote ? "> \(inline)" : inline)
        }

        // Append footnotes
        if !footnoteDefs.isEmpty {
            output.append("")
            for (i, text) in footnoteDefs.enumerated() {
                output.append("[^\(i + 1)]: \(text)")
            }
        }

        while output.last?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true {
            _ = output.popLast()
        }
        return output.joined(separator: "\n")
    }

    // MARK: - Tabular

    private struct TabularResult {
        let rows: [String]
    }

    private func convertTabular(lines: [String], currentLine: String) -> TabularResult {
        // Parse colspec from currentLine: \begin{tabular}{lcr|}
        var colAligns: [String] = []
        if let specM = matchFirst(currentLine, pattern: #"\\begin\{tabular\}\{([^}]+)\}"#) {
            for ch in specM {
                switch ch {
                case "l": colAligns.append(":---")
                case "c": colAligns.append(":---:")
                case "r": colAligns.append("---:")
                default: break
                }
            }
        }
        if colAligns.isEmpty { colAligns = [":---", ":---"] }

        // Collect lines until \end{tabular}
        var tableLines: [String] = []
        for l in lines {
            let t = l.trimmingCharacters(in: .whitespaces)
            if t == currentLine { continue }
            if t.hasPrefix("\\end{tabular}") { break }
            if t == "\\hline" { continue }
            tableLines.append(t)
        }

        // Build GFM table
        var rows: [String] = []
        var isHeader = true
        for tl in tableLines {
            guard !tl.isEmpty else { continue }
            // Remove trailing \\
            var row = tl
            if row.hasSuffix("\\\\") { row = String(row.dropLast(2)).trimmingCharacters(in: .whitespaces) }
            let cells = row.components(separatedBy: "&").map { $0.trimmingCharacters(in: .whitespaces) }
            rows.append("| " + cells.joined(separator: " | ") + " |")
            if isHeader {
                rows.append("| " + colAligns.joined(separator: " | ") + " |")
                isHeader = false
            }
        }
        return TabularResult(rows: rows)
    }

    // MARK: - Document extraction

    private func extractDocumentBody(_ latex: String) -> String {
        guard let startRange = latex.range(of: "\\begin{document}") else { return latex }
        let remaining = latex[startRange.upperBound...]
        if let endRange = remaining.range(of: "\\end{document}") {
            return String(remaining[..<endRange.lowerBound])
        }
        return String(remaining)
    }

    private func stripComments(_ text: String) -> String {
        let lines = text.components(separatedBy: "\n")
        return lines.map { line -> String in
            var result = ""
            var i = line.startIndex
            while i < line.endIndex {
                let ch = line[i]
                if ch == "\\" {
                    result.append(ch)
                    let next = line.index(after: i)
                    if next < line.endIndex {
                        result.append(line[next])
                        i = line.index(after: next)
                    } else {
                        i = next
                    }
                } else if ch == "%" {
                    break // rest is comment
                } else {
                    result.append(ch)
                    i = line.index(after: i)
                }
            }
            return result
        }.joined(separator: "\n")
    }

    private func extractMeta(_ latex: String, command: String) -> String? {
        for line in latex.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let val = extractArg(trimmed, command: command) {
                return val
            }
        }
        return nil
    }

    // MARK: - Heading conversion

    private func convertHeading(_ line: String) -> String? {
        if let value = extractArg(line, command: "\\section") {
            return "# \(convertInline(value, footnoteDefs: nil))"
        }
        if let value = extractArg(line, command: "\\subsection") {
            return "## \(convertInline(value, footnoteDefs: nil))"
        }
        if let value = extractArg(line, command: "\\subsubsection") {
            return "### \(convertInline(value, footnoteDefs: nil))"
        }
        if let value = extractArg(line, command: "\\paragraph") {
            return "#### \(convertInline(value, footnoteDefs: nil))"
        }
        if let value = extractArg(line, command: "\\subparagraph") {
            return "##### \(convertInline(value, footnoteDefs: nil))"
        }
        return nil
    }

    private func extractArg(_ line: String, command: String) -> String? {
        guard line.hasPrefix(command), let open = line.firstIndex(of: "{"), let close = line.lastIndex(of: "}") else {
            return nil
        }
        guard open < close else { return nil }
        return String(line[line.index(after: open)..<close])
    }

    // MARK: - Inline conversion

    private func convertInline(_ text: String, footnoteDefs: inout [String]) -> String {
        var value = text
        var defs = footnoteDefs

        // Math: $...$ inline
        value = replace(value, pattern: #"\$\$(.+?)\$\$"#) { groups in "$$\(groups[0])$$" }
        value = replace(value, pattern: #"(?<!\$)\$(?!\$)(.+?)(?<!\$)\$(?!\$)"#) { groups in "$\(groups[0])$" }
        // \(...\) inline math
        value = value.replacingOccurrences(of: "\\(", with: "$").replacingOccurrences(of: "\\)", with: "$")
        // \[...\] display math
        value = value.replacingOccurrences(of: "\\[", with: "$$").replacingOccurrences(of: "\\]", with: "$$")

        value = replace(value, pattern: #"\\textbackslash\{\}"#) { _ in "\\" }
        value = replace(value, pattern: #"\\textasciicircum\{\}"#) { _ in "^" }
        value = replace(value, pattern: #"\\textasciitilde\{\}"#) { _ in "~" }

        value = replace(value, pattern: #"\\href\{([^{}]+)\}\{([^{}]+)\}"#) { groups in
            "[\(convertInline(groups[1], footnoteDefs: nil))](\(convertInline(groups[0], footnoteDefs: nil)))"
        }
        value = replace(value, pattern: #"\\includegraphics(?:\[[^\]]*\])?\{([^{}]+)\}"#) { groups in
            "![](\(convertInline(groups[0], footnoteDefs: nil)))"
        }
        value = replace(value, pattern: #"\\texttt\{([^{}]+)\}"#) { groups in
            "`\(convertInline(groups[0], footnoteDefs: nil))`"
        }
        value = replace(value, pattern: #"\\textbf\{\\emph\{([^{}]+)\}\}"#) { groups in
            "***\(convertInline(groups[0], footnoteDefs: nil))***"
        }
        value = replace(value, pattern: #"\\emph\{\\textbf\{([^{}]+)\}\}"#) { groups in
            "***\(convertInline(groups[0], footnoteDefs: nil))***"
        }
        value = replace(value, pattern: #"\\textbf\{([^{}]+)\}"#) { groups in
            "**\(convertInline(groups[0], footnoteDefs: nil))**"
        }
        value = replace(value, pattern: #"\\emph\{([^{}]+)\}"#) { groups in
            "*\(convertInline(groups[0], footnoteDefs: nil))*"
        }
        value = replace(value, pattern: #"\\textit\{([^{}]+)\}"#) { groups in
            "*\(convertInline(groups[0], footnoteDefs: nil))*"
        }
        value = replace(value, pattern: #"\\underline\{([^{}]+)\}"#) { groups in
            "<u>\(convertInline(groups[0], footnoteDefs: nil))</u>"
        }
        value = replace(value, pattern: #"\\textsc\{([^{}]+)\}"#) { groups in
            "<span style=\"font-variant: small-caps\">\(convertInline(groups[0], footnoteDefs: nil))</span>"
        }
        value = replace(value, pattern: #"\\textrm\{([^{}]+)\}"#) { groups in convertInline(groups[0], footnoteDefs: nil) }
        value = replace(value, pattern: #"\\textsf\{([^{}]+)\}"#) { groups in convertInline(groups[0], footnoteDefs: nil) }
        value = replace(value, pattern: #"\\url\{([^{}]+)\}"#) { groups in "<\(groups[0])>" }
        value = replace(value, pattern: #"\\textcolor\{([^{}]+)\}\{([^{}]+)\}"#) { groups in
            "<span style=\"color: \(groups[0])\">\(convertInline(groups[1], footnoteDefs: nil))</span>"
        }
        value = replace(value, pattern: #"\\colorbox\{([^{}]+)\}\{([^{}]+)\}"#) { groups in
            "<span style=\"background: \(groups[0])\">\(convertInline(groups[1], footnoteDefs: nil))</span>"
        }
        // Font sizes
        let fontSizes: [(String, String)] = [
            ("\\tiny", "0.6em"), ("\\scriptsize", "0.7em"), ("\\footnotesize", "0.8em"),
            ("\\small", "0.9em"), ("\\normalsize", "1em"), ("\\large", "1.2em"),
            ("\\Large", "1.44em"), ("\\LARGE", "1.73em"), ("\\huge", "2.07em"), ("\\Huge", "2.49em")
        ]
        for (cmd, size) in fontSizes {
            value = replace(value, pattern: "\\\\\(NSRegularExpression.escapedPattern(for: String(cmd.dropFirst(1))))" + #"\{([^{}]+)\}"#) { groups in
                "<span style=\"font-size: \(size)\">\(convertInline(groups[0], footnoteDefs: nil))</span>"
            }
        }
        // \label{} \ref{} \cite{}
        value = replace(value, pattern: #"\\label\{([^{}]+)\}"#) { groups in "<a id=\"\(groups[0])\"></a>" }
        value = replace(value, pattern: #"\\ref\{([^{}]+)\}"#) { groups in "[↑](#\(groups[0]))" }
        value = replace(value, pattern: #"\\cite\{([^{}]+)\}"#) { groups in "[\(groups[0])]" }
        // \footnote{}
        value = replace(value, pattern: #"\\footnote\{([^{}]+)\}"#) { groups in
            let n = defs.count + 1
            defs.append(convertInline(groups[0], footnoteDefs: nil))
            return "[^\(n)]"
        }
        value = replace(value, pattern: #"\\sout\{([^{}]+)\}"#) { groups in
            "~~\(convertInline(groups[0], footnoteDefs: nil))~~"
        }

        footnoteDefs = defs
        value = unescapeLaTeX(value)
        return value
    }

    /// Overload without footnote collection (for headings and nested calls).
    private func convertInline(_ text: String, footnoteDefs: [String]?) -> String {
        var defs: [String] = footnoteDefs ?? []
        return convertInline(text, footnoteDefs: &defs)
    }

    // MARK: - Helpers

    private func matchFirst(_ input: String, pattern: String, group: Int = 1) -> String? {
        guard let regex = _ltxCachedRegex(pattern) else { return nil }
        let ns = input as NSString
        guard let m = regex.firstMatch(in: input, range: NSRange(location: 0, length: ns.length)),
              let r = Range(m.range(at: group), in: input) else { return nil }
        return String(input[r])
    }

    private func replace(_ input: String, pattern: String, transform: ([String]) -> String) -> String {
        guard let regex = _ltxCachedRegex(pattern) else { return input }
        let ns = input as NSString
        let matches = regex.matches(in: input, options: [], range: NSRange(location: 0, length: ns.length))

        var result = input
        for match in matches.reversed() {
            guard let fullRange = Range(match.range(at: 0), in: result) else { continue }
            var groups: [String] = []
            for idx in 1..<match.numberOfRanges {
                let range = match.range(at: idx)
                if let swiftRange = Range(range, in: result) {
                    groups.append(String(result[swiftRange]))
                }
            }
            result.replaceSubrange(fullRange, with: transform(groups))
        }
        return result
    }

    private func unescapeLaTeX(_ text: String) -> String {
        var value = text
        let replacements: [(String, String)] = [
            ("\\%", "%"), ("\\&", "&"), ("\\#", "#"), ("\\$", "$"),
            ("\\_", "_"), ("\\{", "{"), ("\\}", "}"),
        ]
        for (source, target) in replacements {
            value = value.replacingOccurrences(of: source, with: target)
        }
        return value
    }

    private enum ListType {
        case unordered
        case ordered
    }
}
