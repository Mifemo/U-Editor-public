import Foundation

/// Renders Markdown content as a complete HTML document with styling.
public struct HTMLRenderer {

    /// Style theme for the rendered HTML.
    public enum Theme: String, CaseIterable {
        case light
        case dark
        case auto
    }

    /// Math rendering engine to inject.
    public enum MathRendering {
        case mathjax
        case katex
        case none
    }

    public let theme: Theme
    public let mathRendering: MathRendering
    public let codeHighlighting: Bool

    public init(theme: Theme = .auto, mathRendering: MathRendering = .mathjax, codeHighlighting: Bool = true) {
        self.theme = theme
        self.mathRendering = mathRendering
        self.codeHighlighting = codeHighlighting
    }

    /// Render Markdown text as a complete HTML document.
    ///
    /// - Parameter markdown: The Markdown source text.
    /// - Returns: A complete HTML document string.
    public func render(markdown: String) -> String {
        let parser = MarkdownParser()
        let bodyHTML = parser.parse(markdown)
        return wrapInHTMLDocument(body: bodyHTML)
    }

    /// Render LaTeX text as a complete HTML document.
    ///
    /// - Parameter latex: The LaTeX source text.
    /// - Returns: A complete HTML document string.
    public func render(latex: String) -> String {
        let latexParser = LaTeXParser()
        let markdown = latexParser.convertToMarkdown(latex)
        return render(markdown: markdown)
    }

    /// Render a raw HTML document (or fragment) for native display.
    ///
    /// If the input string is already a self-contained HTML document
    /// (`<!DOCTYPE …>` or `<html …>` at the top level), it is returned
    /// unchanged so that the document's own styles and scripts are preserved.
    /// Plain HTML fragments are wrapped in a minimal styled document.
    ///
    /// - Parameter html: The raw HTML content.
    /// - Returns: A complete HTML document string.
    public func render(html: String) -> String {
        let trimmed = html.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed.hasPrefix("<!doctype") || trimmed.hasPrefix("<html") {
            return html
        }
        return wrapInHTMLDocument(body: html)
    }

    /// Render Markdown text and return only the body HTML (no document wrapper).
    ///
    /// - Parameter markdown: The Markdown source text.
    /// - Returns: An HTML fragment string.
    public func renderBody(markdown: String) -> String {
        let parser = MarkdownParser()
        return parser.parse(markdown)
    }

    /// Render LaTeX text and return only the body HTML (no document wrapper).
    ///
    /// - Parameter latex: The LaTeX source text.
    /// - Returns: An HTML fragment string.
    public func renderBody(latex: String) -> String {
        let latexParser = LaTeXParser()
        let markdown = latexParser.convertToMarkdown(latex)
        return renderBody(markdown: markdown)
    }

    /// Render Markdown text as a paginated HTML document with page cards on a gray canvas.
    ///
    /// - Parameters:
    ///   - markdown: The Markdown source text.
    ///   - pageWidthMM: Page width in millimetres (default: 210 mm for A4).
    ///   - pageHeightMM: Page height in millimetres (default: 297 mm for A4).
    ///   - marginTopMM: Top content margin in millimetres (default: 25.4 mm ≈ 72 pt).
    ///   - marginBottomMM: Bottom content margin in millimetres (default: 25.4 mm ≈ 72 pt).
    ///   - marginLeftMM: Left content margin in millimetres (default: 25.4 mm ≈ 72 pt).
    ///   - marginRightMM: Right content margin in millimetres (default: 25.4 mm ≈ 72 pt).
    ///   - headerLeft: Text to display in the left side of the page header.
    ///   - headerRight: Text to display in the right side of the page header.
    ///   - footerLeft: Text to display in the left side of the page footer.
    ///   - footerRight: Text to display in the right side of the page footer.
    ///   - showPageNumbers: Whether to show page numbers.
    ///   - pageNumberInFooter: When `true` the page number appears in the footer; otherwise in the header.
    /// - Returns: A complete HTML document string with page-card styling.
    public func renderWithPages(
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
        let body = renderBody(markdown: markdown)
        return wrapInPagedHTMLDocument(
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

    /// Render LaTeX text as a paginated HTML document with page cards on a gray canvas.
    ///
    /// - Parameters:
    ///   - latex: The LaTeX source text.
    ///   - pageWidthMM: Page width in millimetres (default: 210 mm for A4).
    ///   - pageHeightMM: Page height in millimetres (default: 297 mm for A4).
    ///   - marginTopMM: Top content margin in millimetres (default: 25.4 mm ≈ 72 pt).
    ///   - marginBottomMM: Bottom content margin in millimetres (default: 25.4 mm ≈ 72 pt).
    ///   - marginLeftMM: Left content margin in millimetres (default: 25.4 mm ≈ 72 pt).
    ///   - marginRightMM: Right content margin in millimetres (default: 25.4 mm ≈ 72 pt).
    ///   - headerLeft: Text to display in the left side of the page header.
    ///   - headerRight: Text to display in the right side of the page header.
    ///   - footerLeft: Text to display in the left side of the page footer.
    ///   - footerRight: Text to display in the right side of the page footer.
    ///   - showPageNumbers: Whether to show page numbers.
    ///   - pageNumberInFooter: When `true` the page number appears in the footer; otherwise in the header.
    /// - Returns: A complete HTML document string with page-card styling.
    public func renderWithPages(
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
        let body = renderBody(latex: latex)
        return wrapInPagedHTMLDocument(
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

    /// Escape a string for safe embedding as a JavaScript string literal (single-quoted).
    private func escapeJSString(_ value: String) -> String {
        return value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: "")
            // "</script>" in a header would end the script element; U+2028/2029 end older JS string literals.
            .replacingOccurrences(of: "<", with: "\\x3C")
            .replacingOccurrences(of: "\u{2028}", with: " ")
            .replacingOccurrences(of: "\u{2029}", with: " ")
    }

    /// Wrap body HTML in a paged document – multiple page cards on a gray canvas background.
    ///
    /// All body content is first rendered into a hidden sizing container; a small
    /// JavaScript snippet then measures each block element's height and distributes
    /// them across individual `.page-card` divs so the preview mirrors a printed
    /// document with real page breaks.  Optional header and footer text is shown at
    /// the top/bottom of each page card.
    public func wrapInPagedHTMLDocument(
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
        let hasHeader = !headerLeft.isEmpty
            || !headerRight.isEmpty
            || (showPageNumbers && !pageNumberInFooter)
        let hasFooter = !footerLeft.isEmpty
            || !footerRight.isEmpty
            || (showPageNumbers && pageNumberInFooter)
        let mathHead = mathHeadHTML()
        let hlHead = codeHighlighting ? highlightJSHTML() : ""
        return """
        <!DOCTYPE html>
        <html lang="en">
        <head>
            <meta charset="UTF-8">
            <meta name="viewport" content="width=device-width, initial-scale=1.0">
            <title>Markdown Preview</title>
        \(hlHead)\(mathHead)
            <style>
        \(pagedCSS(
            pageWidthMM: pageWidthMM,
            pageHeightMM: pageHeightMM,
            marginTopMM: marginTopMM,
            marginBottomMM: marginBottomMM,
            marginLeftMM: marginLeftMM,
            marginRightMM: marginRightMM,
            hasHeader: hasHeader,
            hasFooter: hasFooter
        ))
            </style>
        </head>
        <body>
            <!-- Hidden sizer: content rendered here so we can measure element heights -->
            <div id="md-sizer" class="markdown-body" aria-hidden="true">
        \(body)
            </div>
            <!-- Pages are injected here by the script below -->
            <div class="page-canvas" id="page-canvas"></div>
            <script>
        \(paginationScript(
            pageHeightMM: pageHeightMM,
            marginTopMM: marginTopMM,
            marginBottomMM: marginBottomMM,
            headerLeft: escapeJSString(headerLeft),
            headerRight: escapeJSString(headerRight),
            footerLeft: escapeJSString(footerLeft),
            footerRight: escapeJSString(footerRight),
            showPageNumbers: showPageNumbers,
            pageNumberInFooter: pageNumberInFooter,
            hasHeader: hasHeader,
            hasFooter: hasFooter
        ))
            </script>
        </body>
        </html>
        """
    }

    /// JavaScript that distributes block elements from the hidden sizer into
    /// page-card divs, creating one new card whenever the accumulated
    /// height of elements would exceed the page content area.
    /// Optional header and footer bands are appended to each card.
    private func paginationScript(
        pageHeightMM: Double,
        marginTopMM: Double,
        marginBottomMM: Double,
        headerLeft: String,
        headerRight: String,
        footerLeft: String,
        footerRight: String,
        showPageNumbers: Bool,
        pageNumberInFooter: Bool,
        hasHeader: Bool,
        hasFooter: Bool
    ) -> String {
        let showPageNumJS = showPageNumbers ? "true" : "false"
        let pageNumInFooterJS = pageNumberInFooter ? "true" : "false"
        let hasHeaderJS = hasHeader ? "true" : "false"
        let hasFooterJS = hasFooter ? "true" : "false"
        return """
        (function () {
          function runPagination() {
            // 1 mm ≈ 3.7795 px at the CSS reference pixel density (96 dpi).
            var MM              = 3.7795;
            var MIN_ELEM_HEIGHT = 1;        // guard against zero-height elements
            var pageH           = Math.round(\(pageHeightMM) * MM);
            var marginT         = Math.round(\(marginTopMM)    * MM);
            var marginB         = Math.round(\(marginBottomMM) * MM);
            var headerBandH     = \(hasHeader ? "Math.round(6 * MM)" : "0");
            var footerBandH     = \(hasFooter ? "Math.round(6 * MM)" : "0");
            var contentH        = pageH - marginT - marginB - headerBandH - footerBandH;

            var headerLeft  = '\(headerLeft)';
            var headerRight = '\(headerRight)';
            var footerLeft  = '\(footerLeft)';
            var footerRight = '\(footerRight)';
            var showPageNumbers  = \(showPageNumJS);
            var pageNumInFooter  = \(pageNumInFooterJS);
            var hasHeader = \(hasHeaderJS);
            var hasFooter = \(hasFooterJS);

            var sizer  = document.getElementById('md-sizer');
            var canvas = document.getElementById('page-canvas');
            if (!sizer || !canvas) return;

            var pageCount = 0;
            var PAGE_NUM_SEPARATOR = '  ';  // space before page number in running bands

            function makeRunningBand(className, leftText, rightText) {
                var band = document.createElement('div');
                band.className = className;
                var left = document.createElement('span');
                left.className = className + '-left';
                left.textContent = leftText;
                var right = document.createElement('span');
                right.className = className + '-right';
                right.textContent = rightText;
                band.appendChild(left);
                band.appendChild(right);
                return band;
            }

            function newPage() {
                pageCount++;
                var pn = pageCount;

                var card = document.createElement('div');
                card.className = 'page-card';

                if (hasHeader) {
                    var hLeft  = headerLeft;
                    var hRight = headerRight;
                    if (showPageNumbers && !pageNumInFooter) {
                        hRight = hRight ? hRight + PAGE_NUM_SEPARATOR + pn : String(pn);
                    }
                    card.appendChild(makeRunningBand('page-header', hLeft, hRight));
                }

                var article = document.createElement('article');
                article.className = 'markdown-body';
                card.appendChild(article);

                if (hasFooter) {
                    var fLeft  = footerLeft;
                    var fRight = footerRight;
                    if (showPageNumbers && pageNumInFooter) {
                        fRight = fRight ? fRight + PAGE_NUM_SEPARATOR + pn : String(pn);
                    }
                    card.appendChild(makeRunningBand('page-footer', fLeft, fRight));
                }

                canvas.appendChild(card);
                return article;
            }

            var currentArticle = newPage();
            var currentH       = 0;

            // Snapshot the children array before mutating the DOM.
            var children = Array.prototype.slice.call(sizer.children);
            for (var i = 0; i < children.length; i++) {
                var child  = children[i];
                var rect   = child.getBoundingClientRect();
                var style  = window.getComputedStyle(child);
                var elH    = rect.height
                           + (parseFloat(style.marginTop)    || 0)
                           + (parseFloat(style.marginBottom) || 0);

                if (elH < MIN_ELEM_HEIGHT) elH = MIN_ELEM_HEIGHT;

                if (currentH + elH > contentH && currentH > 0) {
                    currentArticle = newPage();
                    currentH       = 0;
                }
                currentArticle.appendChild(child);
                currentH += elH;
            }

            // Remove the now-empty sizer element.
            sizer.parentNode.removeChild(sizer);

            // Guarantee at least one visible page.
            if (canvas.children.length === 0) { newPage(); }
          }

          // Defer pagination until MathJax (if present) has finished typesetting,
          // so each block's measured height already accounts for rendered formulas.
          function start() {
            if (window.MathJax && MathJax.startup && MathJax.startup.promise) {
              MathJax.startup.promise.then(runPagination).catch(runPagination);
            } else {
              runPagination();
            }
          }
          // DOMContentLoaded fires when the HTML is parsed; waiting for 'load' here
          // can hang indefinitely if any external resource (MathJax, highlight.js) is
          // slow or blocked, leaving the preview completely blank.
          if (document.readyState === 'loading') {
            document.addEventListener('DOMContentLoaded', start);
          } else {
            start();
          }
        })();
        """
    }

    /// CSS for the paged preview – page card on a gray canvas, adapts to system theme.
    private func pagedCSS(
        pageWidthMM: Double,
        pageHeightMM: Double,
        marginTopMM: Double,
        marginBottomMM: Double,
        marginLeftMM: Double,
        marginRightMM: Double,
        hasHeader: Bool,
        hasFooter: Bool
    ) -> String {
        let contentWidthMM = pageWidthMM - marginLeftMM - marginRightMM
        let runningBandCSS = """
        .page-card {
            position: relative;
            display: flex;
            flex-direction: column;
        }
        .page-header, .page-footer {
            display: flex;
            justify-content: space-between;
            align-items: center;
            font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Helvetica, Arial, sans-serif;
            font-size: 9pt;
            color: #888;
            flex-shrink: 0;
            padding: 0 0 4px 0;
        }
        .page-header {
            border-bottom: 0.5px solid #ccc;
            margin-bottom: 8px;
        }
        .page-footer {
            border-top: 0.5px solid #ccc;
            margin-top: 8px;
            padding: 4px 0 0 0;
        }
        .page-header-left, .page-footer-left { text-align: left; }
        .page-header-right, .page-footer-right { text-align: right; }
        .markdown-body {
            flex: 1;
            padding: 0;
        }
        """
        return """
        \(css)
        body {
            margin: 0;
            padding: 0;
        }
        /* Hidden sizer – kept in the render tree so getBoundingClientRect() works */
        #md-sizer {
            position: absolute;
            left: -9999px;
            top: 0;
            width: \(String(format: "%.2f", contentWidthMM))mm;
            visibility: hidden;
            pointer-events: none;
        }
        .page-canvas {
            min-height: 100vh;
            padding: 24px 0;
        }
        .page-card {
            width: \(String(format: "%.2f", pageWidthMM))mm;
            min-height: \(String(format: "%.2f", pageHeightMM))mm;
            margin: 0 auto 24px auto;
            padding: \(String(format: "%.2f", marginTopMM))mm \(String(format: "%.2f", marginRightMM))mm \(String(format: "%.2f", marginBottomMM))mm \(String(format: "%.2f", marginLeftMM))mm;
            border-radius: 2px;
        }
        .page-card + .page-card {
            margin-top: 0;
        }
        \(runningBandCSS)
        @media print {
            body { background: white !important; }
            .page-canvas { background: white !important; padding: 0 !important; }
            .page-card {
                box-shadow: none !important;
                border-radius: 0 !important;
                margin: 0 auto !important;
                page-break-after: always;
                break-after: page;
            }
            .page-card:last-child {
                page-break-after: auto;
                break-after: auto;
            }
        }
        \(pagedThemeExtras)
        """
    }

    /// Theme-specific overrides for the paged layout.
    private var pagedThemeExtras: String {
        switch theme {
        case .light:
            return """
            .page-canvas { background-color: #d0d0d0; }
            .page-card { background: #ffffff; box-shadow: 0 2px 8px rgba(0,0,0,0.20); }
            """
        case .dark:
            return """
            .page-canvas { background-color: #1e1e1e; }
            .page-card { background: #2d2d2d; box-shadow: 0 2px 10px rgba(0,0,0,0.50); }
            """
        case .auto:
            return """
            @media (prefers-color-scheme: light) {
                .page-canvas { background-color: #d0d0d0; }
                .page-card { background: #ffffff; box-shadow: 0 2px 8px rgba(0,0,0,0.20); }
            }
            @media (prefers-color-scheme: dark) {
                .page-canvas { background-color: #1e1e1e; }
                .page-card { background: #2d2d2d; box-shadow: 0 2px 10px rgba(0,0,0,0.50); }
            }
            """
        }
    }

    /// Wrap body HTML in a complete HTML document with CSS styling.
    public func wrapInHTMLDocument(body: String) -> String {
        let mathHead = mathHeadHTML()
        let hlHead = codeHighlighting ? highlightJSHTML() : ""
        return """
        <!DOCTYPE html>
        <html lang="en">
        <head>
            <meta charset="UTF-8">
            <meta name="viewport" content="width=device-width, initial-scale=1.0">
            <title>Markdown Preview</title>
            <style>
        \(css)
            </style>
        \(hlHead)\(mathHead)</head>
        <body>
            <main>
            <article class="markdown-body">
        \(body)
            </article>
            </main>
        </body>
        </html>
        """
    }

    /// HTML `<head>` fragment that loads and configures the selected math engine.
    ///
    /// For MathJax this loads the **full** TeX component (`tex-chtml-full.js`) and
    /// force-enables every bundled LaTeX/AMS package, so the preview can render the
    /// same breadth of mathematics as a real LaTeX/Overleaf compile — AMS
    /// environments, `mhchem`, `physics`, `cancel`, `braket`, `mathtools`, colour,
    /// embedded HTML, text-mode macros, arbitrary `\unicode{…}`, and more — with
    /// automatic equation numbering and graceful inline error reporting instead of
    /// silent failures.
    func mathHeadHTML() -> String {
        switch mathRendering {
        case .mathjax:
            return """
                <script>
                window.MathJax = {
                  loader: {
                    load: ['[tex]/mhchem', '[tex]/physics', '[tex]/color', '[tex]/cancel',
                           '[tex]/braket', '[tex]/cases', '[tex]/mathtools', '[tex]/boldsymbol',
                           '[tex]/enclose', '[tex]/bbox', '[tex]/extpfeil', '[tex]/gensymb',
                           '[tex]/html', '[tex]/textmacros', '[tex]/unicode', '[tex]/verb',
                           '[tex]/amscd', '[tex]/centernot', '[tex]/textcomp']
                  },
                  tex: {
                    inlineMath:   [['\\\\(', '\\\\)'], ['$', '$']],
                    displayMath:  [['\\\\[', '\\\\]'], ['$$', '$$']],
                    processEscapes: true,
                    processEnvironments: true,
                    processRefs: true,
                    tags: 'ams',
                    tagSide: 'right',
                    packages: { '[+]': ['ams', 'mhchem', 'physics', 'color', 'cancel',
                                        'braket', 'cases', 'mathtools', 'boldsymbol', 'enclose',
                                        'bbox', 'extpfeil', 'gensymb', 'html', 'textmacros',
                                        'unicode', 'verb', 'amscd', 'centernot', 'newcommand',
                                        'configmacros', 'noundefined', 'autoload', 'require',
                                        'textcomp'] },
                    macros: {
                      RR: '\\\\mathbb{R}', NN: '\\\\mathbb{N}', ZZ: '\\\\mathbb{Z}',
                      QQ: '\\\\mathbb{Q}', CC: '\\\\mathbb{C}', PP: '\\\\mathbb{P}',
                      EE: '\\\\mathbb{E}', diff: '\\\\mathrm{d}', eps: '\\\\varepsilon'
                    }
                  },
                  options: {
                    enableMenu: true,
                    menuOptions: { settings: { zoom: 'Click' } },
                    ignoreHtmlClass: 'tex2jax_ignore|no-mathjax',
                    processHtmlClass: 'tex2jax_process'
                  },
                  chtml: { displayAlign: 'center', scale: 1, mtextInheritFont: true },
                  startup: {
                    typeset: true,
                    ready: function () {
                      MathJax.startup.defaultReady();
                      MathJax.startup.promise.catch(function (e) {
                        console.warn('MathJax typeset error:', e);
                      });
                    }
                  }
                };
                </script>
                <script id="MathJax-script" async
                        src="https://cdn.jsdelivr.net/npm/mathjax@3/es5/tex-chtml-full.js"></script>
            """
        case .katex:
            return """
                <link rel="stylesheet" href="https://cdn.jsdelivr.net/npm/katex@0.16.9/dist/katex.min.css">
                <script defer src="https://cdn.jsdelivr.net/npm/katex@0.16.9/dist/katex.min.js"></script>
                <script defer src="https://cdn.jsdelivr.net/npm/katex@0.16.9/dist/contrib/mhchem.min.js"></script>
                <script defer src="https://cdn.jsdelivr.net/npm/katex@0.16.9/dist/contrib/auto-render.min.js"
                        onload="renderMathInElement(document.body, {
                          delimiters: [
                            {left: '$$', right: '$$', display: true},
                            {left: '\\\\[', right: '\\\\]', display: true},
                            {left: '$', right: '$', display: false},
                            {left: '\\\\(', right: '\\\\)', display: false}
                          ],
                          throwOnError: false,
                          strict: false,
                          trust: true
                        });"></script>
            """
        case .none:
            return ""
        }
    }

    private func highlightJSHTML() -> String {
        return """
            <link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/highlight.js/11.9.0/styles/github.min.css" media="(prefers-color-scheme: light)">
            <link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/highlight.js/11.9.0/styles/github-dark.min.css" media="(prefers-color-scheme: dark)">
            <script src="https://cdnjs.cloudflare.com/ajax/libs/highlight.js/11.9.0/highlight.min.js"></script>
            <script>hljs.highlightAll();</script>
        """
    }

    /// CSS stylesheet for the rendered HTML, based on the selected theme.
    public var css: String {
        switch theme {
        case .light:
            return Self.lightCSS
        case .dark:
            return Self.darkCSS
        case .auto:
            return Self.autoCSS
        }
    }

    // MARK: - CSS Definitions

    static let baseCSS = """
        :root {
            --md-bg: #ffffff;
            --md-text: #24292f;
            --md-border: #d0d7de;
            --md-link: #0969da;
            --md-code-bg: rgba(175,184,193,0.2);
            --md-pre-bg: #f6f8fa;
            --md-blockquote: #656d76;
            --md-hr: #d0d7de;
            --md-table-stripe: #f6f8fa;
        }
        * {
            box-sizing: border-box;
        }
        .markdown-body {
            font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Helvetica, Arial,
                "Apple Color Emoji", "Segoe UI Emoji",
                /* Broad script fallbacks so every language renders, not just Latin: */
                "PingFang SC", "PingFang TC", "Hiragino Sans", "Hiragino Kaku Gothic ProN",
                "Apple SD Gothic Neo", "Heiti SC", "Songti SC", "Microsoft YaHei",
                "Noto Sans", "Noto Sans CJK SC", "Noto Sans CJK TC", "Noto Sans CJK JP",
                "Noto Sans CJK KR", "Noto Sans Arabic", "Geeza Pro", "Noto Sans Hebrew",
                "Noto Sans Devanagari", "Kohinoor Devanagari", "Noto Sans Thai", "Thonburi",
                "Noto Color Emoji", sans-serif;
            font-size: 16px;
            line-height: 1.6;
            max-width: 880px;
            margin: 0 auto;
            padding: 32px;
            word-wrap: break-word;
            text-rendering: optimizeLegibility;
            -webkit-font-feature-settings: "kern", "liga", "calt";
            font-feature-settings: "kern", "liga", "calt";
            -webkit-font-smoothing: antialiased;
        }
        /* Right-to-left scripts (Arabic, Hebrew, …) flow correctly when tagged. */
        .markdown-body :lang(ar), .markdown-body :lang(he),
        .markdown-body :lang(fa), .markdown-body :lang(ur) { direction: rtl; }
        .markdown-body [dir="rtl"] { direction: rtl; text-align: right; }
        .markdown-body h1, .markdown-body h2, .markdown-body h3,
        .markdown-body h4, .markdown-body h5, .markdown-body h6 {
            margin-top: 24px;
            margin-bottom: 16px;
            font-weight: 600;
            line-height: 1.25;
        }
        .markdown-body h1 { font-size: 2em; padding-bottom: 0.3em; border-bottom: 1px solid var(--md-border); }
        .markdown-body h2 { font-size: 1.5em; padding-bottom: 0.3em; border-bottom: 1px solid var(--md-border); }
        .markdown-body h3 { font-size: 1.25em; }
        .markdown-body h4 { font-size: 1em; }
        .markdown-body h5 { font-size: 0.875em; }
        .markdown-body h6 { font-size: 0.85em; }
        .markdown-body p { margin-top: 0; margin-bottom: 16px; }
        .markdown-body a { text-decoration: none; color: var(--md-link); }
        .markdown-body a:hover { text-decoration: underline; }
        .markdown-body code {
            padding: 0.2em 0.4em;
            margin: 0;
            font-size: 85%;
            border-radius: 6px;
            font-family: "SF Mono", "Menlo", "Monaco", "Courier New", monospace;
            background-color: var(--md-code-bg);
        }
        .markdown-body pre {
            padding: 16px;
            overflow: auto;
            font-size: 85%;
            line-height: 1.45;
            border-radius: 6px;
            margin-bottom: 16px;
            background-color: var(--md-pre-bg);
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
            border-left: 0.25em solid var(--md-border);
            color: var(--md-blockquote);
        }
        .markdown-body ul, .markdown-body ol {
            margin-top: 0;
            margin-bottom: 16px;
            padding-left: 2em;
        }
        .markdown-body li + li { margin-top: 0.25em; }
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
        .markdown-body table th, .markdown-body table td {
            padding: 6px 13px;
            border: 1px solid var(--md-border);
        }
        .markdown-body table th { font-weight: 600; }
        .markdown-body table tr:nth-child(2n) { background-color: var(--md-table-stripe); }
        .markdown-body img {
            max-width: 100%;
            height: auto;
            border-radius: 4px;
        }
        .markdown-body del { opacity: 0.6; }
        .markdown-body figure { margin: 1em 0; text-align: center; }
        .markdown-body figcaption { font-size: 0.9em; color: var(--md-blockquote); margin-top: 0.5em; }
        .markdown-body mark { background: #fff3b0; padding: 0.1em 0.2em; border-radius: 3px; }
        .markdown-body abbr { text-decoration: underline dotted; cursor: help; }
        .markdown-body .math { overflow-x: auto; }
        .markdown-body .footnotes { border-top: 1px solid var(--md-border); margin-top: 2em; font-size: 0.9em; }
        .markdown-body dl dt { font-weight: bold; }
        .markdown-body dl dd { margin-left: 1.5em; margin-bottom: 0.5em; }
        .admonition { border-left: 4px solid; padding: 0.5em 1em; margin: 1em 0; border-radius: 4px; }
        .admonition-title { font-weight: bold; margin-bottom: 0.25em; }
        .admonition-note { border-color: #0969da; background: rgba(9,105,218,0.1); }
        .admonition-tip { border-color: #2da44e; background: rgba(45,164,78,0.1); }
        .admonition-warning { border-color: #d29922; background: rgba(210,153,34,0.1); }
        .admonition-important { border-color: #8957e5; background: rgba(137,87,229,0.1); }
        .admonition-caution { border-color: #cf222e; background: rgba(207,34,46,0.1); }
    """

    static let lightCSS = """
        \(baseCSS)
        body { background-color: #ffffff; color: #24292f; }
        .markdown-body hr { background-color: #d0d7de; }
    """

    static let darkCSS = """
        \(baseCSS)
        :root {
            --md-bg: #0d1117; --md-text: #e6edf3; --md-border: #30363d;
            --md-link: #58a6ff; --md-code-bg: rgba(110,118,129,0.4);
            --md-pre-bg: #161b22; --md-blockquote: #8b949e; --md-hr: #30363d;
            --md-table-stripe: #161b22;
        }
        body { background-color: #0d1117; color: #e6edf3; }
        .markdown-body hr { background-color: #30363d; }
    """

    static let autoCSS = """
        \(baseCSS)
        @media (prefers-color-scheme: light) {
            :root {
                --md-bg: #ffffff; --md-text: #24292f; --md-border: #d0d7de;
                --md-link: #0969da; --md-code-bg: rgba(175,184,193,0.2);
                --md-pre-bg: #f6f8fa; --md-blockquote: #656d76; --md-hr: #d0d7de;
                --md-table-stripe: #f6f8fa;
            }
            body { background-color: #ffffff; color: #24292f; }
            .markdown-body hr { background-color: #d0d7de; }
        }
        @media (prefers-color-scheme: dark) {
            :root {
                --md-bg: #0d1117; --md-text: #e6edf3; --md-border: #30363d;
                --md-link: #58a6ff; --md-code-bg: rgba(110,118,129,0.4);
                --md-pre-bg: #161b22; --md-blockquote: #8b949e; --md-hr: #30363d;
                --md-table-stripe: #161b22;
            }
            body { background-color: #0d1117; color: #e6edf3; }
            .markdown-body hr { background-color: #30363d; }
        }
    """
}
