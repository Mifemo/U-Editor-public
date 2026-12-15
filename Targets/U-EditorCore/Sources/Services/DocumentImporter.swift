import Foundation
import MarkdownCore
import FormatKit

/// File ▸ Import…: converts Word, RTF, Pages, HTML and LaTeX files to Markdown (MarkdownCore parsers).
enum DocumentImporter {
    static let importableExtensions: Set<String> = Set(["docx", "rtf", "pages", "html", "htm", "tex", "latex"])
        .union(FormatRegistry.standard.importableExtensions)

    /// Containers that must not fall back to reading raw bytes as text.
    private static let zipBased: Set<String> = ["numbers", "key", "xlsx", "pptx", "odt", "ods", "odp", "epub"]

    static func markdown(from url: URL) throws -> String {
        switch url.pathExtension.lowercased() {
        case "docx":
            // Portable FormatKit reader first; the MarkdownCore parser stays as the fallback.
            if let converted = formatKitMarkdown(url), !converted.isEmpty { return converted }
            return try DocxParser().convertToMarkdown(contentsOf: url)
        case "rtf": return try RTFParser().convertToMarkdown(contentsOf: url)
        case "pages":
            // Text from the pre-2013 index.xml when present; otherwise the Pages.app path.
            if let converted = formatKitMarkdown(url), !converted.isEmpty { return converted }
            return try PagesParser().convertToMarkdown(contentsOf: url)
        case "html", "htm": return HTMLParser().convertToMarkdown(try readText(url))
        case "tex", "latex": return LaTeXParser().convertToMarkdown(try readText(url))
        default:
            // FormatKit first (OPML, ipynb, SRT, ICS, BibTeX, EML…); plain text as before when it does not know the file.
            if let data = try? Data(contentsOf: url),
               let converted = try? FormatRegistry.standard.markdown(fileName: url.lastPathComponent, data: data) {
                if !converted.isEmpty || !Self.zipBased.contains(url.pathExtension.lowercased()) { return converted }
                throw CocoaError(.fileReadCorruptFile, userInfo: [
                    NSLocalizedDescriptionKey: "\(url.lastPathComponent) has no text that can be imported.",
                ])
            }
            return try readText(url)
        }
    }

    private static func formatKitMarkdown(_ url: URL) -> String? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? FormatRegistry.standard.markdown(fileName: url.lastPathComponent, data: data)
    }

    private static func readText(_ url: URL) throws -> String {
        if let text = try? String(contentsOf: url, encoding: .utf8) { return text }
        return try String(contentsOf: url, encoding: .isoLatin1)
    }
}
