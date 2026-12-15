#if canImport(AppKit)
import AppKit
import Foundation

/// Converts RTF documents to Markdown text.
///
/// Uses `NSAttributedString` to parse RTF data and then walks the attributed
/// string to reconstruct Markdown formatting (bold, italic, bold+italic,
/// inline code for monospace runs, and hyperlinks).
public struct RTFParser {

    public init() {}

    // MARK: - Public API

    /// Convert RTF data to Markdown.
    ///
    /// - Parameter rtfData: The raw RTF file data.
    /// - Returns: A Markdown string, or an empty string if parsing fails.
    public func convertToMarkdown(rtfData: Data) -> String {
        guard let attributed = try? NSAttributedString(
            data: rtfData,
            options: [.documentType: NSAttributedString.DocumentType.rtf,
                      .characterEncoding: String.Encoding.utf8.rawValue as NSNumber],
            documentAttributes: nil
        ) else {
            return ""
        }
        return convertAttributedString(attributed)
    }

    /// Convert the contents of an RTF file at a URL to Markdown.
    ///
    /// - Parameter url: The file URL of the RTF document.
    /// - Returns: A Markdown string.
    /// - Throws: A file-read error if the URL cannot be read.
    public func convertToMarkdown(contentsOf url: URL) throws -> String {
        let data = try Data(contentsOf: url)
        return convertToMarkdown(rtfData: data)
    }

    // MARK: - Conversion

    private func convertAttributedString(_ attributed: NSAttributedString) -> String {
        AttributedStringMarkdownConverter().convert(attributed)
    }
}

// MARK: - Errors

public enum RTFParseError: Error, LocalizedError {
    case fileReadFailed(URL)

    public var errorDescription: String? {
        switch self {
        case .fileReadFailed(let url):
            return "Failed to read RTF file at \(url.path)."
        }
    }
}
#endif
