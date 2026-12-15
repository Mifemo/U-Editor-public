import Foundation
import FormatKit

// MARK: - Document Service

/// Document conversion and parsing used by `export` and `parse`.
///
/// Conversions are deliberately lightweight, line/regex based transformations (headings, bold/italic,
/// list items); they are *not* full Markdown/LaTeX/HTML parsers. Supported matrix (source -> target):
///
/// | Source | Targets |
/// |---|---|
/// | markdown | html, latex, rtf, txt, markdown |
/// | latex | html, txt, markdown, latex |
/// | html | markdown, txt, latex, html |
/// | rtf | txt, rtf |
/// | txt | txt, markdown |
///
/// PDF is always rejected with an error (an external tool such as `pdflatex` is required).
///
/// Output safety: text is escaped for the target format (HTML entities, LaTeX special characters), and
/// inline Markdown (`**bold**`, `*italic*`, `` `code` ``, `[text](url)`) is converted for HTML.
///
/// Known limitations:
/// - Markdown handling is line based: no nested lists, tables, block quotes or fenced code blocks.
/// - LaTeX/HTML/RTF sources are converted with regular expressions, not parsed.
/// - Files larger than `CLIConstants.MAX_FILE_SIZE_BYTES` are rejected.
struct DocumentService: Sendable {
    
    // MARK: - Export Methods
    
    /// Converts one file to `toFormat`, writing to `outputPath` or, if nil, to stdout.
    ///
    /// - Throws: `CLIError.fileNotFound`, `.invalidFormat` (unknown target), `.exportError`
    ///   (unsupported source or target combination, PDF).
    /// - Note: the file is read twice (raw bytes for the size, then as UTF-8); a non-UTF-8 file throws a
    ///   Cocoa error rather than a `CLIError`, and an unknown extension yields source format "unknown",
    ///   which fails with "Unsupported source format".
    /// - Note: printing to stdout happens inside the service, which makes it hard to unit test.
    func export(inputPath: String, outputPath: String?, toFormat: String) async throws -> ExportResult {
        let startTime = Date()
        
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: inputPath) else {
            throw CLIError.fileNotFound(path: inputPath)
        }
        
        let inputData = try readCheckedData(at: inputPath)
        guard let content = String(data: inputData, encoding: .utf8) else {
            throw CLIError.exportError(message: "\(inputPath) is not valid UTF-8 text")
        }
        let inputFormat = detectFormat(from: inputPath) ?? "unknown"
        
        // FormatKit writers (docx, odt, epub, xlsx, ods, csv, tsv, same-format rewrites) need a file destination.
        let sourceExtension = URL(fileURLWithPath: inputPath).pathExtension
        if let outputPath = outputPath,
           URL(fileURLWithPath: outputPath).pathExtension.lowercased() == toFormat.lowercased(),
           FormatExport.canWrite(targetExtension: toFormat, sourceExtension: sourceExtension) {
            do {
                try FormatExport.write(text: content, sourceExtension: sourceExtension,
                                       to: URL(fileURLWithPath: outputPath))
            } catch let error as FormatError {
                throw CLIError.exportError(message: error.description)
            }
            let written = (try? FileManager.default.attributesOfItem(atPath: outputPath)[.size] as? Int) ?? 0
            return ExportResult(inputPath: inputPath, outputPath: outputPath, inputFormat: inputFormat,
                                outputFormat: toFormat, bytesRead: inputData.count, bytesWritten: written,
                                duration: Date().timeIntervalSince(startTime))
        }
        
        guard isValidExportFormat(toFormat) else {
            throw CLIError.invalidFormat(format: toFormat)
        }
        
        let converted = try convertContent(content, from: inputFormat, to: toFormat)
        
        var bytesWritten = 0
        if let outputPath = outputPath {
            try converted.write(toFile: outputPath, atomically: true, encoding: .utf8)
            bytesWritten = converted.data(using: .utf8)?.count ?? 0
        } else {
            print(converted)
            bytesWritten = converted.data(using: .utf8)?.count ?? 0
        }
        
        let duration = Date().timeIntervalSince(startTime)
        
        return ExportResult(
            inputPath: inputPath,
            outputPath: outputPath,
            inputFormat: inputFormat,
            outputFormat: toFormat,
            bytesRead: inputData.count,
            bytesWritten: bytesWritten,
            duration: duration
        )
    }
    
    /// Maps a file extension (md, tex, html, rtf, txt, pdf, ...) to an internal format name, or nil if unknown.
    func detectFormat(from filename: String) -> String? {
        let url = URL(fileURLWithPath: filename)
        let ext = url.pathExtension.lowercased()
        
        let formatMap: [String: String] = [
            "md": "markdown",
            "markdown": "markdown",
            "tex": "latex",
            "latex": "latex",
            "html": "html",
            "htm": "html",
            "rtf": "rtf",
            "txt": "txt",
            "text": "txt",
            "pdf": "pdf",
        ]
        
        return formatMap[ext]
    }
    
    // MARK: - Parse Methods
    
    /// Parses a file into a simple `DocumentAST` plus statistics (lines, words, headings, ...).
    /// - Parameter outputFormat: one of `tree`, `json`, `debug`. Validated here but rendering is done by the caller.
    func parse(file: String, outputFormat: String = "tree") async throws -> ParseResult {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: file) else {
            throw CLIError.fileNotFound(path: file)
        }
        
        guard let content = String(data: try readCheckedData(at: file), encoding: .utf8) else {
            throw CLIError.parseError(message: "\(file) is not valid UTF-8 text")
        }
        let format = detectFormat(from: file) ?? "unknown"
        
        guard isValidParseFormat(outputFormat) else {
            throw CLIError.invalidFormat(format: outputFormat)
        }
        
        let ast = parseContent(content, format: format)
        let stats = computeStatistics(for: content, ast: ast)
        
        return ParseResult(
            filePath: file,
            format: format,
            ast: ast,
            stats: stats
        )
    }
    
    // MARK: - Private Methods

    /// Reads a file, rejecting anything larger than `CLIConstants.MAX_FILE_SIZE_BYTES` before loading it.
    private func readCheckedData(at path: String) throws -> Data {
        let attributes = try FileManager.default.attributesOfItem(atPath: path)
        if let size = attributes[.size] as? NSNumber, size.intValue > CLIConstants.MAX_FILE_SIZE_BYTES {
            throw CLIError.invalidArgument(
                message: "\(path) is \(size.intValue / (1024 * 1024)) MB; the limit is \(CLIConstants.MAX_FILE_SIZE_BYTES / (1024 * 1024)) MB"
            )
        }
        return try Data(contentsOf: URL(fileURLWithPath: path))
    }

    /// Escapes text for inclusion in HTML.
    private func escapeHTML(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    /// Escapes LaTeX special characters so user text cannot inject commands.
    private func escapeLaTeX(_ text: String) -> String {
        var out = ""
        for ch in text {
            switch ch {
            case "\\": out += "\\textbackslash{}"
            case "{": out += "\\{"
            case "}": out += "\\}"
            case "$": out += "\\$"
            case "&": out += "\\&"
            case "%": out += "\\%"
            case "#": out += "\\#"
            case "_": out += "\\_"
            case "^": out += "\\textasciicircum{}"
            case "~": out += "\\textasciitilde{}"
            default: out.append(ch)
            }
        }
        return out
    }

    /// Escapes text for an RTF group (backslash and braces; non-ASCII as \uN? escapes).
    private func escapeRTF(_ text: String) -> String {
        var out = ""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\\": out += "\\\\"
            case "{": out += "\\{"
            case "}": out += "\\}"
            default:
                if scalar.value < 128 {
                    out.unicodeScalars.append(scalar)
                } else {
                    for unit in String(scalar).utf16 { out += "\\u\(Int16(bitPattern: unit))?" }
                }
            }
        }
        return out
    }

    /// Converts inline Markdown to HTML on already-escaped text.
    private func inlineMarkdownToHTML(_ escaped: String) -> String {
        escaped
            .replacingOccurrences(of: "`([^`]+)`", with: "<code>$1</code>", options: .regularExpression)
            .replacingOccurrences(of: "\\*\\*([^*]+)\\*\\*", with: "<strong>$1</strong>", options: .regularExpression)
            .replacingOccurrences(of: "(?<![*\\w])\\*([^*]+)\\*(?!\\w)", with: "<em>$1</em>", options: .regularExpression)
            .replacingOccurrences(of: "\\[([^\\]]+)\\]\\((https?://[^)\\s]+)\\)", with: "<a href=\"$2\">$1</a>", options: .regularExpression)
    }
    
    private func isValidExportFormat(_ format: String) -> Bool {
        let validFormats = ["html", "pdf", "latex", "markdown", "rtf", "txt", "md"]
        return validFormats.contains(format.lowercased())
    }
    
    private func isValidParseFormat(_ format: String) -> Bool {
        let validFormats = ["tree", "json", "debug"]
        return validFormats.contains(format.lowercased())
    }
    
    private func convertContent(_ content: String, from: String, to: String) throws -> String {
        let fromLower = from.lowercased()
        let toLower = to.lowercased()
        
        switch fromLower {
        case "markdown", "md":
            return try convertMarkdownTo(toLower, content)
        case "latex", "tex":
            return try convertLatexTo(toLower, content)
        case "html", "htm":
            return try convertHtmlTo(toLower, content)
        case "rtf":
            return try convertRtfTo(toLower, content)
        case "txt", "text":
            return try convertTxtTo(toLower, content)
        default:
            throw CLIError.exportError(message: "Unsupported source format: \(from)")
        }
    }
    
    private func convertMarkdownTo(_ target: String, _ content: String) throws -> String {
        switch target {
        case "html", "htm":
            return markdownToHtml(content)
        case "latex", "tex":
            return markdownToLatex(content)
        case "rtf":
            return markdownToRtf(content)
        case "txt", "text":
            return markdownToTxt(content)
        case "pdf":
            throw CLIError.exportError(message: "PDF export requires external tools. Use latex as intermediate format.")
        case "markdown", "md":
            return content
        default:
            throw CLIError.invalidFormat(format: target)
        }
    }
    
    private func convertLatexTo(_ target: String, _ content: String) throws -> String {
        switch target {
        case "html", "htm":
            return latexToHtml(content)
        case "txt", "text":
            return latexToTxt(content)
        case "pdf":
            throw CLIError.exportError(message: "PDF export requires external tools (pdflatex).")
        case "latex", "tex":
            return content
        case "markdown", "md":
            return latexToMarkdown(content)
        default:
            throw CLIError.invalidFormat(format: target)
        }
    }
    
    private func convertHtmlTo(_ target: String, _ content: String) throws -> String {
        switch target {
        case "markdown", "md":
            return htmlToMarkdown(content)
        case "txt", "text":
            return htmlToTxt(content)
        case "latex", "tex":
            return htmlToLatex(content)
        case "html", "htm":
            return content
        case "pdf":
            throw CLIError.exportError(message: "PDF export from HTML requires external tools.")
        default:
            throw CLIError.invalidFormat(format: target)
        }
    }
    
    private func convertRtfTo(_ target: String, _ content: String) throws -> String {
        switch target {
        case "txt", "text":
            return rtfToTxt(content)
        case "rtf":
            return content
        default:
            throw CLIError.exportError(message: "RTF conversion to \(target) is not supported.")
        }
    }
    
    private func convertTxtTo(_ target: String, _ content: String) throws -> String {
        switch target {
        case "txt", "text":
            return content
        case "markdown", "md":
            return content
        default:
            throw CLIError.exportError(message: "TXT conversion to \(target) is not supported.")
        }
    }
    
    private func markdownToHtml(_ content: String) -> String {
        var html = "<html><body>\n"
        var inList = false

        func closeList() {
            if inList { html += "</ul>\n"; inList = false }
        }

        for line in content.components(separatedBy: .newlines) {
            if line.hasPrefix("- ") || line.hasPrefix("* ") {
                if !inList { html += "<ul>\n"; inList = true }
                html += "<li>\(inlineMarkdownToHTML(escapeHTML(String(line.dropFirst(2)))))</li>\n"
                continue
            }
            closeList()
            if line.hasPrefix("### ") {
                html += "<h3>\(inlineMarkdownToHTML(escapeHTML(String(line.dropFirst(4)))))</h3>\n"
            } else if line.hasPrefix("## ") {
                html += "<h2>\(inlineMarkdownToHTML(escapeHTML(String(line.dropFirst(3)))))</h2>\n"
            } else if line.hasPrefix("# ") {
                html += "<h1>\(inlineMarkdownToHTML(escapeHTML(String(line.dropFirst(2)))))</h1>\n"
            } else if !line.isEmpty {
                html += "<p>\(inlineMarkdownToHTML(escapeHTML(line)))</p>\n"
            } else {
                html += "\n"
            }
        }
        closeList()

        html += "</body></html>\n"
        return html
    }
    
    private func markdownToLatex(_ content: String) -> String {
        var latex = LaTeXHeader.document + "\\begin{document}\n"
        let lines = content.components(separatedBy: .newlines)
        
        for line in lines {
            if line.hasPrefix("# ") {
                latex += "\\section{\(escapeLaTeX(String(line.dropFirst(2))))}\n"
            } else if line.hasPrefix("## ") {
                latex += "\\subsection{\(escapeLaTeX(String(line.dropFirst(3))))}\n"
            } else if line.hasPrefix("### ") {
                latex += "\\subsubsection{\(escapeLaTeX(String(line.dropFirst(4))))}\n"
            } else if !line.isEmpty {
                latex += "\(escapeLaTeX(line))\n\n"
            }
        }
        
        latex += "\\end{document}\n"
        return latex
    }
    
    private func markdownToRtf(_ content: String) -> String {
        var rtf = "{\\rtf1\\ansi\\ansicpg1252\\cocoartf2100\n"
        rtf += "{\\fonttbl\\f0\\fswiss Helvetica;}\n"
        rtf += "{\\colortbl;\\red255\\green255\\blue255;}\n"
        rtf += "\\margl1440\\margr1440\\margtsxn0\\margtbxn0\\vieww11900\\viewh8605\\viewkind0\n"
        rtf += "\\pard\\tx720\\tx1440\\pardirnatural\\partightenfactor100\n\n"
        
        let lines = content.components(separatedBy: .newlines)
        for line in lines {
            if !line.isEmpty {
                rtf += "{\\f0 \(escapeRTF(line))}\\par\n"
            }
        }
        
        rtf += "}"
        return rtf
    }
    
    private func markdownToTxt(_ content: String) -> String {
        let lines = content.components(separatedBy: .newlines)
        return lines.map { line in
            if line.hasPrefix("# ") || line.hasPrefix("## ") || line.hasPrefix("### ") {
                return line.replacingOccurrences(of: "^#+\\s*", with: "", options: .regularExpression)
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
                return "• \(line.dropFirst(2))"
            }
            return line
        }.joined(separator: "\n")
    }
    
    private func latexToHtml(_ content: String) -> String {
        var html = "<html><body>\n"
        
        let processed = content
            .replacingOccurrences(of: "\\section{([^}]*)}", with: "<h1>$1</h1>", options: .regularExpression)
            .replacingOccurrences(of: "\\subsection{([^}]*)}", with: "<h2>$1</h2>", options: .regularExpression)
            .replacingOccurrences(of: "\\subsubsection{([^}]*)}", with: "<h3>$1</h3>", options: .regularExpression)
            .replacingOccurrences(of: "\\textbf{([^}]*)}", with: "<strong>$1</strong>", options: .regularExpression)
            .replacingOccurrences(of: "\\textit{([^}]*)}", with: "<em>$1</em>", options: .regularExpression)
        
        html += processed
        html += "</body></html>\n"
        return html
    }
    
    private func latexToTxt(_ content: String) -> String {
        return content
            .replacingOccurrences(of: "\\section{", with: "")
            .replacingOccurrences(of: "\\subsection{", with: "")
            .replacingOccurrences(of: "\\subsubsection{", with: "")
            .replacingOccurrences(of: "\\textbf{", with: "")
            .replacingOccurrences(of: "\\textit{", with: "")
            .replacingOccurrences(of: "}", with: "")
            .replacingOccurrences(of: "\\documentclass{article}", with: "")
            .replacingOccurrences(of: "\\begin{document}", with: "")
            .replacingOccurrences(of: "\\end{document}", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
    
    private func latexToMarkdown(_ content: String) -> String {
        return content
            .replacingOccurrences(of: "\\section{([^}]*)}", with: "# $1", options: .regularExpression)
            .replacingOccurrences(of: "\\subsection{([^}]*)}", with: "## $1", options: .regularExpression)
            .replacingOccurrences(of: "\\subsubsection{([^}]*)}", with: "### $1", options: .regularExpression)
            .replacingOccurrences(of: "\\textbf{([^}]*)}", with: "**$1**", options: .regularExpression)
            .replacingOccurrences(of: "\\textit{([^}]*)}", with: "_$1_", options: .regularExpression)
            .replacingOccurrences(of: "\\documentclass{article}", with: "")
            .replacingOccurrences(of: "\\begin{document}", with: "")
            .replacingOccurrences(of: "\\end{document}", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
    
    private func htmlToMarkdown(_ content: String) -> String {
        return content
            .replacingOccurrences(of: "<h1>([^<]*)</h1>", with: "# $1", options: .regularExpression)
            .replacingOccurrences(of: "<h2>([^<]*)</h2>", with: "## $1", options: .regularExpression)
            .replacingOccurrences(of: "<h3>([^<]*)</h3>", with: "### $1", options: .regularExpression)
            .replacingOccurrences(of: "<strong>([^<]*)</strong>", with: "**$1**", options: .regularExpression)
            .replacingOccurrences(of: "<em>([^<]*)</em>", with: "_$1_", options: .regularExpression)
            .replacingOccurrences(of: "<li>([^<]*)</li>", with: "- $1", options: .regularExpression)
            .replacingOccurrences(of: "<p>([^<]*)</p>", with: "$1\n", options: .regularExpression)
            .replacingOccurrences(of: "<[^>]*>", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
    
    private func htmlToTxt(_ content: String) -> String {
        return content
            .replacingOccurrences(of: "<[^>]*>", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
    
    private func htmlToLatex(_ content: String) -> String {
        var latex = LaTeXHeader.document + "\\begin{document}\n"
        
        latex += content
            .replacingOccurrences(of: "<h1>([^<]*)</h1>", with: "\\section{$1}", options: .regularExpression)
            .replacingOccurrences(of: "<h2>([^<]*)</h2>", with: "\\subsection{$1}", options: .regularExpression)
            .replacingOccurrences(of: "<h3>([^<]*)</h3>", with: "\\subsubsection{$1}", options: .regularExpression)
            .replacingOccurrences(of: "<strong>([^<]*)</strong>", with: "\\textbf{$1}", options: .regularExpression)
            .replacingOccurrences(of: "<em>([^<]*)</em>", with: "\\textit{$1}", options: .regularExpression)
            .replacingOccurrences(of: "<li>([^<]*)</li>", with: "\\item $1", options: .regularExpression)
            .replacingOccurrences(of: "<p>([^<]*)</p>", with: "$1\n\n", options: .regularExpression)
            .replacingOccurrences(of: "<[^>]*>", with: "", options: .regularExpression)
        
        latex += "\n\\end{document}\n"
        return latex
    }
    
    private func rtfToTxt(_ content: String) -> String {
        return content
            .replacingOccurrences(of: "{\\[^}]*}", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\\\\[a-z]*", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
    
    private func parseContent(_ content: String, format: String) -> DocumentAST {
        let formatLower = format.lowercased()
        
        let root: ASTNode
        switch formatLower {
        case "markdown", "md":
            root = parseMarkdown(content)
        case "latex", "tex":
            root = parseLatex(content)
        case "html", "htm":
            root = parseHtml(content)
        default:
            root = parseAsPlainText(content)
        }
        
        return DocumentAST(type: format, root: root)
    }
    
    private func parseMarkdown(_ content: String) -> ASTNode {
        var children: [ASTNode] = []
        let lines = content.components(separatedBy: .newlines)
        
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            
            if trimmed.hasPrefix("# ") {
                let text = String(trimmed.dropFirst(2))
                children.append(ASTNode(kind: "heading", content: text, children: nil, metadata: ["level": "1"]))
            } else if trimmed.hasPrefix("## ") {
                let text = String(trimmed.dropFirst(3))
                children.append(ASTNode(kind: "heading", content: text, children: nil, metadata: ["level": "2"]))
            } else if trimmed.hasPrefix("### ") {
                let text = String(trimmed.dropFirst(4))
                children.append(ASTNode(kind: "heading", content: text, children: nil, metadata: ["level": "3"]))
            } else if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                let text = String(trimmed.dropFirst(2))
                children.append(ASTNode(kind: "list_item", content: text, children: nil, metadata: nil))
            } else if trimmed.hasPrefix("`") {
                children.append(ASTNode(kind: "code", content: trimmed, children: nil, metadata: nil))
            } else if !trimmed.isEmpty {
                children.append(ASTNode(kind: "paragraph", content: trimmed, children: nil, metadata: nil))
            }
        }
        
        return ASTNode(kind: "document", content: nil, children: children, metadata: nil)
    }
    
    private func parseLatex(_ content: String) -> ASTNode {
        var children: [ASTNode] = []
        let lines = content.components(separatedBy: .newlines)
        
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            
            if trimmed.hasPrefix("\\section{") {
                if let text = extractLatexContent(from: trimmed, command: "section") {
                    children.append(ASTNode(kind: "heading", content: text, children: nil, metadata: ["level": "1"]))
                }
            } else if trimmed.hasPrefix("\\subsection{") {
                if let text = extractLatexContent(from: trimmed, command: "subsection") {
                    children.append(ASTNode(kind: "heading", content: text, children: nil, metadata: ["level": "2"]))
                }
            } else if trimmed.hasPrefix("\\subsubsection{") {
                if let text = extractLatexContent(from: trimmed, command: "subsubsection") {
                    children.append(ASTNode(kind: "heading", content: text, children: nil, metadata: ["level": "3"]))
                }
            } else if !trimmed.isEmpty && !trimmed.hasPrefix("\\") {
                children.append(ASTNode(kind: "paragraph", content: trimmed, children: nil, metadata: nil))
            }
        }
        
        return ASTNode(kind: "document", content: nil, children: children, metadata: nil)
    }
    
    private func parseHtml(_ content: String) -> ASTNode {
        var children: [ASTNode] = []
        let lines = content.components(separatedBy: .newlines)
        
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            
            if trimmed.contains("<h1>") {
                if let text = extractHtmlContent(from: trimmed, tag: "h1") {
                    children.append(ASTNode(kind: "heading", content: text, children: nil, metadata: ["level": "1"]))
                }
            } else if trimmed.contains("<h2>") {
                if let text = extractHtmlContent(from: trimmed, tag: "h2") {
                    children.append(ASTNode(kind: "heading", content: text, children: nil, metadata: ["level": "2"]))
                }
            } else if trimmed.contains("<p>") {
                if let text = extractHtmlContent(from: trimmed, tag: "p") {
                    children.append(ASTNode(kind: "paragraph", content: text, children: nil, metadata: nil))
                }
            }
        }
        
        return ASTNode(kind: "document", content: nil, children: children, metadata: nil)
    }
    
    private func parseAsPlainText(_ content: String) -> ASTNode {
        let children = content.components(separatedBy: .newlines)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            .map { line in
                ASTNode(kind: "line", content: line, children: nil, metadata: nil)
            }
        
        return ASTNode(kind: "document", content: nil, children: children, metadata: nil)
    }
    
    private func extractLatexContent(from line: String, command: String) -> String? {
        let pattern = "\\\\\(command){([^}]*)}"
        if let regex = try? NSRegularExpression(pattern: pattern) {
            let range = NSRange(line.startIndex..<line.endIndex, in: line)
            if let match = regex.firstMatch(in: line, range: range) {
                if let range = Range(match.range(at: 1), in: line) {
                    return String(line[range])
                }
            }
        }
        return nil
    }
    
    private func extractHtmlContent(from line: String, tag: String) -> String? {
        let pattern = "<\(tag)>([^<]*)</\(tag)>"
        if let regex = try? NSRegularExpression(pattern: pattern) {
            let range = NSRange(line.startIndex..<line.endIndex, in: line)
            if let match = regex.firstMatch(in: line, range: range) {
                if let range = Range(match.range(at: 1), in: line) {
                    return String(line[range])
                }
            }
        }
        return nil
    }
    
    private func computeStatistics(for content: String, ast: DocumentAST) -> ParseStatistics {
        let lines = content.components(separatedBy: .newlines)
        let words = content.components(separatedBy: .whitespaces).filter { !$0.isEmpty }
        let chars = content.count
        
        var headingCount = 0
        var codeBlockCount = 0
        var linkCount = 0
        
        func countNodes(_ node: ASTNode) {
            if node.kind == "heading" {
                headingCount += 1
            } else if node.kind == "code" {
                codeBlockCount += 1
            } else if node.kind == "link" {
                linkCount += 1
            }
            if let children = node.children {
                for child in children {
                    countNodes(child)
                }
            }
        }
        
        countNodes(ast.root)
        
        return ParseStatistics(
            lines: lines.count,
            words: words.count,
            characters: chars,
            headings: headingCount,
            codeBlocks: codeBlockCount,
            links: linkCount
        )
    }
}

// MARK: - LaTeX Unicode Support

/// Unicode-safe LaTeX preamble (mirrors `LaTeXUnicode` in U-EditorCore).
/// Output targets lualatex/xelatex; pdfLaTeX falls back to inputenc.
enum LaTeXHeader {
    static let document = """
    % !TEX program = lualatex
    \\documentclass{article}
    \\usepackage{iftex}
    \\ifPDFTeX
      \\usepackage[utf8]{inputenc}
      \\usepackage[T1]{fontenc}
    \\else
      \\usepackage{fontspec}
      \\ifLuaTeX
        \\directlua{
          luaotfload.add_fallback("uefallback", {
            "Apple Color Emoji:mode=harf;",
            "Noto Color Emoji:mode=harf;",
            "Apple Symbols:mode=harf;",
            "Noto Sans Symbols 2:mode=harf;",
            "Hiragino Sans:mode=harf;",
            "Noto Sans CJK JP:mode=harf;",
          })
        }
        \\defaultfontfeatures{RawFeature={fallback=uefallback}}
      \\fi
    \\fi

    """

    static func escape(_ text: String) -> String {
        var out = ""
        for ch in text {
            switch ch {
            case "\\": out += "\\textbackslash{}"
            case "{": out += "\\{"
            case "}": out += "\\}"
            case "$": out += "\\$"
            case "&": out += "\\&"
            case "#": out += "\\#"
            case "%": out += "\\%"
            case "_": out += "\\_"
            case "^": out += "\\textasciicircum{}"
            case "~": out += "\\textasciitilde{}"
            default: out.append(ch)
            }
        }
        return out
    }
}
