#if canImport(XCTest)
import XCTest
#else
import Foundation
import XCTestShim
#endif
@testable import MarkdownCore

final class HTMLRendererTests: XCTestCase {

    // MARK: - Basic Rendering

    func testRenderProducesCompleteHTMLDocument() {
        let renderer = HTMLRenderer(theme: .light)
        let html = renderer.render(markdown: "# Hello")

        XCTAssertTrue(html.contains("<!DOCTYPE html>"))
        XCTAssertTrue(html.contains("<html"))
        XCTAssertTrue(html.contains("<head>"))
        XCTAssertTrue(html.contains("<body>"))
        XCTAssertTrue(html.contains("</html>"))
        XCTAssertTrue(html.contains("<h1 id=\"hello\">Hello</h1>"))
    }

    func testRenderBodyReturnsFragment() {
        let renderer = HTMLRenderer(theme: .light)
        let html = renderer.renderBody(markdown: "Hello **world**")

        XCTAssertFalse(html.contains("<!DOCTYPE"))
        XCTAssertTrue(html.contains("<p>"))
        XCTAssertTrue(html.contains("<strong>world</strong>"))
    }

    func testRenderFromLatex() {
        let renderer = HTMLRenderer(theme: .light)
        let latex = """
        \\begin{document}
        \\section{Hello}
        \\textbf{world}
        \\end{document}
        """
        let html = renderer.render(latex: latex)

        XCTAssertTrue(html.contains("<h1 id=\"hello\">Hello</h1>"))
        XCTAssertTrue(html.contains("<strong>world</strong>"))
    }

    // MARK: - Themes

    func testLightThemeCSS() {
        let renderer = HTMLRenderer(theme: .light)
        let html = renderer.render(markdown: "test")

        XCTAssertTrue(html.contains("background-color: #ffffff"))
        XCTAssertTrue(html.contains("color: #24292f"))
    }

    func testDarkThemeCSS() {
        let renderer = HTMLRenderer(theme: .dark)
        let html = renderer.render(markdown: "test")

        XCTAssertTrue(html.contains("background-color: #0d1117"))
        XCTAssertTrue(html.contains("color: #e6edf3"))
    }

    func testAutoThemeCSS() {
        let renderer = HTMLRenderer(theme: .auto)
        let html = renderer.render(markdown: "test")

        XCTAssertTrue(html.contains("prefers-color-scheme: light"))
        XCTAssertTrue(html.contains("prefers-color-scheme: dark"))
    }

    // MARK: - CSS Content

    func testCSSContainsMarkdownBodyStyles() {
        let renderer = HTMLRenderer(theme: .light)
        let css = renderer.css

        XCTAssertTrue(css.contains(".markdown-body"))
        XCTAssertTrue(css.contains("font-family"))
        XCTAssertTrue(css.contains("max-width"))
    }

    func testCSSContainsCodeStyles() {
        let renderer = HTMLRenderer(theme: .light)
        let css = renderer.css

        XCTAssertTrue(css.contains("code"))
        XCTAssertTrue(css.contains("pre"))
        XCTAssertTrue(css.contains("monospace"))
    }

    func testCSSContainsTableStyles() {
        let renderer = HTMLRenderer(theme: .light)
        let css = renderer.css

        XCTAssertTrue(css.contains("table"))
        XCTAssertTrue(css.contains("border-collapse"))
    }

    // MARK: - HTML Document Structure

    func testHTMLDocumentHasCharsetMeta() {
        let renderer = HTMLRenderer(theme: .light)
        let html = renderer.render(markdown: "test")

        XCTAssertTrue(html.contains("charset=\"UTF-8\""))
    }

    func testHTMLDocumentHasArticleWrapper() {
        let renderer = HTMLRenderer(theme: .light)
        let html = renderer.render(markdown: "test")

        XCTAssertTrue(html.contains("<article class=\"markdown-body\">"))
        XCTAssertTrue(html.contains("</article>"))
    }

    // MARK: - Theme Enumeration

    func testAllThemeCases() {
        let themes = HTMLRenderer.Theme.allCases
        XCTAssertEqual(themes.count, 3)
        XCTAssertTrue(themes.contains(.light))
        XCTAssertTrue(themes.contains(.dark))
        XCTAssertTrue(themes.contains(.auto))
    }

    // MARK: - Rendering Complex Content

    func testRenderComplexMarkdown() {
        let markdown = """
        # Title

        Some **bold** and *italic* text.

        ```swift
        print("Hello")
        ```

        - Item 1
        - Item 2
        """

        let renderer = HTMLRenderer(theme: .light)
        let html = renderer.render(markdown: markdown)

        XCTAssertTrue(html.contains("<h1 id=\"title\">Title</h1>"))
        XCTAssertTrue(html.contains("<strong>bold</strong>"))
        XCTAssertTrue(html.contains("<em>italic</em>"))
        XCTAssertTrue(html.contains("<pre><code"))
        XCTAssertTrue(html.contains("<ul>"))
        XCTAssertTrue(html.contains("<li>Item 1</li>"))
    }

    // MARK: - Default Theme

    func testDefaultThemeIsAuto() {
        let renderer = HTMLRenderer()
        XCTAssertEqual(renderer.theme, .auto)
    }

    // MARK: - Phase 4 new tests

    func testMainWrapper() {
        let renderer = HTMLRenderer()
        let html = renderer.render(markdown: "Hello")
        XCTAssertTrue(html.contains("<main>"))
        XCTAssertTrue(html.contains("</main>"))
    }

    func testMathJaxInjected() {
        let renderer = HTMLRenderer(mathRendering: .mathjax)
        let html = renderer.render(markdown: "Hello")
        XCTAssertTrue(html.contains("MathJax") || html.contains("mathjax"))
    }

    func testKaTeXInjected() {
        let renderer = HTMLRenderer(mathRendering: .katex)
        let html = renderer.render(markdown: "Hello")
        XCTAssertTrue(html.contains("katex"))
    }

    func testNoMathScript() {
        let renderer = HTMLRenderer(mathRendering: .none)
        let html = renderer.render(markdown: "Hello")
        XCTAssertFalse(html.contains("MathJax"))
        XCTAssertFalse(html.contains("katex"))
    }

    func testMathJaxUsesFullTeXComponent() {
        let renderer = HTMLRenderer(mathRendering: .mathjax)
        let html = renderer.render(markdown: "Hello")
        // The full component bundles every LaTeX/AMS package for Overleaf-grade coverage.
        XCTAssertTrue(html.contains("tex-chtml-full"))
        XCTAssertTrue(html.contains("mhchem"))
        XCTAssertTrue(html.contains("physics"))
    }

    func testMathInjectedInPagedDocument() {
        let renderer = HTMLRenderer(mathRendering: .mathjax)
        let html = renderer.renderWithPages(markdown: "$x^2$")
        XCTAssertTrue(html.contains("tex-chtml-full"))
    }

    func testMathInjectedInA4Document() {
        let renderer = A4HTMLRenderer()
        let html = renderer.renderA4(markdown: "$x^2$")
        XCTAssertTrue(html.contains("MathJax") || html.contains("mathjax"))
    }

    func testHighlightJSInjected() {
        let renderer = HTMLRenderer(codeHighlighting: true)
        let html = renderer.render(markdown: "Hello")
        XCTAssertTrue(html.contains("highlight.js") || html.contains("hljs"))
    }

    func testNoHighlightJS() {
        let renderer = HTMLRenderer(codeHighlighting: false)
        let html = renderer.render(markdown: "Hello")
        XCTAssertFalse(html.contains("hljs.highlightAll()"))
    }

    func testCSSVariablesPresent() {
        let renderer = HTMLRenderer(theme: .light)
        let css = renderer.css
        XCTAssertTrue(css.contains("--md-bg") || css.contains(":root"))
    }

    func testAdmonitionCSS() {
        let renderer = HTMLRenderer()
        let css = renderer.css
        XCTAssertTrue(css.contains("admonition"))
    }
}
