import SwiftUI
import TextEngineLib
import ComposableArchitecture
#if os(macOS)
import AppKit
import UniformTypeIdentifiers
#endif

#if os(macOS)

// Export, text statistics and the whitespace formatter.
extension MacOSEditorView {
    /// Re-renders the preview (e.g. after an embedded file or image changed on disk).
    func refreshPreview() {
        previewRevision += 1
        latexRevision += 1
    }

    /// Shortcut for exporting as PDF.
    func exportAsPDF() {
        exportDocument(format: .pdf)
    }

    /// Asks where to save, then converts the document (see `DocumentExporter`).
    func exportDocument(format: ExportManager.ExportFormat) {
        guard hasOpenDocument else { return }
        guard !isViewerDocument else {
            showErrorAlert("Images, PDFs and Office files can't be exported. Use Edit as Markdown to convert them first.")
            return
        }
        let panel = NSSavePanel()
        panel.title = "Export as \(format.rawValue)"
        panel.prompt = "Export"
        panel.canCreateDirectories = true
        let baseName = (documentTitle as NSString).deletingPathExtension
        panel.nameFieldStringValue = (baseName.isEmpty ? "document" : baseName) + "." + format.fileExtension
        if let directory = documentDirectory { panel.directoryURL = directory }

        let request = DocumentExporter.Request(
            text: editorContent,
            languageId: editorLanguageId,
            format: format,
            destination: URL(fileURLWithPath: "/"),
            baseDirectory: documentDirectory,
            calc: calcInPreview ? calcOptions : nil,
            mathEnabled: previewMath,
            pageLayout: pageLayout,
            title: baseName.isEmpty ? "Document" : baseName
        )
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            var job = request
            job.destination = url
            consoleOutput.append("Exporting \(format.rawValue)…")
            DocumentExporter.export(job) { result in
                switch result {
                case .success(let written):
                    consoleOutput.append("✓ Exported \(format.rawValue) to \(written.path)")
                    NSWorkspace.shared.activateFileViewerSelecting([written])
                case .failure(let error):
                    showErrorAlert("The \(format.rawValue) export failed.", detail: error.localizedDescription)
                }
            }
        }
    }

    /// Maps a menu item name (html, markdown, latex, ...) to an `ExportFormat`; unknown names fall back to PDF.
    func exportFormat(from name: String) -> ExportManager.ExportFormat {
        switch name {
        case "html": return .html
        case "markdown": return .markdown
        case "latex": return .latex
        case "rtf": return .rtf
        case "text": return .text
        case "docx": return .docx
        case "pages": return .pages
        default: return .pdf
        }
    }

    /// File ▸ Import…: opens Word, RTF, Pages, HTML or LaTeX as a new Markdown document.
    func importDocument() {
        let panel = NSOpenPanel()
        panel.title = "Import as Markdown"
        panel.prompt = "Import"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = ["docx", "rtf", "pages", "html", "htm", "tex", "latex"]
            .compactMap { UTType(filenameExtension: $0) }
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                let markdown = try DocumentImporter.markdown(from: url)
                var template = NewFileTemplate.template(id: "blank-md") ?? NewFileTemplate.default
                template = NewFileTemplate(id: template.id, title: template.title, subtitle: template.subtitle,
                                           fileExtension: "md", symbol: template.symbol, category: template.category,
                                           contents: markdown)
                createNewDocument(template: template)
                consoleOutput.append("✓ Imported \(url.lastPathComponent) as Markdown")
            } catch {
                consoleOutput.append("❌ Import failed: \(error.localizedDescription)")
            }
        }
    }

    /// Edit ▸ Text Statistics: words, sentences, reading time and readability (document or selection).
    func showTextStatistics() {
        showStatistics = true
    }

    /// Whitespace clean-up driven by the nearest `.editorconfig` (via `EditorConfig`): leading tabs become spaces
    /// (width from `indent_size`/`tab_width`, default 4) unless the config asks for tabs or the file is a
    /// Makefile/Go/TSV file; trailing whitespace is trimmed (default on); `insert_final_newline` and
    /// `end_of_line` are applied when configured. It is not a language-aware formatter.
    /// Edit ▸ Format Document: the installed formatter for the language (see `ExternalFormatter`), else the
    /// whitespace clean-up. The result replaces the text as one undoable edit. `then` runs afterwards (e.g. save).
    func formatDocument(then completion: (() -> Void)? = nil) {
        let text = editorContent
        let language = editorLanguageId
        guard UserDefaults.standard.bool(forKey: SettingsKey.externalFormatter),
              ExternalFormatter.tool(forLanguage: language) != nil
                || ExternalFormatter.inPlacePack(forLanguage: language) != nil else {
            formatWhitespace()
            completion?()
            return
        }
        let fileName = selectedFile.map { ($0 as NSString).lastPathComponent } ?? documentTitle
        let directory = documentDirectory?.path ?? (currentProjectPath.isEmpty ? nil : currentProjectPath)
        Task {
            do {
                let result = try await ExternalFormatter.format(text, languageId: language, fileName: fileName,
                                                                directory: directory)
                await MainActor.run {
                    guard let result else {
                        formatWhitespace()
                        completion?()
                        return
                    }
                    // The text changed while the formatter ran: keep the user's edits.
                    guard editorContent == text else {
                        completion?()
                        return
                    }
                    if result.text != text {
                        postToEditor(.ueReplaceDocument, result.text)
                        consoleOutput.append("✓ Formatted with \(result.tool)")
                    } else {
                        consoleOutput.append("\(result.tool): already formatted")
                    }
                    completion?()
                }
            } catch {
                await MainActor.run {
                    consoleOutput.append("❌ \(error.localizedDescription)")
                    completion?()
                }
            }
        }
    }

    /// Indentation and whitespace per `.editorconfig` (used when no formatter is installed).
    func formatWhitespace() {
        let settings = selectedFile.map { EditorConfig.settings(forFile: $0) } ?? EditorConfigSettings()
        let name = (selectedFile.map { ($0 as NSString).lastPathComponent } ?? documentTitle).lowercased()
        let needsTabs = name == "makefile" || name.hasSuffix(".mk") || name.hasSuffix(".go") || name.hasSuffix(".tsv")
            || settings.indentStyle == .tab

        var formatted = editorContent.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        if !needsTabs {
            let width = max(1, settings.indentSize ?? settings.tabWidth ?? 4)
            formatted = formatted.components(separatedBy: "\n").map { line -> String in
                let tabs = line.prefix(while: { $0 == "\t" }).count
                return tabs == 0 ? line : String(repeating: " ", count: tabs * width) + line.dropFirst(tabs)
            }.joined(separator: "\n")
        }
        if settings.trimTrailingWhitespace ?? true {
            formatted = formatted.replacingOccurrences(of: "(?m)[ \t]+$", with: "", options: .regularExpression) // (?m): `$` matches at every line end
        }
        if settings.insertFinalNewline == true, !formatted.isEmpty, !formatted.hasSuffix("\n") {
            formatted += "\n"
        }
        switch settings.endOfLine {
        case .crlf: formatted = formatted.replacingOccurrences(of: "\n", with: "\r\n")
        case .cr: formatted = formatted.replacingOccurrences(of: "\n", with: "\r")
        case .lf, .none: break
        }

        guard formatted != editorContent else {
            consoleOutput.append("Document is already formatted")
            return
        }

        editorContent = formatted
        isSaved = false
        consoleOutput.append("Formatted document")
    }
}

#endif
