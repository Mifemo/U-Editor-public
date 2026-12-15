import Foundation
import TextEngineLib

// MARK: - Formatter Service

/// Service for formatting code in various languages
///
/// This is a deliberately conservative, language-agnostic whitespace formatter, not a real code formatter
/// (it does not parse code; use swift-format, black, prettier, ... for that). What it does:
/// - normalizes line endings to `\n`, strips trailing whitespace (Markdown hard line breaks are kept),
/// - ends the file with exactly one newline,
/// - re-indents C-like languages, Swift, Python and TypeScript/JavaScript to the conventional width by
///   scaling the file's own indentation unit (a file indented with 2 spaces becomes 4, a tab becomes one level),
///   leaving irregular indentation alone,
/// - pretty-prints JSON (note: object keys are sorted because Foundation does not preserve key order),
/// - leaves YAML, XML and Go (tabs by convention) structure untouched apart from trailing whitespace.
struct FormatterService: Sendable {
    /// Indentation width from an `.editorconfig` (`indent_size`), overriding the language default (nil = default).
    var indentOverride: Int? = nil
    /// Line ending from an `.editorconfig` (`end_of_line`): "\r\n" or "\r"; nil keeps "\n".
    var lineEnding: String? = nil

    /// Builds a service configured from the `.editorconfig` files that apply to `path`.
    /// `indent_style = tab` keeps the default width; only space indentation honours `indent_size`.
    static func configured(forFile path: String) -> FormatterService {
        let settings = EditorConfig.settings(forFile: path)
        var service = FormatterService()
        if settings.indentStyle != .tab { service.indentOverride = settings.indentSize }
        switch settings.endOfLine {
        case .crlf: service.lineEnding = "\r\n"
        case .cr: service.lineEnding = "\r"
        case .lf, .none: break
        }
        return service
    }

    
    /// Format content in the specified language
    /// - Parameters:
    ///   - content: The source code to format
    ///   - language: The programming language
    ///   - check: If true, only check if formatting is needed without returning formatted content
    /// - Returns: FormatResult containing original, formatted, and metadata
    func format(content: String, language: String, check: Bool = false) async throws -> FormatResult {
        let startTime = Date()
        
        let normalizedLang = normalizeLanguage(language)
        
        // Unsupported languages are rejected by `formatContent`. (A previous guard compared the *language name*
        // with the extension table, which wrongly rejected python, javascript, typescript and rust.)
        var formatted = try formatContent(content, language: normalizedLang)
        if let lineEnding { formatted = formatted.replacingOccurrences(of: "\n", with: lineEnding) }
        let changed = formatted != content
        
        let duration = Date().timeIntervalSince(startTime)
        
        let diff: String? = changed ? generateDiff(original: content, formatted: formatted) : nil
        
        return FormatResult(
            original: content,
            formatted: formatted,
            changed: changed,
            diff: diff,
            language: normalizedLang,
            duration: duration
        )
    }
    
    /// Detect language from file extension
    /// - Parameter filename: File extension or full filename
    /// - Returns: Normalized language name or nil if unsupported
    func detectLanguage(from filename: String) -> String? {
        let ext = filename.lowercased()
        
        let languageMap: [String: String] = [
            "swift": "swift",
            "py": "python",
            "json": "json",
            "md": "markdown",
            "markdown": "markdown",
            "yaml": "yaml",
            "yml": "yaml",
            "xml": "xml",
            "ts": "typescript",
            "tsx": "typescript",
            "js": "javascript",
            "jsx": "javascript",
            "cpp": "cpp",
            "cc": "cpp",
            "cxx": "cpp",
            "c": "c",
            "h": "c",
            "hpp": "cpp",
            "go": "go",
            "rs": "rust",
        ]
        
        return languageMap[ext]
    }
    
    // MARK: - Private Methods
    
    private func normalizeLanguage(_ language: String) -> String {
        let lower = language.lowercased()
        
        let aliases: [String: String] = [
            "py": "python",
            "js": "javascript",
            "ts": "typescript",
            "cpp": "cpp",
            "yaml": "yaml",
        ]
        
        return aliases[lower] ?? lower
    }
    
    private func formatContent(_ content: String, language: String) throws -> String {
        switch language {
        case "swift":
            return try formatSwift(content)
        case "python":
            return try formatPython(content)
        case "json":
            return try formatJSON(content)
        case "markdown":
            return try formatMarkdown(content)
        case "yaml":
            return try formatYAML(content)
        case "xml":
            return try formatXML(content)
        case "typescript", "javascript":
            return try formatJavaScript(content)
        case "cpp", "c":
            return try formatC(content)
        case "go":
            return try formatGo(content)
        case "rust":
            return try formatRust(content)
        default:
            throw CLIError.unsupportedLanguage(language: language)
        }
    }
    
    private func formatSwift(_ content: String) throws -> String {
        // Basic Swift formatting: normalize indentation to 4 spaces
        return normalizeIndentation(content, indentSize: indentOverride ?? 4)
    }
    
    private func formatPython(_ content: String) throws -> String {
        // Python standard: 4-space indentation
        return normalizeIndentation(content, indentSize: indentOverride ?? 4)
    }
    
    private func formatJSON(_ content: String) throws -> String {
        guard let data = content.data(using: .utf8) else {
            throw CLIError.formatError(message: "Failed to encode JSON")
        }
        
        do {
            let json = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
            let formatted = try JSONSerialization.data(
                withJSONObject: json,
                options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            )
            
            guard var result = String(data: formatted, encoding: .utf8) else {
                throw CLIError.formatError(message: "Failed to decode formatted JSON")
            }
            
            return result.trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
        } catch {
            throw CLIError.formatError(message: "Invalid JSON: \(error.localizedDescription)")
        }
    }
    
    private func formatMarkdown(_ content: String) throws -> String {
        // Leading whitespace is syntax in Markdown (nested lists, indented code), so only trailing whitespace is
        // removed. Two or more trailing spaces are a hard line break and are kept as exactly two spaces.
        return cleanWhitespace(content, keepMarkdownLineBreaks: true)
    }
    
    private func formatYAML(_ content: String) throws -> String {
        // Indentation is syntax in YAML: only strip trailing whitespace and fix the final newline.
        return cleanWhitespace(content)
    }
    
    private func formatXML(_ content: String) throws -> String {
        // Whitespace can be significant in XML text nodes: only strip trailing whitespace.
        return cleanWhitespace(content)
    }
    
    private func formatJavaScript(_ content: String) throws -> String {
        // JavaScript/TypeScript: 2-space indentation (common convention)
        return normalizeIndentation(content, indentSize: indentOverride ?? 2)
    }
    
    private func formatC(_ content: String) throws -> String {
        // C/C++: 4-space indentation (common convention)
        return normalizeIndentation(content, indentSize: indentOverride ?? 4)
    }
    
    private func formatGo(_ content: String) throws -> String {
        // Go uses tabs for indentation (gofmt convention): keep them, only clean trailing whitespace.
        return cleanWhitespace(content)
    }
    
    private func formatRust(_ content: String) throws -> String {
        // Rust: 4-space indentation
        return normalizeIndentation(content, indentSize: indentOverride ?? 4)
    }
    
    // MARK: - Utility Methods
    
    /// Normalizes line endings, strips trailing whitespace and ensures exactly one trailing newline. Leading
    /// whitespace of every line (including the first) is preserved.
    private func cleanWhitespace(_ content: String, keepMarkdownLineBreaks: Bool = false) -> String {
        let unixText = content.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var lines = unixText.components(separatedBy: "\n").map { line -> String in
            var end = line.endIndex
            while end > line.startIndex, line[line.index(before: end)] == " " || line[line.index(before: end)] == "\t" {
                end = line.index(before: end)
            }
            let hadBreak = keepMarkdownLineBreaks && end > line.startIndex && line.distance(from: end, to: line.endIndex) >= 2
                && line[end...].allSatisfy { $0 == " " }
            let stripped = String(line[..<end])
            return hadBreak ? stripped + "  " : stripped
        }
        while let last = lines.last, last.isEmpty { lines.removeLast() }
        return lines.isEmpty ? "" : lines.joined(separator: "\n") + "\n"
    }

    /// Re-indents `content` to `indentSize` spaces per level without destroying structure.
    ///
    /// Tab-indented lines get one level per leading tab. For space-indented files the indentation unit is the
    /// greatest common divisor of all leading-space counts (2 for 2/4/6, 4 for 4/8/12); each line's indentation
    /// is scaled from that unit to `indentSize`. If the unit is 1 (irregular or alignment-style indentation) the
    /// spaces are left as they are, because scaling could change meaning (e.g. Python blocks).
    private func normalizeIndentation(_ content: String, indentSize: Int) -> String {
        let cleaned = cleanWhitespace(content)
        let lines = cleaned.components(separatedBy: "\n")

        func gcd(_ a: Int, _ b: Int) -> Int { b == 0 ? a : gcd(b, a % b) }

        var unit = 0
        for line in lines where line.first == " " {
            let spaces = line.prefix(while: { $0 == " " }).count
            if line.dropFirst(spaces).isEmpty { continue }
            unit = gcd(unit, spaces)
        }

        return lines.map { line -> String in
            guard let first = line.first, first == " " || first == "\t" else { return line }
            let leading = line.prefix(while: { $0 == " " || $0 == "\t" })
            let rest = line.dropFirst(leading.count)
            if rest.isEmpty { return "" }

            var levels = 0
            var spaces = 0
            for char in leading {
                if char == "\t" { levels += 1 } else { spaces += 1 }
            }
            if unit > 1 {
                levels += spaces / unit
                spaces = spaces % unit
            }
            return String(repeating: " ", count: levels * indentSize + spaces) + rest
        }.joined(separator: "\n")
    }
    
    private func generateDiff(original: String, formatted: String) -> String {
        let originalLines = original.components(separatedBy: .newlines)
        let formattedLines = formatted.components(separatedBy: .newlines)
        
        var diff = "--- original\n+++ formatted\n"
        
        let maxLines = max(originalLines.count, formattedLines.count)
        
        for i in 0..<maxLines {
            let origLine = i < originalLines.count ? originalLines[i] : ""
            let formattedLine = i < formattedLines.count ? formattedLines[i] : ""
            
            if origLine != formattedLine {
                if !origLine.isEmpty {
                    diff += "- \(origLine)\n"
                }
                if !formattedLine.isEmpty {
                    diff += "+ \(formattedLine)\n"
                }
            } else if !origLine.isEmpty {
                diff += "  \(origLine)\n"
            }
        }
        
        return diff
    }
}
