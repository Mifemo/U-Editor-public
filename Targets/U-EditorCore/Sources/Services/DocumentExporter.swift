import Foundation
import FormatKit
import MarkdownCore
#if os(macOS)
import AppKit

/// File ▸ Export: converts the open document with `MarkdownCore` (ported from Xcode-Markdown).
///
/// | Source    | PDF                     | HTML     | Markdown       | LaTeX              | RTF / Word / Pages |
/// |-----------|-------------------------|----------|----------------|--------------------|--------------------|
/// | Markdown  | printed preview         | preview  | as is          | LaTeXExporter      | via HTML           |
/// | LaTeX     | compiled PDF or preview | preview  | LaTeXParser    | as is              | via HTML           |
/// | HTML      | printed page            | as is    | HTMLParser     | via Markdown       | via HTML           |
/// | Code/text | printed listing         | listing  | fenced block   | verbatim document  | via HTML           |
///
/// Calculation results and `![[embeds]]` are part of every rendered format (not of Markdown/LaTeX source exports).
/// Call on the main thread (RTF conversion uses AppKit's HTML importer); Word and Pages conversion runs in the
/// background.
enum DocumentExporter {
    enum Source: Equatable {
        case markdown, latex, html, code(String)

        init(languageId: String?) {
            let language = languageId?.lowercased() ?? ""
            if PreviewRenderer.markdownLanguages.contains(language) && language != "calc" {
                self = .markdown
            } else if PreviewRenderer.latexLanguages.contains(language) {
                self = .latex
            } else if PreviewRenderer.htmlLanguages.contains(language) {
                self = .html
            } else {
                self = .code(language)
            }
        }
    }

    struct Request {
        var text: String
        var languageId: String?
        var format: ExportManager.ExportFormat
        var destination: URL
        /// The document's folder (images, embeds, relative links).
        var baseDirectory: URL?
        /// Calculation results in rendered output (nil = off).
        var calc: CalcOptions?
        var mathEnabled = true
        var pageLayout = PreviewRenderer.PageLayout()
        var title = "Document"
    }

    enum ExportError: LocalizedError {
        case conversionFailed(String)
        var errorDescription: String? {
            switch self {
            case .conversionFailed(let message): return message
            }
        }
    }

    static func export(_ request: Request, completion: @escaping (Result<URL, Error>) -> Void) {
        let source = Source(languageId: request.languageId)
        do {
            switch request.format {
            case .pdf:
                if source == .latex, LaTeXCompiler.findEngine(for: request.text) != nil {
                    // Compiled from the current text (the preview's PDF may be older or another document's).
                    Task {
                        do {
                            let result = try await LaTeXCompiler.compile(source: request.text, in: request.baseDirectory)
                            guard let pdf = result.pdfURL else {
                                let tail = result.log.split(separator: "\n").suffix(12).joined(separator: "\n")
                                throw ExportError.conversionFailed("LaTeX could not compile the document.\n\n" + tail)
                            }
                            try replaceItem(at: request.destination, with: pdf)
                            await MainActor.run { completion(.success(request.destination)) }
                        } catch {
                            await MainActor.run { completion(.failure(error)) }
                        }
                    }
                    return
                }
                let html = renderedHTML(request, source: source)
                HTMLPDFPrinter.export(html: html, baseURL: request.baseDirectory, to: request.destination,
                                      layout: request.pageLayout, completion: completion)
                return
            case .html:
                try write(renderedHTML(request, source: source), to: request.destination)
            case .markdown:
                try write(markdown(request, source: source), to: request.destination)
            case .latex:
                try write(latex(request, source: source), to: request.destination)
            case .text:
                try write(plainText(request, source: source), to: request.destination)
            case .rtf:
                try rtfData(request, source: source).write(to: request.destination, options: .atomic)
            case .docx, .pages:
                let data = try rtfData(request, source: source)
                let destination = request.destination
                let format = request.format
                // Portable FormatKit writer first for Markdown sources (calc results and embeds expanded).
                let formatKitText: String? = (format == .docx && source == .markdown) ? preparedMarkdown(request) : nil
                let title = request.title
                DispatchQueue.global(qos: .userInitiated).async {
                    let result: Result<URL, Error>
                    do {
                        if let text = formatKitText,
                           (try? FormatExport.write(text: text, title: title, to: destination)) != nil {
                            DispatchQueue.main.async { completion(.success(destination)) }
                            return
                        }
                        if format == .docx {
                            try convertRTF(data, toWordAt: destination)
                        } else {
                            try convertRTF(data, toPagesAt: destination)
                        }
                        result = .success(destination)
                    } catch {
                        result = .failure(error)
                    }
                    DispatchQueue.main.async { completion(result) }
                }
                return
            }
            completion(.success(request.destination))
        } catch {
            completion(.failure(error))
        }
    }

    // MARK: Conversions

    /// Markdown with calculation results and embeds, as rendered formats show it.
    static func preparedMarkdown(_ request: Request) -> String {
        var text = request.text
        if let calc = request.calc { text = CalcPreview.transform(text, options: calc) }
        if let base = request.baseDirectory { text = EmbedExpander.expand(text, baseDirectory: base) }
        return text
    }

    /// A light, self-contained page (images embedded) for PDF and HTML.
    static func renderedHTML(_ request: Request, source: Source) -> String {
        if source == .html { return request.text }
        let options = PreviewRenderer.Options(isDark: false, mathEnabled: request.mathEnabled, codeHighlighting: true,
                                              fontSize: 15, baseDirectory: request.baseDirectory, calc: request.calc,
                                              pages: nil)
        var html = PreviewRenderer.document(text: request.text, languageId: request.languageId, options: options)
        let title = "<title>\(escapeHTML(request.title))</title>"
        if let range = html.range(of: "<title>Markdown Preview</title>") {
            html.replaceSubrange(range, with: title)
        }
        return html
    }

    static func markdown(_ request: Request, source: Source) -> String {
        switch source {
        case .markdown: return request.text
        case .latex: return LaTeXParser().convertToMarkdown(request.text)
        case .html: return HTMLParser().convertToMarkdown(request.text)
        case .code(let language): return PreviewRenderer.codeListing(request.text, language: language) + "\n"
        }
    }

    static func latex(_ request: Request, source: Source) -> String {
        switch source {
        case .markdown: return LaTeXExporter().export(markdown: preparedMarkdown(request))
        case .latex: return request.text
        case .html: return LaTeXExporter().export(markdown: HTMLParser().convertToMarkdown(request.text))
        case .code: return verbatimLaTeX(request.text)
        }
    }

    /// The text without markup (Markdown/HTML are rendered first).
    static func plainText(_ request: Request, source: Source) -> String {
        switch source {
        case .code, .latex:
            return request.text
        case .markdown, .html:
            let html = source == .html
                ? request.text
                : HTMLRenderer(theme: .light, mathRendering: .none, codeHighlighting: false)
                    .render(markdown: preparedMarkdown(request))
            guard let data = html.data(using: .utf8),
                  let attributed = try? NSAttributedString(
                    data: data,
                    options: [.documentType: NSAttributedString.DocumentType.html,
                              .characterEncoding: String.Encoding.utf8.rawValue],
                    documentAttributes: nil) else { return request.text }
            return attributed.string
        }
    }

    static func rtfData(_ request: Request, source: Source) throws -> Data {
        let renderer = HTMLRenderer(theme: .light, mathRendering: .none, codeHighlighting: false)
        let html: String
        switch source {
        case .markdown: html = renderer.render(markdown: preparedMarkdown(request))
        case .latex: html = renderer.render(latex: request.text)
        case .html: html = request.text
        case .code(let language): html = renderer.render(markdown: PreviewRenderer.codeListing(request.text, language: language))
        }
        var body = html
        if let base = request.baseDirectory { body = MarkdownRenderer.inlineLocalImages(body, baseDirectory: base) }
        return try RTFExporter(theme: .light).exportHTMLToData(body)
    }

    static func verbatimLaTeX(_ text: String) -> String {
        """
        % !TEX program = lualatex
        \\documentclass{article}
        \\usepackage[margin=2.5cm]{geometry}
        \\usepackage{xcolor}
        \\usepackage{fvextra}
        \(LaTeXUnicode.preamble)
        \\ifPDFTeX\\else\\setmonofont{Menlo}[Scale=MatchLowercase]\\fi

        \\begin{document}

        \(LaTeXUnicode.verbatimBlock(text))

        \\end{document}
        """
    }

    // MARK: Word and Pages (background)

    static func convertRTF(_ data: Data, toWordAt destination: URL) throws {
        try withTemporaryRTF(data) { rtf in
            try removeExisting(destination)
            try run("/usr/bin/textutil", ["-convert", "docx", "-output", destination.path, rtf.path],
                    failure: "Word conversion (textutil) failed")
        }
    }

    static func convertRTF(_ data: Data, toPagesAt destination: URL) throws {
        let script = """
        on run argv
            set inputPath to POSIX file (item 1 of argv)
            set outputPath to POSIX file (item 2 of argv)
            tell application "Pages"
                set docRef to open inputPath
                save docRef in outputPath
                close docRef saving no
            end tell
        end run
        """
        try withTemporaryRTF(data) { rtf in
            try removeExisting(destination)
            try run("/usr/bin/osascript", ["-e", script, "--", rtf.path, destination.path],
                    failure: "Pages export needs the Pages app")
        }
    }

    private static func withTemporaryRTF(_ data: Data, _ body: (URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let rtf = folder.appendingPathComponent("export.rtf")
        try data.write(to: rtf)
        try body(rtf)
    }

    private static func run(_ executable: String, _ arguments: [String], failure: String) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let errors = Pipe()
        process.standardError = errors
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        let message = String(data: errors.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw ExportError.conversionFailed(message.isEmpty ? failure : "\(failure): \(message)")
        }
    }

    // MARK: Files

    private static func write(_ text: String, to url: URL) throws {
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    private static func removeExisting(_ url: URL) throws {
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    }

    private static func replaceItem(at destination: URL, with source: URL) throws {
        try removeExisting(destination)
        try FileManager.default.copyItem(at: source, to: destination)
    }

    private static func escapeHTML(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}
#endif
