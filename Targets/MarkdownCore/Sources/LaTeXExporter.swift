import Foundation

/// Exports Markdown content to a LaTeX `.tex` document.
public struct LaTeXExporter {
    /// Controls which LaTeX engine and Unicode support level to target
    public enum UnicodeMode {
        /// Traditional pdfLaTeX with inputenc/fontenc (limited Unicode)
        case pdflatex
        /// XeTeX with fontspec (full Unicode support, system fonts)
        case xetex
        /// LuaTeX with fontspec (full Unicode support, Lua extensions)
        case luatex
    }

    private let unicodeMode: UnicodeMode

    public init(unicodeMode: UnicodeMode = .xetex) {
        self.unicodeMode = unicodeMode
    }

    public func export(markdown: String) -> String {
        var usesAmsmath = false
        var usesXcolor = false
        var usesTcolorbox = false
        let body = convertBlocks(markdown, usesAmsmath: &usesAmsmath, usesXcolor: &usesXcolor, usesTcolorbox: &usesTcolorbox)

        let packages = buildPackageList(
            usesAmsmath: usesAmsmath,
            usesXcolor: usesXcolor,
            usesTcolorbox: usesTcolorbox
        )

        return """
        \\documentclass{article}
        \(packages)
        \\begin{document}

        \(body)
        \\end{document}
        """
    }

    private func buildPackageList(usesAmsmath: Bool, usesXcolor: Bool, usesTcolorbox: Bool) -> String {
        var packages = ""

        switch unicodeMode {
        case .pdflatex:
            packages = """
            \\usepackage[utf8]{inputenc}
            \\usepackage[T1]{fontenc}
            """
        case .xetex:
            packages = """
            \\usepackage{fontspec}
            \\defaultfontfeatures{Ligatures=TeX}
            """
        case .luatex:
            packages = """
            \\usepackage{fontspec}
            \\defaultfontfeatures{Ligatures=TeX}
            """
        }

        packages += """

        \\usepackage{hyperref}
        \\usepackage{graphicx}
        \\usepackage[normalem]{ulem}
        \\usepackage{geometry}
        """

        if usesAmsmath { packages += "\n\\usepackage{amsmath}\n\\usepackage{amssymb}" }
        if usesXcolor  { packages += "\n\\usepackage{xcolor}" }
        if usesTcolorbox { packages += "\n\\usepackage{tcolorbox}" }

        return packages
    }

    public func exportToData(markdown: String) throws -> Data {
        let latex = export(markdown: markdown)
        guard let data = latex.data(using: .utf8) else {
            throw LaTeXExportError.encodingFailed
        }
        return data
    }

    private func convertBlocks(_ markdown: String, usesAmsmath: inout Bool, usesXcolor: inout Bool, usesTcolorbox: inout Bool) -> String {
        // Pre-pass: collect footnotes [^id]: text
        var footnoteDefs: [String: String] = [:]
        var footnoteOrder: [String] = []
        var cleanedLines: [String] = []
        let fnDefPat = try? NSRegularExpression(pattern: #"^\[\^([^\]]+)\]:\s+(.+)$"#)
        for line in markdown.components(separatedBy: .newlines) {
            let ns = line as NSString
            let range = NSRange(location: 0, length: ns.length)
            if let m = fnDefPat?.firstMatch(in: line, range: range),
               let idR = Range(m.range(at: 1), in: line),
               let txtR = Range(m.range(at: 2), in: line) {
                let id = String(line[idR])
                footnoteDefs[id] = String(line[txtR])
                if !footnoteOrder.contains(id) { footnoteOrder.append(id) }
                continue
            }
            cleanedLines.append(line)
        }
        let lines = cleanedLines

        var output: [String] = []
        var paragraphBuffer: [String] = []
        var listState: ListState = .none
        var inCodeBlock = false
        var codeFence = "```"
        var inBlockquote = false
        var inMathBlock = false

        func flushParagraph() {
            guard !paragraphBuffer.isEmpty else { return }
            let text = paragraphBuffer.joined(separator: " ")
            output.append(convertInline(text, footnoteDefs: footnoteDefs, usesXcolor: &usesXcolor, usesAmsmath: &usesAmsmath))
            output.append("")
            paragraphBuffer.removeAll()
        }

        func closeListIfNeeded() {
            switch listState {
            case .unordered:
                output.append("\\end{itemize}")
                output.append("")
            case .ordered:
                output.append("\\end{enumerate}")
                output.append("")
            case .none:
                break
            }
            listState = .none
        }

        func closeBlockquoteIfNeeded() {
            if inBlockquote {
                flushParagraph()
                closeListIfNeeded()
                output.append("\\end{quote}")
                output.append("")
                inBlockquote = false
            }
        }

        var lineIndex = 0
        while lineIndex < lines.count {
            let line = lines[lineIndex]
            lineIndex += 1

            if inMathBlock {
                let t = line.trimmingCharacters(in: .whitespaces)
                if t == "$$" {
                    output.append("\\]")
                    output.append("")
                    inMathBlock = false
                } else {
                    output.append(line)
                }
                continue
            }

            if inCodeBlock {
                if line.hasPrefix(codeFence) {
                    output.append("\\end{verbatim}")
                    output.append("")
                    inCodeBlock = false
                    continue
                }
                output.append(line)
                continue
            }

            let trimmed = line.trimmingCharacters(in: .whitespaces)

            // Math block $$
            if trimmed == "$$" {
                flushParagraph()
                closeListIfNeeded()
                closeBlockquoteIfNeeded()
                output.append("\\[")
                inMathBlock = true
                usesAmsmath = true
                continue
            }

            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                flushParagraph()
                closeListIfNeeded()
                closeBlockquoteIfNeeded()
                codeFence = trimmed.hasPrefix("~~~") ? "~~~" : "```"
                output.append("\\begin{verbatim}")
                inCodeBlock = true
                continue
            }

            if trimmed.isEmpty {
                flushParagraph()
                closeListIfNeeded()
                closeBlockquoteIfNeeded()
                continue
            }

            let blockquotePrefix = trimmed.hasPrefix(">")
            if blockquotePrefix && !inBlockquote {
                flushParagraph()
                closeListIfNeeded()

                // Admonition check
                let bqContent = String(trimmed.dropFirst(1)).trimmingCharacters(in: .whitespaces)
                if bqContent.hasPrefix("[!") && bqContent.hasSuffix("]") {
                    let keyword = String(bqContent.dropFirst(2).dropLast(1)).capitalized
                    usesTcolorbox = true
                    output.append("\\begin{tcolorbox}[title=\(keyword)]")
                    inBlockquote = true
                    continue
                }
                output.append("\\begin{quote}")
                inBlockquote = true
            } else if !blockquotePrefix && inBlockquote {
                closeBlockquoteIfNeeded()
            }

            let content = blockquotePrefix
                ? String(trimmed.dropFirst(1)).trimmingCharacters(in: .whitespaces)
                : trimmed

            if inBlockquote && (content.hasPrefix("[!") && content.hasSuffix("]")) { continue }

            if isHorizontalRule(content) {
                flushParagraph()
                closeListIfNeeded()
                output.append("\\noindent\\rule{\\linewidth}{0.4pt}")
                output.append("")
                continue
            }

            if let heading = parseHeading(content) {
                flushParagraph()
                closeListIfNeeded()
                output.append(heading)
                output.append("")
                continue
            }

            // GFM table detection
            if lineIndex < lines.count {
                let nextLine = lines[lineIndex].trimmingCharacters(in: .whitespaces)
                if isTableSeparator(nextLine) {
                    flushParagraph()
                    closeListIfNeeded()
                    // Collect table
                    let headerCells = splitTableRow(content)
                    let sepCells = splitTableRow(nextLine)
                    let colSpec = sepCells.map { cell -> String in
                        let c = cell.trimmingCharacters(in: .whitespaces)
                        if c.hasPrefix(":") && c.hasSuffix(":") { return "c" }
                        if c.hasSuffix(":") { return "r" }
                        return "l"
                    }.joined(separator: "|")
                    lineIndex += 1 // skip separator
                    output.append("\\begin{tabular}{\(colSpec)}")
                    output.append("\\hline")
                    output.append(headerCells.map { escapeLaTeX($0.trimmingCharacters(in: .whitespaces)) }.joined(separator: " & ") + " \\\\")
                    output.append("\\hline")
                    while lineIndex < lines.count {
                        let rowLine = lines[lineIndex].trimmingCharacters(in: .whitespaces)
                        if rowLine.isEmpty || !rowLine.contains("|") { break }
                        let cells = splitTableRow(rowLine)
                        output.append(cells.map { escapeLaTeX($0.trimmingCharacters(in: .whitespaces)) }.joined(separator: " & ") + " \\\\")
                        lineIndex += 1
                    }
                    output.append("\\hline")
                    output.append("\\end{tabular}")
                    output.append("")
                    continue
                }
            }

            if let item = parseUnorderedItem(content, usesAmsmath: &usesAmsmath) {
                flushParagraph()
                if listState == .ordered { closeListIfNeeded() }
                if listState != .unordered {
                    output.append("\\begin{itemize}")
                    listState = .unordered
                }
                output.append("\\item \(convertInline(item, footnoteDefs: footnoteDefs, usesXcolor: &usesXcolor, usesAmsmath: &usesAmsmath))")
                continue
            }

            if let item = parseOrderedItem(content) {
                flushParagraph()
                if listState == .unordered { closeListIfNeeded() }
                if listState != .ordered {
                    output.append("\\begin{enumerate}")
                    listState = .ordered
                }
                output.append("\\item \(convertInline(item, footnoteDefs: footnoteDefs, usesXcolor: &usesXcolor, usesAmsmath: &usesAmsmath))")
                continue
            }

            closeListIfNeeded()
            paragraphBuffer.append(content)
        }

        flushParagraph()
        closeListIfNeeded()
        closeBlockquoteIfNeeded()

        if inCodeBlock { output.append("\\end{verbatim}") }
        if inMathBlock { output.append("\\]") }

        return output.joined(separator: "\n")
    }

    private func parseHeading(_ line: String) -> String? {
        var level = 0
        for char in line {
            if char == "#" { level += 1 } else { break }
        }
        guard level >= 1 && level <= 6 else { return nil }
        guard line.count > level else { return nil }
        let idx = line.index(line.startIndex, offsetBy: level)
        guard line[idx] == " " else { return nil }
        let title = convertInlinePlain(String(line[line.index(after: idx)...]).trimmingCharacters(in: .whitespaces))
        switch level {
        case 1: return "\\section{\(title)}"
        case 2: return "\\subsection{\(title)}"
        case 3: return "\\subsubsection{\(title)}"
        case 4: return "\\paragraph{\(title)}"
        case 5: return "\\subparagraph{\(title)}"
        default: return "\\textbf{\(title)}"
        }
    }

    private func parseUnorderedItem(_ line: String, usesAmsmath: inout Bool) -> String? {
        guard line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("+ ") else { return nil }
        let rest = String(line.dropFirst(2))
        // Task list
        if rest.hasPrefix("[ ] ") {
            usesAmsmath = true
            return "[$\\square$] " + String(rest.dropFirst(4))
        }
        if rest.lowercased().hasPrefix("[x] ") {
            usesAmsmath = true
            return "[$\\boxtimes$] " + String(rest.dropFirst(4))
        }
        return rest
    }

    private func parseOrderedItem(_ line: String) -> String? {
        guard let dot = line.firstIndex(of: ".") else { return nil }
        let number = line[line.startIndex..<dot]
        guard Int(number) != nil else { return nil }
        let afterDot = line.index(after: dot)
        guard afterDot < line.endIndex, line[afterDot] == " " else { return nil }
        return String(line[line.index(after: afterDot)...])
    }

    private func isHorizontalRule(_ line: String) -> Bool {
        guard line.count >= 3 else { return false }
        let filtered = line.filter { !$0.isWhitespace }
        guard let first = filtered.first, ["-", "*", "_"].contains(first) else { return false }
        return filtered.allSatisfy { $0 == first }
    }

    private func isTableSeparator(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("|") else { return false }
        let cells = splitTableRow(trimmed)
        return !cells.isEmpty && cells.allSatisfy { cell in
            let c = cell.trimmingCharacters(in: .whitespaces)
            guard !c.isEmpty else { return true }
            let stripped = c.replacingOccurrences(of: ":", with: "").replacingOccurrences(of: "-", with: "")
            return stripped.isEmpty && c.contains("-")
        }
    }

    private func splitTableRow(_ line: String) -> [String] {
        var t = line.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("|") { t = String(t.dropFirst()) }
        if t.hasSuffix("|") { t = String(t.dropLast()) }
        return t.components(separatedBy: "|")
    }

    /// The destination of a Markdown link without its title (`img.png "Logo"` → `img.png`) and angle brackets.
    static func linkTarget(_ destination: String) -> String {
        var target = destination.trimmingCharacters(in: .whitespaces)
        if target.hasPrefix("<"), let close = target.firstIndex(of: ">") {
            return String(target[target.index(after: target.startIndex)..<close])
        }
        if let space = target.range(of: " \""), target.hasSuffix("\"") { target = String(target[..<space.lowerBound]) }
        return target
    }

    /// URLs keep their characters for \href; only % and # (comment and parameter characters) need a backslash.
    static func escapeURL(_ url: String) -> String {
        url.replacingOccurrences(of: "\\", with: "/")
            .replacingOccurrences(of: "%", with: "\\%")
            .replacingOccurrences(of: "#", with: "\\#")
    }

    // MARK: - Inline conversion with full feature set

    private func convertInline(_ text: String, footnoteDefs: [String: String], usesXcolor: inout Bool, usesAmsmath: inout Bool) -> String {
        var value = text
        var placeholders: [String: String] = [:]
        var xcolorUsed = usesXcolor
        var amsmathUsed = usesAmsmath

        func stash(_ latex: String) -> String {
            let token = "§§LATEX\(placeholders.count)§§"
            placeholders[token] = latex
            return token
        }

        // Inline code first: `echo $HOME $PATH` is code, not math.
        value = replaceRegex(value, pattern: #"`([^`]+)`"#) { groups in
            stash("\\texttt{\(escapeLaTeX(groups[0]))}")
        }

        // Math passthrough — protect $...$ and $$...$$ from escaping. "$5 and $10" is not math (no space just
        // inside the dollars, no digit after the closing one).
        value = replaceRegex(value, pattern: #"\$\$(.+?)\$\$"#, options: [.dotMatchesLineSeparators]) { groups in
            amsmathUsed = true
            return stash("\\[\(groups[0])\\]")
        }
        value = replaceRegex(value, pattern: #"(?<![\\$\d])\$(?=[^\s$])([^$\n]*?[^\s$\\])\$(?![\d$])"#) { groups in
            amsmathUsed = true
            return stash("$\(groups[0])$")
        }

        // Highlights ==text==
        value = replaceRegex(value, pattern: #"==(.+?)=="#) { groups in
            xcolorUsed = true
            return stash("\\colorbox{yellow}{\(escapeLaTeX(groups[0]))}")
        }

        // Superscript ^text^
        value = replaceRegex(value, pattern: #"\^([^\^]+)\^"#) { groups in
            stash("\\textsuperscript{\(escapeLaTeX(groups[0]))}")
        }

        // Subscript ~text~ (single)
        value = replaceRegex(value, pattern: #"(?<!~)~(?!~)([^~]+?)(?<!~)~(?!~)"#) { groups in
            stash("\\textsubscript{\(escapeLaTeX(groups[0]))}")
        }

        // Images
        value = replaceRegex(value, pattern: #"!\[([^\]]*)\]\(([^)]+)\)"#) { groups in
            // File names are passed as written (graphicx reads my_image.png; \_ would not be found).
            let path = Self.linkTarget(groups[1])
            return stash("\\includegraphics[width=\\linewidth]{\(path)}")
        }

        // Links
        value = replaceRegex(value, pattern: #"\[([^\]]+)\]\(([^)]+)\)"#) { groups in
            stash("\\href{\(Self.escapeURL(Self.linkTarget(groups[1])))}{\(escapeLaTeX(groups[0]))}")
        }

        // Footnote references [^id]
        value = replaceRegex(value, pattern: #"\[\^([^\]]+)\]"#) { groups in
            let id = groups[0]
            if let def = footnoteDefs[id] {
                return stash("\\footnote{\(escapeLaTeX(def))}")
            }
            return stash("\\footnote{}")
        }

        // Strikethrough
        value = replaceRegex(value, pattern: #"~~~([^~]+)~~~"#) { groups in stash("\\sout{\(escapeLaTeX(groups[0]))}") }
        value = replaceRegex(value, pattern: #"~~([^~]+)~~"#) { groups in stash("\\sout{\(escapeLaTeX(groups[0]))}") }

        // Bold+italic
        value = replaceRegex(value, pattern: #"\*\*\*([^*]+)\*\*\*"#) { groups in stash("\\textbf{\\emph{\(escapeLaTeX(groups[0]))}}") }
        value = replaceRegex(value, pattern: #"___([^_]+)___"#) { groups in stash("\\textbf{\\emph{\(escapeLaTeX(groups[0]))}}") }
        value = replaceRegex(value, pattern: #"\*\*([^*]+)\*\*"#) { groups in stash("\\textbf{\(escapeLaTeX(groups[0]))}") }
        value = replaceRegex(value, pattern: #"__([^_]+)__"#) { groups in stash("\\textbf{\(escapeLaTeX(groups[0]))}") }
        value = replaceRegex(value, pattern: #"(?<![\w\*])\*([^*]+)\*(?![\w\*])"#) { groups in stash("\\emph{\(escapeLaTeX(groups[0]))}") }
        value = replaceRegex(value, pattern: #"(?<![\w])_([^_]+)_(?![\w])"#) { groups in stash("\\emph{\(escapeLaTeX(groups[0]))}") }

        value = escapeLaTeX(value)
        // Newest first: a later stash (a link around `code`) can contain an earlier token.
        for index in stride(from: placeholders.count - 1, through: 0, by: -1) {
            let token = "§§LATEX\(index)§§"
            if let replacement = placeholders[token] {
                value = value.replacingOccurrences(of: token, with: replacement)
            }
        }
        usesXcolor = xcolorUsed
        usesAmsmath = amsmathUsed
        return value
    }

    /// Plain inline conversion (no feature flags).
    private func convertInlinePlain(_ text: String) -> String {
        var usesXcolor = false
        var usesAmsmath = false
        return convertInline(text, footnoteDefs: [:], usesXcolor: &usesXcolor, usesAmsmath: &usesAmsmath)
    }

    private func replaceRegex(_ input: String, pattern: String, options: NSRegularExpression.Options = [], transform: ([String]) -> String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return input }
        let ns = input as NSString
        let matches = regex.matches(in: input, range: NSRange(location: 0, length: ns.length))
        var result = input
        for match in matches.reversed() {
            guard let fullRange = Range(match.range(at: 0), in: result) else { continue }
            var groups: [String] = []
            for i in 1..<match.numberOfRanges {
                guard let r = Range(match.range(at: i), in: result) else { continue }
                groups.append(String(result[r]))
            }
            result.replaceSubrange(fullRange, with: transform(groups))
        }
        return result
    }

    private func escapeLaTeX(_ text: String) -> String {
        var result = ""
        result.reserveCapacity(text.count * 2)
        for character in text {
            switch character {
            case "\\": result += "\\textbackslash{}"
            case "{": result += "\\{"
            case "}": result += "\\}"
            case "#": result += "\\#"
            case "$": result += "\\$"
            case "%": result += "\\%"
            case "&": result += "\\&"
            case "_": result += "\\_"
            case "^": result += "\\textasciicircum{}"
            case "~": result += "\\textasciitilde{}"
            default: result.append(character)
            }
        }
        return result
    }

    private enum ListState {
        case none
        case unordered
        case ordered
    }
}

public enum LaTeXExportError: Error, LocalizedError {
    case encodingFailed

    public var errorDescription: String? {
        switch self {
        case .encodingFailed:
            return "Failed to encode LaTeX content as UTF-8."
        }
    }
}
