#if canImport(AppKit)
import AppKit
import Foundation

/// Converts Microsoft Word (`.docx`) documents to Markdown text.
///
/// Uses `NSAttributedString` with the `officeOpenXML` document type to parse
/// the DOCX data and then delegates formatting reconstruction to
/// `AttributedStringMarkdownConverter` (bold, italic, bold+italic, inline
/// code for monospace runs, and hyperlinks).
public struct DocxParser {

    public init() {}

    // MARK: - Public API

    /// Convert DOCX data to Markdown.
    ///
    /// - Parameter docxData: The raw `.docx` file data.
    /// - Returns: A Markdown string, or an empty string if parsing fails.
    public func convertToMarkdown(docxData: Data) -> String {
        guard let attributed = try? NSAttributedString(
            data: docxData,
            options: [.documentType: NSAttributedString.DocumentType.officeOpenXML],
            documentAttributes: nil
        ) else {
            return ""
        }
        return AttributedStringMarkdownConverter().convert(attributed)
    }

    /// Convert the contents of a DOCX file at a URL to Markdown.
    ///
    /// - Parameter url: The file URL of the `.docx` document.
    /// - Returns: A Markdown string.
    /// - Throws: A file-read error if the URL cannot be read.
    public func convertToMarkdown(contentsOf url: URL) throws -> String {
        let data = try Data(contentsOf: url)
        return convertToMarkdown(docxData: data)
    }
}

// MARK: - Errors

public enum DocxParseError: Error, LocalizedError {
    case fileReadFailed(URL)

    public var errorDescription: String? {
        switch self {
        case .fileReadFailed(let url):
            return "Failed to read DOCX file at \(url.path)."
        }
    }
}
#endif
