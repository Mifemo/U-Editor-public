import XCTest
@testable import UEditorKit

final class PreviewRendererTests: XCTestCase {
    private func nonce(in html: String) -> String? {
        guard let start = html.range(of: "'nonce-"),
              let end = html.range(of: "'", range: start.upperBound..<html.endIndex) else { return nil }
        return String(html[start.upperBound..<end.lowerBound])
    }

    func testMarkdownGetsPolicyAndOnlyTemplateScriptsRun() throws {
        let html = PreviewRenderer.document(text: "# Title\n\n<script>alert(1)</script>\n", languageId: "markdown",
                                            options: PreviewRenderer.Options())
        XCTAssertTrue(html.contains("Content-Security-Policy"))
        XCTAssertTrue(html.contains("<h1"))
        let nonce = try XCTUnwrap(self.nonce(in: html))
        XCTAssertTrue(html.contains("<script nonce=\"\(nonce)\""), "template scripts carry the nonce")
        XCTAssertFalse(html.contains("<script nonce=\"\(nonce)\">alert(1)"), "document scripts must not")
    }

    func testCalculationResultsAppearWhenEnabled() {
        let calc = CalcOptions(enabled: true, inline: true, blocks: true, tables: true, fractionDigits: 2)
        let on = PreviewRenderer.document(text: "Sum: 1 + 2 =\n", languageId: "md",
                                          options: PreviewRenderer.Options(calc: calc))
        XCTAssertTrue(on.contains("<strong>3</strong>"))
        let off = PreviewRenderer.document(text: "Sum: 1 + 2 =\n", languageId: "md", options: PreviewRenderer.Options())
        XCTAssertFalse(off.contains("<strong>3</strong>"))
    }

    func testPagesLayout() {
        var options = PreviewRenderer.Options()
        options.pages = PreviewRenderer.PageLayout()
        let html = PreviewRenderer.document(text: "# Paged\n", languageId: "markdown", options: options)
        XCTAssertTrue(html.contains("page-canvas"))
    }

    func testHTMLKeepsMarkupButBlocksScripts() {
        let html = PreviewRenderer.document(text: "<p>Hi</p>", languageId: "html", options: PreviewRenderer.Options())
        XCTAssertTrue(html.hasPrefix("<meta http-equiv=\"Content-Security-Policy\" content=\"script-src 'none';"))
        XCTAssertTrue(html.contains("form-action 'none'"))
        XCTAssertTrue(html.hasSuffix("<p>Hi</p>"))
    }

    func testHTMLPolicyComesAfterTheDoctypeAndInsideHead() {
        let withDoctype = PreviewRenderer.htmlDocument("<!DOCTYPE html><p>Hi</p>")
        XCTAssertTrue(withDoctype.hasPrefix("<!DOCTYPE html><meta http-equiv=\"Content-Security-Policy\""))
        let withHead = PreviewRenderer.htmlDocument("<!doctype html><html><head><title>T</title></head></html>")
        XCTAssertTrue(withHead.contains("<head><meta http-equiv=\"Content-Security-Policy\""))
    }

    func testPreviewFontSizeComesAfterTheTemplateStyles() {
        var options = PreviewRenderer.Options()
        options.fontSize = 21
        let html = PreviewRenderer.document(text: "Text\n", languageId: "markdown", options: options)
        guard let rule = html.range(of: ".markdown-body { font-size: 21px; }"), let end = html.range(of: "</head>") else {
            return XCTFail("font size rule missing")
        }
        XCTAssertLessThan(rule.lowerBound, end.lowerBound)
        XCTAssertNil(html[rule.upperBound..<end.lowerBound].range(of: "<style"), "no later stylesheet overrides it")
    }

    func testCodeListingFenceIsLongerThanContent() {
        let listing = PreviewRenderer.codeListing("let a = \"```\"", language: "swift")
        XCTAssertTrue(listing.hasPrefix("````swift\n"))
        XCTAssertTrue(listing.hasSuffix("\n````"))
        XCTAssertTrue(PreviewRenderer.codeListing("x", language: "").hasPrefix("```\n"))
    }

    func testDarkThemeIsUsed() {
        let light = PreviewRenderer.document(text: "x", languageId: "markdown", options: PreviewRenderer.Options(isDark: false))
        let dark = PreviewRenderer.document(text: "x", languageId: "markdown", options: PreviewRenderer.Options(isDark: true))
        XCTAssertNotEqual(light.replacingOccurrences(of: nonce(in: light) ?? "", with: ""),
                          dark.replacingOccurrences(of: nonce(in: dark) ?? "", with: ""))
    }
}

final class EmbedExpanderTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("embeds-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    func testEmbedsStayInsideTheDocumentFolder() throws {
        let outside = folder.deletingLastPathComponent().appendingPathComponent("outside-\(UUID().uuidString).md")
        try "secret".write(to: outside, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: outside) }
        let document = folder.appendingPathComponent("doc")
        try FileManager.default.createDirectory(at: document, withIntermediateDirectories: true)
        let relative = "../../" + outside.lastPathComponent
        XCTAssertEqual(EmbedExpander.expand("![[\(relative)]]", baseDirectory: document), "![[\(relative)]]")
        XCTAssertEqual(EmbedExpander.expand("![[\(outside.path)]]", baseDirectory: document), "![[\(outside.path)]]")
    }

    func testEmbedsSkipHiddenFoldersBinaryFilesAndCode() throws {
        let hidden = folder.appendingPathComponent(".private")
        try FileManager.default.createDirectory(at: hidden, withIntermediateDirectories: true)
        try "key".write(to: hidden.appendingPathComponent("id"), atomically: true, encoding: .utf8)
        XCTAssertEqual(EmbedExpander.expand("![[.private/id]]", baseDirectory: folder), "![[.private/id]]")

        try Data([0x00, 0x01, 0x02, 0x03]).write(to: folder.appendingPathComponent("blob.bin"))
        XCTAssertEqual(EmbedExpander.expand("![[blob.bin]]", baseDirectory: folder), "![[blob.bin]]")

        try "Hi".write(to: folder.appendingPathComponent("part.md"), atomically: true, encoding: .utf8)
        let code = "```\n![[part.md]]\n```\nand `![[part.md]]` but ![[part.md]]"
        XCTAssertEqual(EmbedExpander.expand(code, baseDirectory: folder), "```\n![[part.md]]\n```\nand `![[part.md]]` but Hi")
    }

    func testImagesThatAreNotRegularFilesAreNotRead() {
        let html = "<img src=\"/dev/zero\">"
        XCTAssertEqual(MarkdownRenderer.inlineLocalImages(html, baseDirectory: folder), html)
    }

    func testInlinesMarkdownAndImages() throws {
        try "Hello **part**".write(to: folder.appendingPathComponent("part.md"), atomically: true, encoding: .utf8)
        let expanded = EmbedExpander.expand("Intro\n![[part.md]]\n![[pic.png|Logo]]", baseDirectory: folder)
        XCTAssertEqual(expanded, "Intro\nHello **part**\n![Logo](pic.png)")
    }

    func testMissingFilesStayAsWritten() {
        XCTAssertEqual(EmbedExpander.expand("![[nope.md]]", baseDirectory: folder), "![[nope.md]]")
        XCTAssertEqual(EmbedExpander.expand("![[nope.md]]", baseDirectory: nil), "![[nope.md]]")
    }

    func testSelfEmbedTerminates() throws {
        let file = folder.appendingPathComponent("loop.md")
        try "x ![[loop.md]]".write(to: file, atomically: true, encoding: .utf8)
        let expanded = EmbedExpander.expand("![[loop.md]]", baseDirectory: folder)
        XCTAssertTrue(expanded.hasPrefix("x x x x"))
        XCTAssertTrue(expanded.hasSuffix("![[loop.md]]"))
    }

    func testCodeFilesBecomeListings() throws {
        try "print(1)".write(to: folder.appendingPathComponent("a.py"), atomically: true, encoding: .utf8)
        XCTAssertEqual(EmbedExpander.expand("![[a.py]]", baseDirectory: folder), "```py\nprint(1)\n```")
    }

    func testRelativePathAndReference() {
        let base = URL(fileURLWithPath: "/a/b/notes")
        XCTAssertEqual(EmbedExpander.relativePath(from: base, to: URL(fileURLWithPath: "/a/b/notes/img/x.png")), "img/x.png")
        XCTAssertEqual(EmbedExpander.relativePath(from: base, to: URL(fileURLWithPath: "/a/c.md")), "../../c.md")
        XCTAssertEqual(EmbedExpander.reference(to: URL(fileURLWithPath: "/a/b/notes/y.md"),
                                               fromDocument: URL(fileURLWithPath: "/a/b/notes/main.md")), "![[y.md]]")
    }
}

final class DocumentConversionTests: XCTestCase {
    private func request(_ text: String, _ language: String, _ format: ExportManager.ExportFormat) -> DocumentExporter.Request {
        DocumentExporter.Request(text: text, languageId: language, format: format,
                                 destination: URL(fileURLWithPath: "/tmp/out"))
    }

    func testSourceKinds() {
        XCTAssertEqual(DocumentExporter.Source(languageId: "markdown"), .markdown)
        XCTAssertEqual(DocumentExporter.Source(languageId: "tex"), .latex)
        XCTAssertEqual(DocumentExporter.Source(languageId: "HTML"), .html)
        XCTAssertEqual(DocumentExporter.Source(languageId: "swift"), .code("swift"))
        XCTAssertEqual(DocumentExporter.Source(languageId: nil), .code(""))
    }

    func testMarkdownToLaTeX() {
        let latex = DocumentExporter.latex(request("# Title\n\nSome *text*.", "markdown", .latex), source: .markdown)
        XCTAssertTrue(latex.contains("\\begin{document}"))
        XCTAssertTrue(latex.contains("Title"))
    }

    func testCodeToLaTeXIsVerbatim() {
        let latex = DocumentExporter.latex(request("int main() {}", "c", .latex), source: .code("c"))
        XCTAssertTrue(latex.contains("\\documentclass"))
        XCTAssertTrue(latex.contains("int main() {}"))
    }

    func testToMarkdown() {
        XCTAssertEqual(DocumentExporter.markdown(request("# A", "markdown", .markdown), source: .markdown), "# A")
        XCTAssertTrue(DocumentExporter.markdown(request("x = 1", "python", .markdown), source: .code("python"))
            .hasPrefix("```python\n"))
        XCTAssertTrue(DocumentExporter.markdown(request("<h1>T</h1>", "html", .markdown), source: .html).contains("# T"))
    }

    func testPreparedMarkdownIncludesCalculations() {
        var job = request("Total: 2 * 21 =", "markdown", .html)
        job.calc = CalcOptions(enabled: true, inline: true, blocks: true, tables: true, fractionDigits: 2)
        XCTAssertTrue(DocumentExporter.preparedMarkdown(job).contains("**42**"))
    }

    func testImportHTMLAndLaTeX() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("import-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let html = folder.appendingPathComponent("page.html")
        try "<h1>Hello</h1><p>World</p>".write(to: html, atomically: true, encoding: .utf8)
        XCTAssertTrue(try DocumentImporter.markdown(from: html).contains("# Hello"))
        let tex = folder.appendingPathComponent("doc.tex")
        try "\\section{Intro}\nText".write(to: tex, atomically: true, encoding: .utf8)
        XCTAssertTrue(try DocumentImporter.markdown(from: tex).contains("Intro"))
    }
}
