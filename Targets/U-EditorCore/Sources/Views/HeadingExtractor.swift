import Foundation
#if os(macOS)
import AppKit
#endif

// Heading outline for Markdown, LaTeX, HTML and RTF (ported from Xcode-Markdown's SidebarView).

struct HeadingEntry: Identifiable {
    let id = UUID()
    let level: Int      // 1–6
    let title: String
    let lineIndex: Int  // 0-based line number (raw-source line for text-editor scroll)
    /// An explicit HTML anchor (`id` attribute value) that overrides the
    /// default GH-slug anchor computed from `title`.  Used for HTML headings
    /// that carry their own `id` attribute.
    var anchor: String? = nil
}

// MARK: - Notification for scroll-to-heading

extension Notification.Name {
    /// Posted when the user clicks a heading in the sidebar.
    /// `userInfo["lineIndex"]` contains the 0-based `Int` line number to reveal.
    static let scrollToHeading = Notification.Name("MarkdownPreview.scrollToHeading")
}

// MARK: - Heading extractor

/// Parses ATX-style Markdown headings (`# Title`) from a document string.
enum HeadingExtractor {

    /// Generate a GitHub-flavoured Markdown anchor slug from a heading title.
    ///
    /// Lowercases the title, replaces whitespace with hyphens, and removes
    /// characters that are neither letters, digits, nor hyphens.
    static func anchor(for title: String) -> String {
        title
            .lowercased()
            .components(separatedBy: .whitespacesAndNewlines)
            .joined(separator: "-")
            .filter { $0.isLetter || $0.isNumber || $0 == "-" }
    }

    static func extract(from markdown: String) -> [HeadingEntry] {
        var results: [HeadingEntry] = []
        let lines = markdown.components(separatedBy: "\n")
        var openFenceCount = 0  // >0 means we're inside a fenced code block

        for (lineIndex, line) in lines.enumerated() {
            // Track fenced code blocks so we don't treat `#` inside them as headings.
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                if openFenceCount == 0 {
                    openFenceCount += 1
                } else {
                    openFenceCount -= 1
                }
                continue
            }
            guard openFenceCount == 0 else { continue }

            // ATX heading: 1–6 leading `#` chars followed by a space (or end-of-line).
            var level = 0
            for ch in line {
                if ch == "#" { level += 1 } else { break }
            }
            if level >= 1, level <= 6 {
                let afterHashes = line.dropFirst(level)
                // Must be followed by a space (standard) or end-of-line (bare `##`).
                if afterHashes.isEmpty || afterHashes.hasPrefix(" ") {
                    let rawTitle = String(afterHashes.isEmpty ? afterHashes : afterHashes.dropFirst())
                        .trimmingCharacters(in: .whitespaces)
                    if !rawTitle.isEmpty {
                        // Strip trailing `#` marks that close an ATX heading (e.g. `## Foo ##`).
                        let title = rawTitle
                            .replacingOccurrences(of: #"\s+#+\s*$"#, with: "",
                                                  options: .regularExpression)
                        results.append(HeadingEntry(level: level, title: title, lineIndex: lineIndex))
                    }
                }
                continue
            }

            // Setext heading: a non-empty text line followed by `===` (H1) or `---` (H2).
            if lineIndex + 1 < lines.count {
                let nextTrimmed = lines[lineIndex + 1].trimmingCharacters(in: .whitespaces)
                let isH1Underline = !nextTrimmed.isEmpty && nextTrimmed.allSatisfy { $0 == "=" }
                let isH2Underline = !nextTrimmed.isEmpty && nextTrimmed.allSatisfy { $0 == "-" }
                if (isH1Underline || isH2Underline) && !trimmed.isEmpty {
                    let setextLevel = isH1Underline ? 1 : 2
                    results.append(HeadingEntry(level: setextLevel, title: trimmed, lineIndex: lineIndex))
                }
            }
        }
        return results
    }

    /// Extracts headings from a LaTeX source document.
    ///
    /// Maps LaTeX sectioning commands to heading levels:
    /// `\chapter` → 1, `\section` → 2, `\subsection` → 3,
    /// `\subsubsection` → 4, `\paragraph` → 5, `\subparagraph` → 6.
    static func extractFromLaTeX(from latex: String) -> [HeadingEntry] {
        // Ordered by descending command length so longer prefixes are matched first.
        let commands: [(prefix: String, level: Int)] = [
            ("\\subsubsection", 4),
            ("\\subparagraph",  6),
            ("\\subsection",    3),
            ("\\paragraph",     5),
            ("\\chapter",       1),
            ("\\section",       2),
        ]

        var results: [HeadingEntry] = []
        let lines = latex.components(separatedBy: "\n")

        for (lineIndex, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            // Skip % comments (not preceded by \)
            let stripped = trimmed.hasPrefix("%") ? "" : trimmed

            for (prefix, level) in commands {
                guard stripped.hasPrefix(prefix) else { continue }
                // Allow optional star variant (\section*{...}) and optional short-title
                // ([short title]{full title}).  Strip both and grab the mandatory argument.
                var rest = stripped.dropFirst(prefix.count)
                // Strip star
                if rest.hasPrefix("*") { rest = rest.dropFirst() }
                // Strip optional short-title argument [...]
                if rest.hasPrefix("["), let closeBracket = rest.firstIndex(of: "]") {
                    rest = rest[rest.index(after: closeBracket)...]
                }
                guard rest.hasPrefix("{"),
                      let open = rest.firstIndex(of: "{"),
                      let close = rest.lastIndex(of: "}"),
                      open < close else { continue }
                let title = String(rest[rest.index(after: open)..<close])
                    .trimmingCharacters(in: .whitespaces)
                guard !title.isEmpty else { continue }
                results.append(HeadingEntry(level: level, title: title, lineIndex: lineIndex))
                break
            }
        }
        return results
    }

    /// Extracts headings from raw HTML source.
    ///
    /// Recognises `<h1>` through `<h6>` tags (case-insensitive) and captures:
    /// - the heading level
    /// - the plain-text title (inner HTML with tags stripped and entities decoded)
    /// - the 0-based source-line index (for editor scroll)
    /// - the `id` attribute value as an explicit anchor when present
    ///
    /// Only headings where both the opening **and** closing tag appear on the
    /// same source line are extracted; multi-line headings are skipped.
    static func extractFromHTML(from html: String) -> [HeadingEntry] {
        var results: [HeadingEntry] = []
        let lines = html.components(separatedBy: "\n")

        for (lineIndex, line) in lines.enumerated() {
            // Case-insensitive searches on the line itself: indices of `line.lowercased()` are not valid in `line`
            // when lowercasing changes the length (e.g. "İ").
            for level in 1...6 {
                let openTagPrefix = "<h\(level)"
                guard let openStart = line.range(of: openTagPrefix, options: .caseInsensitive) else { continue }
                // The character immediately after "h1" must be ">" or whitespace
                // (so "<h1>" and "<h1 id=…>" match but "<h10>" does not).
                let afterTag = line[openStart.upperBound...]
                guard let firstAfter = afterTag.first,
                      firstAfter == ">" || firstAfter.isWhitespace else { continue }
                // Find the close of the opening tag.
                guard let openEnd = line.range(of: ">",
                                               range: openStart.upperBound..<line.endIndex) else { continue }
                // Find the corresponding closing tag on the same line.
                let closeTag = "</h\(level)>"
                guard let closeRange = line.range(of: closeTag, options: .caseInsensitive,
                                                  range: openEnd.upperBound..<line.endIndex) else { continue }

                // Extract plain-text title from the inner HTML.
                let innerHtml = String(line[openEnd.upperBound..<closeRange.lowerBound])
                let title = decodeHTMLEntities(stripHTMLTags(innerHtml))
                    .trimmingCharacters(in: .whitespaces)
                guard !title.isEmpty else { continue }

                // Extract the id attribute from the opening tag's attribute string.
                let attrStr = String(line[openStart.upperBound..<openEnd.lowerBound])
                let idAttr = htmlAttribute("id", from: attrStr)

                results.append(HeadingEntry(
                    level: level,
                    title: title,
                    lineIndex: lineIndex,
                    anchor: idAttr.isEmpty ? nil : idAttr
                ))
                break
            }
        }
        return results
    }

    /// Extracts headings from raw RTF source using AppKit's RTF parser.
    ///
    /// The RTF bytes (stored as an ISO Latin-1 string) are decoded back to
    /// `Data` and parsed into an `NSAttributedString`.  The attributed string
    /// is then walked paragraph by paragraph; paragraphs whose dominant font
    /// size exceeds a threshold are treated as headings.
    ///
    /// - Note: The `lineIndex` stored in each `HeadingEntry` is the 0-based
    ///   paragraph index within the rendered attributed string, which is an
    ///   approximation for the raw-text editor.  The visual RTF editor does
    ///   not use `lineIndex` for scrolling.
    static func extractFromRTF(from rtf: String) -> [HeadingEntry] {
        guard let data = rtf.data(using: .isoLatin1) ?? rtf.data(using: .utf8) else { return [] }
        let opts: [NSAttributedString.DocumentReadingOptionKey: Any] = [
            .documentType: NSAttributedString.DocumentType.rtf
        ]
        guard let attrStr = try? NSAttributedString(data: data, options: opts, documentAttributes: nil),
              attrStr.length > 0 else { return [] }

        var results: [HeadingEntry] = []
        let nsStr = attrStr.string as NSString
        var charIndex = 0
        var paraIndex = 0

        while charIndex < attrStr.length {
            let paraRange = nsStr.paragraphRange(for: NSRange(location: charIndex, length: 0))
            let paraText = nsStr.substring(with: paraRange)
                .trimmingCharacters(in: .whitespacesAndNewlines)

            if !paraText.isEmpty {
                // Find the maximum font size used anywhere in this paragraph.
                var maxFontSize: CGFloat = 0
                attrStr.enumerateAttribute(.font, in: paraRange, options: []) { value, _, _ in
                    if let font = value as? NSFont {
                        maxFontSize = max(maxFontSize, font.pointSize)
                    }
                }
                if let level = rtfHeadingLevel(for: maxFontSize) {
                    results.append(HeadingEntry(level: level, title: paraText, lineIndex: paraIndex))
                }
            }

            // Advance past this paragraph; guard against infinite loops.
            if paraRange.upperBound <= charIndex { break }
            charIndex = paraRange.upperBound
            paraIndex += 1
        }
        return results
    }

    // MARK: - Private helpers

    /// Pre-compiled regex substitution pairs for `plainTitle(from:)`.
    ///
    /// Each tuple holds a compiled `NSRegularExpression` and the replacement
    /// template string.  Compiled once at class-load time and reused on every
    /// call, avoiding repeated `NSRegularExpression` instantiation.
    private static let inlineMarkdownPatterns: [(regex: NSRegularExpression, template: String)] = {
        let definitions: [(String, String)] = [
            // Links: [text](url) → text, [text][ref] → text
            (#"\[([^\]]*)\]\([^)]*\)"#, "$1"),
            (#"\[([^\]]*)\]\[[^\]]*\]"#, "$1"),
            // Inline code: ``code`` and `code`
            (#"``([^`]*)``"#, "$1"),
            (#"`([^`]*)`"#, "$1"),
            // Bold+italic: ***…*** and ___…___
            (#"\*\*\*([^*]*)\*\*\*"#, "$1"),
            (#"___([^_]*)___"#, "$1"),
            // Bold: **…** and __…__
            (#"\*\*([^*]*)\*\*"#, "$1"),
            (#"__([^_]*)__"#, "$1"),
            // Italic: *…* and _…_
            (#"\*([^*]*)\*"#, "$1"),
            (#"_([^_]*)_"#, "$1"),
            // Strikethrough: ~~…~~
            (#"~~([^~]*)~~"#, "$1"),
        ]
        return definitions.compactMap { pattern, template in
            guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
            return (regex, template)
        }
    }()

    /// Strips the most common inline Markdown delimiters from a heading title
    /// so that the sidebar displays clean plain text instead of raw syntax.
    ///
    /// Removes: `**bold**`, `*italic*`, `__bold__`, `_italic_`, `` `code` ``,
    /// `~~strikethrough~~`, `[link](url)` → `link`.
    static func plainTitle(from raw: String) -> String {
        var s = raw as NSString
        for (regex, template) in inlineMarkdownPatterns {
            let range = NSRange(location: 0, length: s.length)
            s = regex.stringByReplacingMatches(in: s as String, range: range, withTemplate: template) as NSString
        }
        return (s as String).trimmingCharacters(in: .whitespaces)
    }

    /// Maps a font size to a heading level using typical word-processor sizes.
    private static func rtfHeadingLevel(for fontSize: CGFloat) -> Int? {
        switch fontSize {
        case let s where s >= 24: return 1
        case let s where s >= 20: return 2
        case let s where s >= 16: return 3
        case let s where s >= 14: return 4
        default: return nil
        }
    }

    /// Extracts the value of an HTML attribute (e.g. `id`) from the raw
    /// attribute string that sits between a tag name and its closing `>`.
    private static func htmlAttribute(_ name: String, from attrString: String) -> String {
        let lower = attrString.lowercased()
        guard let attrRange = lower.range(of: "\(name)=") else { return "" }
        let offset = lower.distance(from: lower.startIndex, to: attrRange.upperBound)
        var rest = attrString[attrString.index(attrString.startIndex, offsetBy: offset)...]
        guard let quote = rest.first, quote == "\"" || quote == "'" else {
            // Unquoted attribute value.
            var value = ""
            while let ch = rest.first, !ch.isWhitespace && ch != ">" {
                value.append(ch)
                rest = rest.dropFirst()
            }
            return value
        }
        rest = rest.dropFirst()
        var value = ""
        while let ch = rest.first, ch != quote {
            value.append(ch)
            rest = rest.dropFirst()
        }
        return value
    }

    /// Removes all HTML tags from an HTML fragment, leaving only text nodes.
    private static func stripHTMLTags(_ html: String) -> String {
        var result = ""
        var inTag = false
        for ch in html {
            if ch == "<" { inTag = true }
            else if ch == ">" { inTag = false }
            else if !inTag { result.append(ch) }
        }
        return result
    }

    /// Decodes the most common named and numeric HTML entities.
    private static func decodeHTMLEntities(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&amp;",  with: "&")
            .replacingOccurrences(of: "&lt;",   with: "<")
            .replacingOccurrences(of: "&gt;",   with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;",  with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&nbsp;", with: " ")
    }
}

extension HeadingExtractor {
    /// Headings of a document by language id (empty for code).
    static func headings(in text: String, languageId: String?) -> [HeadingEntry] {
        switch languageId?.lowercased() ?? "" {
        case "markdown", "md", "mdown", "mkd":
            return extract(from: text)
        case "latex", "tex":
            return extractFromLaTeX(from: text)
        case "html", "htm":
            return extractFromHTML(from: text)
        case "rtf":
            return extractFromRTF(from: text)
        default:
            return []
        }
    }
}
