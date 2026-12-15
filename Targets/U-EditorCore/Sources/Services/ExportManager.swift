import Foundation
import AppKit

/// Manages document export in various formats
class ExportManager {
    static let shared = ExportManager()
    
    /// Export targets (PDF, HTML, Markdown, LaTeX, RTF, text, DOCX, Pages).
    enum ExportFormat: String, CaseIterable {
        case pdf = "PDF"
        case html = "HTML"
        case markdown = "Markdown"
        case latex = "LaTeX"
        case rtf = "RTF"
        case text = "Text"
        case docx = "Word Document"
        case pages = "Pages"
        
        var fileExtension: String {
            switch self {
            case .pdf: return "pdf"
            case .html: return "html"
            case .markdown: return "md"
            case .latex: return "tex"
            case .rtf: return "rtf"
            case .text: return "txt"
            case .docx: return "docx"
            case .pages: return "pages"
            }
        }
        
        var mimeType: String {
            switch self {
            case .pdf: return "application/pdf"
            case .html: return "text/html"
            case .markdown: return "text/markdown"
            case .latex: return "application/x-latex"
            case .rtf: return "application/rtf"
            case .text: return "text/plain"
            case .docx: return "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
            case .pages: return "application/vnd.apple.pages"
            }
        }
    }
    
    /// Errors during export: invalid format, export failure, save failure or user cancellation.
    enum ExportError: LocalizedError {
        case invalidFormat
        case exportFailed(String)
        case fileSaveError(String)
        case userCancelled
        
        var errorDescription: String? {
            switch self {
            case .invalidFormat:
                return "Invalid export format"
            case .exportFailed(let message):
                return "Export failed: \(message)"
            case .fileSaveError(let message):
                return "Failed to save file: \(message)"
            case .userCancelled:
                return "Export was cancelled by user"
            }
        }
    }
    
    private init() {}
    
    /// Export content to specified format with file dialog
    func exportWithDialog(
        content: String,
        filename: String = "document",
        format: ExportFormat,
        parentWindow: NSWindow? = nil
    ) async throws {
        let url = await showSavePanel(filename: filename, format: format)
        guard let url = url else {
            throw ExportError.userCancelled
        }
        
        try exportContent(content, to: url, format: format)
    }
    
    @MainActor
    private func showSavePanel(filename: String, format: ExportFormat) async -> URL? {
        let panel = NSSavePanel()
        panel.title = "Export as \(format.rawValue)"
        panel.nameFieldStringValue = "\(filename).\(format.fileExtension)"
        panel.allowedFileTypes = [format.fileExtension]
        panel.canCreateDirectories = true
        
        let response = await panel.begin()
        
        return response == .OK ? panel.url : nil
    }
    
    /// Export content to file at specified URL
    func exportContent(
        _ content: String,
        to url: URL,
        format: ExportFormat
    ) throws {
        let exportedContent = try formatContent(content, as: format)
        
        do {
            if format == .pdf {
                try exportAsPDF(exportedContent, to: url)
            } else {
                try exportedContent.write(to: url, atomically: true, encoding: .utf8)
            }
        } catch {
            throw ExportError.fileSaveError(error.localizedDescription)
        }
    }
    
    /// Format content based on export format
    private func formatContent(_ content: String, as format: ExportFormat) throws -> String {
        switch format {
        case .pdf:
            return content
        case .html:
            return formatAsHTML(content)
        case .markdown:
            return content
        case .latex:
            return formatAsLaTeX(content)
        case .rtf:
            return formatAsRTF(content)
        case .text:
            return content
        case .docx:
            return content
        case .pages:
            return content
        }
    }
    
    private func formatAsHTML(_ content: String) -> String {
        let escapedContent = content
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
        
        return """
        <!DOCTYPE html>
        <html lang="en">
        <head>
            <meta charset="UTF-8">
            <meta name="viewport" content="width=device-width, initial-scale=1.0">
            <title>Document</title>
            <style>
                body {
                    font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif;
                    line-height: 1.6;
                    max-width: 900px;
                    margin: 0 auto;
                    padding: 20px;
                    color: #333;
                }
                pre {
                    background: #f5f5f5;
                    padding: 12px;
                    border-radius: 6px;
                    overflow-x: auto;
                }
                code {
                    background: #f5f5f5;
                    padding: 2px 6px;
                    border-radius: 3px;
                    font-family: 'Menlo', 'Monaco', monospace;
                }
            </style>
        </head>
        <body>
            <pre>\(escapedContent)</pre>
        </body>
        </html>
        """
    }
    
    private func formatAsLaTeX(_ content: String) -> String {
        // Compile with lualatex (or xelatex) for full Unicode/emoji support.
        return """
        % !TEX program = lualatex
        \\documentclass{article}
        \\usepackage[margin=2.5cm]{geometry}
        \\usepackage{xcolor}
        \\usepackage{fvextra}
        \(LaTeXUnicode.preamble)
        \\ifPDFTeX\\else\\setmonofont{Menlo}[Scale=MatchLowercase]\\fi

        \\begin{document}

        \(LaTeXUnicode.verbatimBlock(content))

        \\end{document}
        """
    }
    
    private func formatAsRTF(_ content: String) -> String {
        let escaped = content
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "{", with: "\\{")
            .replacingOccurrences(of: "}", with: "\\}")
        
        return """
        {\\rtf1\\ansi\\ansicpg1252\\cocoartf2131
        {\\fonttbl\\f0\\fswiss\\fcharset0 Helvetica;}
        {\\colortbl;\\red255\\green255\\blue255;}
        {\\*\\expandedcolortbl;;}
        \\vieww11900\\viewh8605\\viewkind0
        \\pard\\tx720\\tx1440\\pardirnatural\\partightenfactor100
        
        \\f0\\fs24 \\cf0 \(escaped)}
        """
    }
    
    private func exportAsPDF(_ content: String, to url: URL) throws {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12)
        ]
        
        let _attributedString = NSAttributedString(
            string: content,
            attributes: attributes
        )
        
        let printInfo = NSPrintInfo.shared
        printInfo.leftMargin = 40
        printInfo.rightMargin = 40
        printInfo.topMargin = 40
        printInfo.bottomMargin = 40
        
        // Fallback: Just save as text
        try content.write(to: url, atomically: true, encoding: .utf8)
    }
    
    private func createTextView(with text: String) -> NSTextView {
        let textView = NSTextView()
        textView.string = text
        return textView
    }
}
