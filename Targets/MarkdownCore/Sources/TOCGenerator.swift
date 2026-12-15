import Foundation

/// Generates a table of contents from Markdown headings.
@available(macOS 12.0, *)
public struct TOCGenerator {
    /// Represents a heading in the document.
    public struct Heading {
        public let level: Int
        public let text: String
        public let lineNumber: Int
    }

    /// Extract all headings from markdown text.
    public static func extractHeadings(from text: String) -> [Heading] {
        var headings: [Heading] = []
        let lines = text.components(separatedBy: .newlines)

        var fence: String?
        for (index, line) in lines.enumerated() {
            // "# comment" inside a fenced code block is not a heading.
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let open = fence {
                if trimmed.hasPrefix(String(open.prefix(3))) { fence = nil }  // as the block parser closes it
                continue
            }
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                let marker = trimmed.first!
                fence = String(trimmed.prefix { $0 == marker })
                continue
            }
            // Match ATX-style headings: # Title, ## Title, etc. (closing #s are not part of the title).
            guard line.range(of: "^#{1,6}[ \\t]+\\S", options: .regularExpression) != nil else { continue }
            let level = line.prefix { $0 == "#" }.count
            var text = line.dropFirst(level).trimmingCharacters(in: .whitespaces)
            if let closing = text.range(of: "[ \\t]+#+$", options: .regularExpression) {
                text = String(text[..<closing.lowerBound])
            }
            guard !text.isEmpty else { continue }
            headings.append(Heading(level: level, text: text, lineNumber: index))
        }

        return headings
    }

    /// Generate a table of contents as markdown text.
    ///
    /// Creates a nested list with links to each heading. Uses indentation
    /// to represent heading levels.
    ///
    /// Example output:
    /// ```
    /// ## Table of Contents
    ///
    /// - [Introduction](#introduction)
    /// - [Getting Started](#getting-started)
    ///   - [Installation](#installation)
    ///   - [Configuration](#configuration)
    /// - [Usage](#usage)
    /// ```
    public static func generateTOC(from text: String, title: String = "Table of Contents") -> String {
        let headings = extractHeadings(from: text)

        guard !headings.isEmpty else {
            return ""
        }

        var toc = "## \(title)\n\n"

        for heading in headings {
            // Skip level 1 headings (usually the document title)
            if heading.level == 1 {
                continue
            }

            // Calculate indentation (level 2 = 0 spaces, level 3 = 2 spaces, etc.)
            let indent = String(repeating: " ", count: (heading.level - 2) * 2)

            // Create anchor link from heading text
            let anchor = createAnchor(from: heading.text)

            // Add list item
            toc += "\(indent)- [\(heading.text)](#\(anchor))\n"
        }

        return toc
    }

    /// The anchor the preview gives the heading (same rule as `MarkdownParser`), so TOC links work.
    private static func createAnchor(from text: String) -> String {
        headingAnchor(text)
    }

    /// GitHub-style heading anchor: lowercase; letters, digits, `-` and `_` kept; each space becomes `-`; other
    /// characters (punctuation, Markdown markers) dropped. "Größe & Maße" → "größe--maße".
    public static func headingAnchor(_ text: String) -> String {
        var anchor = ""
        for character in text.lowercased() {
            if character.isLetter || character.isNumber || character == "-" || character == "_" {
                anchor.append(character)
            } else if character.isWhitespace {
                anchor.append("-")
            }
        }
        return anchor
    }

    /// Insert a table of contents at the cursor position.
    ///
    /// If a TOC already exists (detected by "## Table of Contents"),
    /// it will be replaced. Otherwise, a new TOC is inserted.
    public static func insertOrUpdateTOC(in text: String, at cursorPosition: Int) -> (newText: String, newCursorPosition: Int) {
        let toc = generateTOC(from: text)

        guard !toc.isEmpty else {
            return (text, cursorPosition)
        }

        // Check if TOC already exists
        let tocPattern = "^##\\s+Table of Contents\\s*\\n(?:(?:[ ]*-.*\\n)*\\n?)?"
        if let range = text.range(of: tocPattern, options: .regularExpression) {
            // Replace existing TOC
            let newText = text.replacingCharacters(in: range, with: toc + "\n")
            return (newText, range.lowerBound.utf16Offset(in: text) + toc.count + 1)
        }

        // Insert new TOC at cursor position
        let nsText = text as NSString
        let insertText = "\n\(toc)\n"
        let newText = nsText.replacingCharacters(
            in: NSRange(location: cursorPosition, length: 0),
            with: insertText
        )
        let newCursorPosition = cursorPosition + insertText.count

        return (newText, newCursorPosition)
    }
}
