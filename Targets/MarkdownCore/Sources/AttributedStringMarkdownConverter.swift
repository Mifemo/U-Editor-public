#if canImport(AppKit)
import AppKit
import Foundation

/// Bidirectional converter between `NSAttributedString` and Markdown.
///
/// Converts NSAttributedString to Markdown (used by RTFParser and DocxParser)
/// and Markdown to NSAttributedString (used by VisualEditorView).
public struct AttributedStringMarkdownConverter {

    public init() {}

    // MARK: - NSAttributedString → Markdown

    public func convert(_ attributed: NSAttributedString) -> String {
        let fullString = attributed.string
        let nsString = fullString as NSString
        let length = nsString.length
        guard length > 0 else { return "" }

        var output = ""
        var runStart = 0

        while runStart < length {
            var runRange = NSRange(location: runStart, length: 0)
            let attrs = attributed.attributes(at: runStart,
                                              longestEffectiveRange: &runRange,
                                              in: NSRange(location: 0, length: length))

            let runText = nsString.substring(with: runRange)
            let isBold = isBoldFont(attrs)
            let isItalic = isItalicFont(attrs)
            let isMono = isMonospaceFont(attrs)
            let href = linkHref(attrs)

            // Paragraph separators / newlines pass through unchanged.
            if runText == "\n" || runText == "\u{2029}" || runText == "\r\n" || runText == "\r" {
                output += "\n"
                runStart = runRange.upperBound
                continue
            }

            // Split on paragraph-separator characters so they still produce newlines.
            let parts = runText.components(separatedBy: CharacterSet(charactersIn: "\n\r\u{2029}"))
            var first = true
            for part in parts {
                if !first { output += "\n" }
                first = false
                guard !part.isEmpty else { continue }

                var formatted = part
                if let href = href {
                    formatted = "[\(formatted)](\(href))"
                } else if isMono {
                    formatted = "`\(formatted)`"
                } else if isBold && isItalic {
                    formatted = "***\(formatted)***"
                } else if isBold {
                    formatted = "**\(formatted)**"
                } else if isItalic {
                    formatted = "*\(formatted)*"
                }
                output += formatted
            }

            runStart = runRange.upperBound
        }

        return postProcess(output)
    }

    // MARK: - Font Trait Helpers

    private func isBoldFont(_ attrs: [NSAttributedString.Key: Any]) -> Bool {
        guard let font = attrs[.font] as? NSFont else { return false }
        return font.fontDescriptor.symbolicTraits.contains(.bold)
    }

    private func isItalicFont(_ attrs: [NSAttributedString.Key: Any]) -> Bool {
        guard let font = attrs[.font] as? NSFont else { return false }
        return font.fontDescriptor.symbolicTraits.contains(.italic)
    }

    private func isMonospaceFont(_ attrs: [NSAttributedString.Key: Any]) -> Bool {
        guard let font = attrs[.font] as? NSFont else { return false }
        return font.fontDescriptor.symbolicTraits.contains(.monoSpace)
    }

    private func linkHref(_ attrs: [NSAttributedString.Key: Any]) -> String? {
        if let url = attrs[.link] as? URL { return url.absoluteString }
        if let urlString = attrs[.link] as? String { return urlString }
        return nil
    }

    // MARK: - Post Processing

    /// Collapse runs of blank lines to a single blank line and trim
    /// leading/trailing blank lines.
    private func postProcess(_ raw: String) -> String {
        let lines = raw.components(separatedBy: "\n")
        var result: [String] = []
        var consecutiveBlanks = 0
        for line in lines {
            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                consecutiveBlanks += 1
                if consecutiveBlanks <= 1 { result.append("") }
            } else {
                consecutiveBlanks = 0
                result.append(line)
            }
        }
        while result.first?.isEmpty == true { result.removeFirst() }
        while result.last?.isEmpty == true { result.removeLast() }
        return result.joined(separator: "\n")
    }

    // MARK: - Markdown → NSAttributedString

    /// Convert Markdown text to an NSAttributedString with rich text formatting.
    ///
    /// - Parameter markdown: The Markdown source text.
    /// - Returns: An NSAttributedString with formatting applied.
    public func convertToAttributedString(_ markdown: String) -> NSAttributedString {
        // Parse markdown to HTML
        let parser = MarkdownParser()
        let html = parser.parse(markdown)

        // Wrap HTML in a minimal document for proper parsing
        let wrappedHTML = """
        <!DOCTYPE html>
        <html>
        <head>
            <meta charset="UTF-8">
        </head>
        <body>
        \(html)
        </body>
        </html>
        """

        guard let data = wrappedHTML.data(using: .utf8) else {
            return NSAttributedString(string: markdown)
        }

        let options: [NSAttributedString.DocumentReadingOptionKey: Any] = [
            .documentType: NSAttributedString.DocumentType.html,
            .characterEncoding: String.Encoding.utf8.rawValue
        ]

        guard let attributed = try? NSMutableAttributedString(data: data, options: options, documentAttributes: nil) else {
            return NSAttributedString(string: markdown)
        }

        // Apply custom font sizes for headers
        applyHeaderSizes(to: attributed)

        // Apply default font for non-header text
        applyDefaultFont(to: attributed)

        return attributed
    }

    /// Apply appropriate font sizes to header elements.
    private func applyHeaderSizes(to attributed: NSMutableAttributedString) {
        let fullRange = NSRange(location: 0, length: attributed.length)

        // Header font sizes mapping
        let headerSizes: [CGFloat] = [32, 24, 20, 16, 14, 12] // H1-H6

        attributed.enumerateAttribute(.font, in: fullRange) { value, range, _ in
            guard let font = value as? NSFont else { return }

            // Check if this is a header based on font size
            // HTML import typically uses larger sizes for headers
            let currentSize = font.pointSize

            let newSize: CGFloat
            if currentSize >= 28 {
                newSize = headerSizes[0] // H1: 32pt
            } else if currentSize >= 21 {
                newSize = headerSizes[1] // H2: 24pt
            } else if currentSize >= 17 {
                newSize = headerSizes[2] // H3: 20pt
            } else if currentSize >= 15 {
                newSize = headerSizes[3] // H4: 16pt
            } else if currentSize >= 13 {
                newSize = headerSizes[4] // H5: 14pt
            } else if currentSize >= 11 && font.fontDescriptor.symbolicTraits.contains(.bold) {
                newSize = headerSizes[5] // H6: 12pt
            } else {
                return // Not a header
            }

            let newFont = NSFont.systemFont(ofSize: newSize, weight: .bold)
            attributed.addAttribute(.font, value: newFont, range: range)
        }
    }

    /// Apply default font to non-header, non-code text.
    private func applyDefaultFont(to attributed: NSMutableAttributedString) {
        let fullRange = NSRange(location: 0, length: attributed.length)
        let defaultFont = NSFont.systemFont(ofSize: NSFont.systemFontSize)

        attributed.enumerateAttribute(.font, in: fullRange) { value, range, _ in
            guard let font = value as? NSFont else {
                attributed.addAttribute(.font, value: defaultFont, range: range)
                return
            }

            // Skip if it's a header (larger than default)
            if font.pointSize > NSFont.systemFontSize + 2 {
                return
            }

            // Skip if it's monospace (code)
            if font.fontDescriptor.symbolicTraits.contains(.monoSpace) {
                return
            }

            // Apply default font while preserving traits (bold, italic)
            let traits = font.fontDescriptor.symbolicTraits
            if traits.contains(.bold) && traits.contains(.italic) {
                var newFont = NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .bold)
                newFont = NSFontManager.shared.convert(newFont, toHaveTrait: .italicFontMask)
                attributed.addAttribute(.font, value: newFont, range: range)
            } else if traits.contains(.bold) {
                let newFont = NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .bold)
                attributed.addAttribute(.font, value: newFont, range: range)
            } else if traits.contains(.italic) {
                let newFont = NSFontManager.shared.convert(
                    NSFont.systemFont(ofSize: NSFont.systemFontSize),
                    toHaveTrait: .italicFontMask
                )
                attributed.addAttribute(.font, value: newFont, range: range)
            } else {
                attributed.addAttribute(.font, value: defaultFont, range: range)
            }
        }
    }
}

extension NSFont {
    /// Returns a new font with the specified symbolic traits added.
    func withSymbolicTraits(_ traits: NSFontDescriptor.SymbolicTraits) -> NSFont? {
        let descriptor = fontDescriptor.withSymbolicTraits(traits)
        return NSFont(descriptor: descriptor, size: pointSize)
    }
}
#endif
