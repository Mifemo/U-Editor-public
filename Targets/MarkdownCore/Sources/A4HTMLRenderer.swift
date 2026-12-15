import Foundation

/// Renders Markdown content as A4-formatted HTML with smart pagination.
///
/// Generates HTML documents optimized for A4 paper size (210mm × 297mm or 595pt × 842pt)
/// with CSS rules that keep paragraphs together and prevent awkward page breaks.
public struct A4HTMLRenderer {

    private let baseRenderer: HTMLRenderer

    public init(theme: HTMLRenderer.Theme = .light) {
        self.baseRenderer = HTMLRenderer(theme: theme)
    }

    /// Render Markdown text as an A4-formatted HTML document.
    ///
    /// - Parameters:
    ///   - markdown: The Markdown source text.
    ///   - pageWidthMM: Page width in millimetres (default: 210 mm for A4).
    ///   - pageHeightMM: Page height in millimetres (default: 297 mm for A4).
    ///   - marginTopMM: Top content margin in millimetres (default: 25.4 mm ≈ 72 pt).
    ///   - marginBottomMM: Bottom content margin in millimetres (default: 25.4 mm ≈ 72 pt).
    ///   - marginLeftMM: Left content margin in millimetres (default: 25.4 mm ≈ 72 pt).
    ///   - marginRightMM: Right content margin in millimetres (default: 25.4 mm ≈ 72 pt).
    ///   - headerLeft: Text to show in the left part of the page header.
    ///   - headerRight: Text to show in the right part of the page header.
    ///   - footerLeft: Text to show in the left part of the page footer.
    ///   - footerRight: Text to show in the right part of the page footer.
    ///   - showPageNumbers: Whether to include page numbers.
    ///   - pageNumberInFooter: When `true` page numbers go in the footer; otherwise in the header.
    /// - Returns: A complete HTML document string optimized for printing.
    public func renderA4(
        markdown: String,
        pageWidthMM: Double = 210,
        pageHeightMM: Double = 297,
        marginTopMM: Double = 25.4,
        marginBottomMM: Double = 25.4,
        marginLeftMM: Double = 25.4,
        marginRightMM: Double = 25.4,
        headerLeft: String = "",
        headerRight: String = "",
        footerLeft: String = "",
        footerRight: String = "",
        showPageNumbers: Bool = false,
        pageNumberInFooter: Bool = true
    ) -> String {
        let body = baseRenderer.renderBody(markdown: markdown)
        return wrapInA4Document(
            body: body,
            pageWidthMM: pageWidthMM,
            pageHeightMM: pageHeightMM,
            marginTopMM: marginTopMM,
            marginBottomMM: marginBottomMM,
            marginLeftMM: marginLeftMM,
            marginRightMM: marginRightMM,
            headerLeft: headerLeft,
            headerRight: headerRight,
            footerLeft: footerLeft,
            footerRight: footerRight,
            showPageNumbers: showPageNumbers,
            pageNumberInFooter: pageNumberInFooter
        )
    }

    /// Render LaTeX text as an A4-formatted HTML document.
    ///
    /// - Parameters:
    ///   - latex: The LaTeX source text.
    ///   - pageWidthMM: Page width in millimetres (default: 210 mm for A4).
    ///   - pageHeightMM: Page height in millimetres (default: 297 mm for A4).
    ///   - marginTopMM: Top content margin in millimetres (default: 25.4 mm ≈ 72 pt).
    ///   - marginBottomMM: Bottom content margin in millimetres (default: 25.4 mm ≈ 72 pt).
    ///   - marginLeftMM: Left content margin in millimetres (default: 25.4 mm ≈ 72 pt).
    ///   - marginRightMM: Right content margin in millimetres (default: 25.4 mm ≈ 72 pt).
    ///   - headerLeft: Text to show in the left part of the page header.
    ///   - headerRight: Text to show in the right part of the page header.
    ///   - footerLeft: Text to show in the left part of the page footer.
    ///   - footerRight: Text to show in the right part of the page footer.
    ///   - showPageNumbers: Whether to include page numbers.
    ///   - pageNumberInFooter: When `true` page numbers go in the footer; otherwise in the header.
    /// - Returns: A complete HTML document string optimized for printing.
    public func renderA4(
        latex: String,
        pageWidthMM: Double = 210,
        pageHeightMM: Double = 297,
        marginTopMM: Double = 25.4,
        marginBottomMM: Double = 25.4,
        marginLeftMM: Double = 25.4,
        marginRightMM: Double = 25.4,
        headerLeft: String = "",
        headerRight: String = "",
        footerLeft: String = "",
        footerRight: String = "",
        showPageNumbers: Bool = false,
        pageNumberInFooter: Bool = true
    ) -> String {
        let body = baseRenderer.renderBody(latex: latex)
        return wrapInA4Document(
            body: body,
            pageWidthMM: pageWidthMM,
            pageHeightMM: pageHeightMM,
            marginTopMM: marginTopMM,
            marginBottomMM: marginBottomMM,
            marginLeftMM: marginLeftMM,
            marginRightMM: marginRightMM,
            headerLeft: headerLeft,
            headerRight: headerRight,
            footerLeft: footerLeft,
            footerRight: footerRight,
            showPageNumbers: showPageNumbers,
            pageNumberInFooter: pageNumberInFooter
        )
    }

    /// Escape a string value for embedding inside a CSS string literal (single-quoted).
    private func escapeCSSString(_ value: String) -> String {
        return value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: "")
    }

    /// Build the CSS `content` value for a @page margin box, combining optional
    /// static text with an optional `counter(page)` expression.
    private func cssPageContent(text: String, includePageNum: Bool) -> String {
        let escaped = escapeCSSString(text)
        if includePageNum {
            if escaped.isEmpty {
                return "counter(page)"
            } else {
                return "'\(escaped)  ' counter(page)"
            }
        } else if escaped.isEmpty {
            return "''"
        } else {
            return "'\(escaped)'"
        }
    }

    /// Wrap body HTML in a print-formatted HTML document with pagination CSS.
    private func wrapInA4Document(
        body: String,
        pageWidthMM: Double,
        pageHeightMM: Double,
        marginTopMM: Double,
        marginBottomMM: Double,
        marginLeftMM: Double,
        marginRightMM: Double,
        headerLeft: String,
        headerRight: String,
        footerLeft: String,
        footerRight: String,
        showPageNumbers: Bool,
        pageNumberInFooter: Bool
    ) -> String {
        let mathHead = baseRenderer.mathHeadHTML()
        return """
        <!DOCTYPE html>
        <html lang="en">
        <head>
            <meta charset="UTF-8">
            <meta name="viewport" content="width=device-width, initial-scale=1.0">
            <title>Markdown Preview - A4</title>
        \(mathHead)
            <style>
        \(a4CSS(
            pageWidthMM: pageWidthMM,
            pageHeightMM: pageHeightMM,
            marginTopMM: marginTopMM,
            marginBottomMM: marginBottomMM,
            marginLeftMM: marginLeftMM,
            marginRightMM: marginRightMM,
            headerLeft: headerLeft,
            headerRight: headerRight,
            footerLeft: footerLeft,
            footerRight: footerRight,
            showPageNumbers: showPageNumbers,
            pageNumberInFooter: pageNumberInFooter
        ))
            </style>
        </head>
        <body>
            <article class="markdown-body">
        \(body)
            </article>
        </body>
        </html>
        """
    }

    /// CSS stylesheet for paginated pages with smart pagination rules.
    /// Accepts optional running header/footer text and page-number configuration.
    private func a4CSS(
        pageWidthMM: Double,
        pageHeightMM: Double,
        marginTopMM: Double,
        marginBottomMM: Double,
        marginLeftMM: Double,
        marginRightMM: Double,
        headerLeft: String,
        headerRight: String,
        footerLeft: String,
        footerRight: String,
        showPageNumbers: Bool,
        pageNumberInFooter: Bool
    ) -> String {
        let hLeftContent  = cssPageContent(text: headerLeft,  includePageNum: false)
        let hRightContent = cssPageContent(text: headerRight, includePageNum: showPageNumbers && !pageNumberInFooter)
        let fLeftContent  = cssPageContent(text: footerLeft,  includePageNum: false)
        let fRightContent = cssPageContent(text: footerRight, includePageNum: showPageNumbers && pageNumberInFooter)

        let hasHeader = !headerLeft.isEmpty || !headerRight.isEmpty || (showPageNumbers && !pageNumberInFooter)
        let hasFooter = !footerLeft.isEmpty || !footerRight.isEmpty || (showPageNumbers && pageNumberInFooter)

        // Reserve 8 mm for each running band that has content so text doesn't overlap.
        let topPaddingMM    = hasHeader ? marginTopMM + 8 : marginTopMM
        let bottomPaddingMM = hasFooter ? marginBottomMM + 8 : marginBottomMM

        let runningBandCSS: String
        if hasHeader || hasFooter {
            var bands = ""
            if hasHeader {
                bands += """
                    @top-left   { content: \(hLeftContent);  font-family: -apple-system, sans-serif; font-size: 9pt; color: #888; }
                    @top-right  { content: \(hRightContent); font-family: -apple-system, sans-serif; font-size: 9pt; color: #888; }
                """
            }
            if hasFooter {
                bands += """
                    @bottom-left  { content: \(fLeftContent);  font-family: -apple-system, sans-serif; font-size: 9pt; color: #888; }
                    @bottom-right { content: \(fRightContent); font-family: -apple-system, sans-serif; font-size: 9pt; color: #888; }
                """
            }
            runningBandCSS = bands
        } else {
            runningBandCSS = ""
        }

        return """
        /* Page Setup */
        @page {
            size: \(String(format: "%.2f", pageWidthMM))mm \(String(format: "%.2f", pageHeightMM))mm;
            \(runningBandCSS)
        }

        * {
            box-sizing: border-box;
        }

        html {
            margin: 0;
            padding: 0;
        }

        body {
            margin: 0;
            padding: 0;
            background: white;
        }

        /* Base container styling */
        .markdown-body {
            width: \(String(format: "%.2f", pageWidthMM))mm;
            max-width: \(String(format: "%.2f", pageWidthMM))mm;
            margin: 0 auto;
            padding: \(String(format: "%.2f", topPaddingMM))mm \(String(format: "%.2f", marginRightMM))mm \(String(format: "%.2f", bottomPaddingMM))mm \(String(format: "%.2f", marginLeftMM))mm;
            background: white;
        }

        @media print {
            html, body {
                width: 100%;
                margin: 0;
                padding: 0;
            }
            /* .markdown-body retains its padding so margins are preserved in the PDF */
        }

        /* Base Markdown Styling */
        .markdown-body {
            font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Helvetica, Arial, sans-serif;
            font-size: 16px;
            line-height: 1.6;
            word-wrap: break-word;
            overflow-wrap: break-word;
            hyphens: auto;
        }

        /* Smart Page Break Rules - DIN A4 */

        /* Headings must never be the last element on a page:
           break-after:avoid keeps the heading together with at least the first
           line of the following block; break-inside:avoid prevents the heading
           itself from being split across pages. */
        .markdown-body h1,
        .markdown-body h2,
        .markdown-body h3,
        .markdown-body h4,
        .markdown-body h5,
        .markdown-body h6 {
            page-break-after: avoid;
            break-after: avoid;
            page-break-inside: avoid;
            break-inside: avoid;
        }

        /* Keep at least 3 lines of a paragraph together at the top/bottom of a
           page (orphans = lines left at bottom, widows = lines carried to next
           page). 3 lines matches the "at least 2–3 lines" requirement and is
           consistent with Pages / Word / Overleaf defaults. */
        .markdown-body p {
            orphans: 3;
            widows: 3;
        }

        /* Keep at least 3 lines of a list item together */
        .markdown-body li {
            orphans: 3;
            widows: 3;
        }

        /* Lists can break between items */
        .markdown-body ul,
        .markdown-body ol {
            page-break-inside: auto;
        }

        /* Keep at least 3 lines of a blockquote together */
        .markdown-body blockquote {
            orphans: 3;
            widows: 3;
        }

        /* Tables can break between rows */
        .markdown-body table {
            page-break-inside: auto;
        }

        .markdown-body tr {
            page-break-inside: avoid;
            page-break-after: auto;
        }

        .markdown-body thead {
            page-break-after: avoid;
        }

        /* Keep at least 3 lines of a code block together */
        .markdown-body pre {
            orphans: 3;
            widows: 3;
            white-space: pre-wrap;
            word-wrap: break-word;
            overflow-wrap: break-word;
            max-width: 100%;
        }

        .markdown-body code {
            white-space: pre-wrap;
            word-wrap: break-word;
            overflow-wrap: break-word;
        }

        /* Images should not be split across pages */
        .markdown-body img {
            page-break-inside: avoid;
            break-inside: avoid;
            max-width: 100%;
        }

        /* Horizontal rules: keep with the content that follows */
        .markdown-body hr {
            page-break-after: avoid;
        }

        /* Typography */
        .markdown-body h1,
        .markdown-body h2,
        .markdown-body h3,
        .markdown-body h4,
        .markdown-body h5,
        .markdown-body h6 {
            margin-top: 24px;
            margin-bottom: 16px;
            font-weight: 600;
            line-height: 1.25;
        }

        .markdown-body h1 {
            font-size: 2em;
            padding-bottom: 0.3em;
            border-bottom: 1px solid;
        }

        .markdown-body h2 {
            font-size: 1.5em;
            padding-bottom: 0.3em;
            border-bottom: 1px solid;
        }

        .markdown-body h3 { font-size: 1.25em; }
        .markdown-body h4 { font-size: 1em; }
        .markdown-body h5 { font-size: 0.875em; }
        .markdown-body h6 { font-size: 0.85em; }

        .markdown-body p {
            margin-top: 0;
            margin-bottom: 16px;
        }

        .markdown-body a {
            text-decoration: none;
        }

        .markdown-body a:hover {
            text-decoration: underline;
        }

        .markdown-body code {
            padding: 0.2em 0.4em;
            margin: 0;
            font-size: 85%;
            border-radius: 6px;
            font-family: "SF Mono", "Menlo", "Monaco", "Courier New", monospace;
            white-space: pre-wrap;
            word-wrap: break-word;
        }

        .markdown-body pre {
            padding: 16px;
            overflow: auto;
            font-size: 85%;
            line-height: 1.45;
            border-radius: 6px;
            margin-bottom: 16px;
        }

        .markdown-body pre code {
            padding: 0;
            margin: 0;
            font-size: 100%;
            background: transparent;
            border: 0;
        }

        .markdown-body blockquote {
            margin: 0 0 16px 0;
            padding: 0 1em;
            border-left: 0.25em solid;
        }

        .markdown-body ul,
        .markdown-body ol {
            margin-top: 0;
            margin-bottom: 16px;
            padding-left: 2em;
        }

        .markdown-body li + li {
            margin-top: 0.25em;
        }

        .markdown-body hr {
            height: 0.25em;
            padding: 0;
            margin: 24px 0;
            border: 0;
            border-radius: 2px;
        }

        .markdown-body table {
            border-spacing: 0;
            border-collapse: collapse;
            margin-bottom: 16px;
            width: auto;
            overflow: auto;
        }

        .markdown-body table th,
        .markdown-body table td {
            padding: 6px 13px;
            border: 1px solid;
        }

        .markdown-body table th {
            font-weight: 600;
        }

        .markdown-body img {
            max-width: 100%;
            height: auto;
            border-radius: 4px;
        }

        .markdown-body del {
            opacity: 0.6;
        }

        .markdown-body .footnotes {
            border-top: 1px solid;
            margin-top: 2em;
            font-size: 0.9em;
        }

        .markdown-body .math { overflow-x: auto; }

        /* Theme Colors */
        \(themeColors)
        """
    }

    /// Theme-specific color styling based on the base renderer's theme.
    private var themeColors: String {
        switch baseRenderer.theme {
        case .light:
            return """
            body { background-color: #ffffff; color: #24292f; }
            .a4-page { background: #ffffff; }
            .markdown-body h1, .markdown-body h2 { border-color: #d0d7de; }
            .markdown-body a { color: #0969da; }
            .markdown-body code { background-color: rgba(175,184,193,0.2); }
            .markdown-body pre { background-color: #f6f8fa; }
            .markdown-body blockquote { color: #656d76; border-color: #d0d7de; }
            .markdown-body hr { background-color: #d0d7de; }
            .markdown-body table th, .markdown-body table td { border-color: #d0d7de; }
            .markdown-body table tr:nth-child(2n) { background-color: #f6f8fa; }
            .markdown-body .footnotes { border-color: #d0d7de; }
            """
        case .dark:
            return """
            body { background-color: #0d1117; color: #e6edf3; }
            .a4-page { background: #0d1117; }
            .markdown-body h1, .markdown-body h2 { border-color: #30363d; }
            .markdown-body a { color: #58a6ff; }
            .markdown-body code { background-color: rgba(110,118,129,0.4); }
            .markdown-body pre { background-color: #161b22; }
            .markdown-body blockquote { color: #8b949e; border-color: #30363d; }
            .markdown-body hr { background-color: #30363d; }
            .markdown-body table th, .markdown-body table td { border-color: #30363d; }
            .markdown-body table tr:nth-child(2n) { background-color: #161b22; }
            .markdown-body .footnotes { border-color: #30363d; }
            """
        case .auto:
            return """
            @media (prefers-color-scheme: light) {
                body { background-color: #ffffff; color: #24292f; }
                .a4-page { background: #ffffff; }
                .markdown-body h1, .markdown-body h2 { border-color: #d0d7de; }
                .markdown-body a { color: #0969da; }
                .markdown-body code { background-color: rgba(175,184,193,0.2); }
                .markdown-body pre { background-color: #f6f8fa; }
                .markdown-body blockquote { color: #656d76; border-color: #d0d7de; }
                .markdown-body hr { background-color: #d0d7de; }
                .markdown-body table th, .markdown-body table td { border-color: #d0d7de; }
                .markdown-body table tr:nth-child(2n) { background-color: #f6f8fa; }
                .markdown-body .footnotes { border-color: #d0d7de; }
            }
            @media (prefers-color-scheme: dark) {
                body { background-color: #0d1117; color: #e6edf3; }
                .a4-page { background: #0d1117; }
                .markdown-body h1, .markdown-body h2 { border-color: #30363d; }
                .markdown-body a { color: #58a6ff; }
                .markdown-body code { background-color: rgba(110,118,129,0.4); }
                .markdown-body pre { background-color: #161b22; }
                .markdown-body blockquote { color: #8b949e; border-color: #30363d; }
                .markdown-body hr { background-color: #30363d; }
                .markdown-body table th, .markdown-body table td { border-color: #30363d; }
                .markdown-body table tr:nth-child(2n) { background-color: #161b22; }
                .markdown-body .footnotes { border-color: #30363d; }
            }
            """
        }
    }
}
