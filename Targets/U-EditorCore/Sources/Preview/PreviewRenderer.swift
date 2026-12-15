import Foundation
import MarkdownCore

/// Builds the preview HTML of a document with `MarkdownCore` (GFM tables, task lists, footnotes, admonitions,
/// front matter, ==mark==, ~sub~, ^sup^, emoji, heading anchors, MathJax, highlight.js), optionally as A4 page cards.
///
/// Every script of the page template carries a per-render nonce and the page gets a Content-Security-Policy that
/// only runs those (plus MathJax / highlight.js from their CDN folders): `<script>` in a document never runs.
enum PreviewRenderer {
    /// Paper and running headers for the Pages view (Settings › Preview › Pages).
    struct PageLayout: Equatable {
        var widthMM: Double = 210
        var heightMM: Double = 297
        var marginTopMM: Double = 25.4
        var marginBottomMM: Double = 25.4
        var marginLeftMM: Double = 25.4
        var marginRightMM: Double = 25.4
        var headerLeft = ""
        var headerRight = ""
        var footerLeft = ""
        var footerRight = ""
        var showPageNumbers = true
        var pageNumberInFooter = true
    }

    struct Options: Equatable {
        var isDark = false
        var mathEnabled = true
        var codeHighlighting = true
        /// Base font size of the text in px.
        var fontSize: Double = 16
        /// Folder of the document: local images are embedded relative to it.
        var baseDirectory: URL?
        /// Calculation results in the preview (nil = off).
        var calc: CalcOptions?
        /// Paginated A4/Letter view (nil = continuous page).
        var pages: PageLayout?
        /// File extension of the document: selects FormatKit previewers (diagrams, markup, logs).
        var fileExtension = ""
    }

    /// Languages rendered as documents; everything else is shown as a highlighted code listing.
    static let markdownLanguages: Set<String> = ["markdown", "md", "mdown", "mkd", "calc"]
    static let latexLanguages: Set<String> = ["latex", "tex"]
    static let htmlLanguages: Set<String> = ["html", "htm"]

    static func document(text: String, languageId: String?, options: Options) -> String {
        let language = languageId?.lowercased() ?? ""
        if !options.fileExtension.isEmpty,
           let toolPage = ToolPreview.html(ext: options.fileExtension, text: text, isDark: options.isDark) {
            return toolPage
        }
        if htmlLanguages.contains(language) {
            return htmlDocument(text)
        }
        let renderer = HTMLRenderer(theme: options.isDark ? .dark : .light,
                                    mathRendering: options.mathEnabled ? .mathjax : .none,
                                    codeHighlighting: options.codeHighlighting)
        var body: String
        if markdownLanguages.contains(language) && language != "calc" {
            var source = text
            if let calc = options.calc { source = CalcPreview.transform(source, options: calc) }
            if let base = options.baseDirectory { source = EmbedExpander.expand(source, baseDirectory: base) }
            source = WikiLinkPreview.transform(source)
            body = renderer.renderBody(markdown: source)
        } else if latexLanguages.contains(language) {
            body = renderer.renderBody(latex: text)
        } else {
            body = renderer.renderBody(markdown: codeListing(text, language: language))
        }
        if let base = options.baseDirectory {
            body = MarkdownRenderer.inlineLocalImages(body, baseDirectory: base)
        }
        return secured(renderer: renderer, body: body, options: options)
    }

    /// `text` as one fenced code block whose fence is longer than any backtick run inside it.
    static func codeListing(_ text: String, language: String) -> String {
        var longest = 0
        var current = 0
        for character in text {
            if character == "`" {
                current += 1
                longest = max(longest, current)
            } else {
                current = 0
            }
        }
        let fence = String(repeating: "`", count: max(3, longest + 1))
        return "\(fence)\(language)\n\(text)\n\(fence)"
    }

    /// Raw HTML documents keep their own markup and styles, but scripts, forms, frames and plugins stay disabled.
    /// The policy goes after `<!DOCTYPE …>` (before it the page would render in quirks mode).
    static func htmlDocument(_ html: String) -> String {
        let meta = "<meta http-equiv=\"Content-Security-Policy\" content=\"script-src 'none'; object-src 'none'; frame-src 'none'; form-action 'none'; base-uri 'none'\">"
        if let head = html.range(of: "<head>", options: .caseInsensitive) {
            return html.replacingCharacters(in: head, with: html[head] + meta)
        }
        let trimmed = html.drop { $0.isWhitespace }
        if trimmed.lowercased().hasPrefix("<!doctype"), let end = trimmed.firstIndex(of: ">") {
            return String(trimmed[...end]) + meta + String(trimmed[trimmed.index(after: end)...])
        }
        return meta + html
    }

    /// Mermaid (```mermaid code blocks become diagrams) only when the document has such a block.
    static func mermaidScripts(for body: String, nonce: String, isDark: Bool) -> String {
        guard body.contains("class=\"language-mermaid\"") else { return "" }
        return """
            <script nonce="\(nonce)" src="https://cdn.jsdelivr.net/npm/mermaid@11/dist/mermaid.min.js"></script>
            <script nonce="\(nonce)">
            document.addEventListener('DOMContentLoaded', function () {
              document.querySelectorAll('pre > code.language-mermaid').forEach(function (code) {
                var diagram = document.createElement('div');
                diagram.className = 'mermaid';
                diagram.textContent = code.textContent;
                code.parentNode.replaceWith(diagram);
              });
              if (window.mermaid) {
                mermaid.initialize({ startOnLoad: false, securityLevel: 'strict', theme: '\(isDark ? "dark" : "default")' });
                mermaid.run();
              }
            });
            </script>
        """
    }

    /// Wraps `body` in the renderer's page template; only the template's own scripts get the nonce.
    static func secured(renderer: HTMLRenderer, body: String, options: Options) -> String {
        let token = "<!--UEDITOR-BODY-\(UUID().uuidString)-->"
        var template: String
        if let page = options.pages {
            template = renderer.wrapInPagedHTMLDocument(
                body: token,
                pageWidthMM: page.widthMM,
                pageHeightMM: page.heightMM,
                marginTopMM: page.marginTopMM,
                marginBottomMM: page.marginBottomMM,
                marginLeftMM: page.marginLeftMM,
                marginRightMM: page.marginRightMM,
                headerLeft: page.headerLeft,
                headerRight: page.headerRight,
                footerLeft: page.footerLeft,
                footerRight: page.footerRight,
                showPageNumbers: page.showPageNumbers,
                pageNumberInFooter: page.pageNumberInFooter
            )
        } else {
            template = renderer.wrapInHTMLDocument(body: token)
        }
        let nonce = UUID().uuidString
        template = template.replacingOccurrences(of: "<script", with: "<script nonce=\"\(nonce)\"")
        let policy = [
            "default-src 'none'",
            "img-src data: file: https: http:",
            "media-src data: file: https:",
            "style-src 'unsafe-inline' https://cdn.jsdelivr.net https://cdnjs.cloudflare.com",
            "font-src data: https://cdn.jsdelivr.net https://cdnjs.cloudflare.com",
            "script-src 'nonce-\(nonce)' https://cdn.jsdelivr.net/npm/mathjax@3/ https://cdnjs.cloudflare.com/ajax/libs/highlight.js/ https://cdn.jsdelivr.net/npm/mermaid@11/",
            // form-action and base-uri do not fall back to default-src.
            "form-action 'none'",
            "base-uri 'none'"
        ].joined(separator: "; ")
        let head = """
        <head>
            <meta http-equiv="Content-Security-Policy" content="\(policy)">
        """
        if let range = template.range(of: "<head>") {
            template.replaceSubrange(range, with: head)
        }
        // After the template's own styles, so the chosen font size wins over its default.
        let overrides = """
            <style>
            .markdown-body { font-size: \(Int(min(max(options.fontSize, 9), 40)))px; }
            .markdown-body strong.calc-result { color: \(options.isDark ? "#7ee787" : "#1a7f37"); }
            .markdown-body div.mermaid { text-align: center; margin: 1em 0; }
            </style>
        \(mermaidScripts(for: body, nonce: nonce, isDark: options.isDark))
        </head>
        """
        if let range = template.range(of: "</head>") {
            template.replaceSubrange(range, with: overrides)
        }
        return template.replacingOccurrences(of: token, with: body)
    }
}
