import Foundation
import XCTest
@testable import UEditorKit

/// The lexer (`CodeHighlighter`), the prose highlighters (Markdown, LaTeX, HTML) and how `HighlightEngine`
/// combines them.
final class HighlighterTests: XCTestCase {

    // MARK: - Helpers

    /// The token that ends up on `location` when the spans are applied in order (later spans override earlier ones).
    private func token(at location: Int, in spans: [HighlightSpan]) -> HighlightToken? {
        var result: HighlightToken?
        for span in spans where NSLocationInRange(location, span.range) {
            result = span.token
        }
        return result
    }

    /// Asserts that every UTF-16 unit of the first occurrence of `substring` ends up as `expected`.
    private func assertToken(_ expected: HighlightToken?, for substring: String, in text: String, spans: [HighlightSpan],
                             file: StaticString = #filePath, line: UInt = #line) {
        let range = (text as NSString).range(of: substring)
        XCTAssertNotEqual(range.location, NSNotFound, "\(substring) not in text", file: file, line: line)
        guard range.location != NSNotFound else { return }
        for location in range.location..<NSMaxRange(range) {
            XCTAssertEqual(token(at: location, in: spans), expected,
                           "token at \(location) of \(substring)", file: file, line: line)
        }
    }

    /// The token on the first UTF-16 unit of `substring`.
    private func token(atStartOf substring: String, in text: String, spans: [HighlightSpan]) -> HighlightToken? {
        let location = (text as NSString).range(of: substring).location
        guard location != NSNotFound else { return nil }
        return token(at: location, in: spans)
    }

    private func assertInBounds(_ spans: [HighlightSpan], _ text: String, _ context: String,
                                file: StaticString = #filePath, line: UInt = #line) {
        let length = (text as NSString).length
        for span in spans {
            XCTAssertGreaterThanOrEqual(span.range.location, 0, context, file: file, line: line)
            XCTAssertLessThanOrEqual(NSMaxRange(span.range), length, "\(context): \(span)", file: file, line: line)
            XCTAssertGreaterThan(span.range.length, 0, context, file: file, line: line)
        }
    }

    // MARK: - Lexer

    func testSwiftKeywordsStringsCommentsAndTodos() {
        let text = "let x = \"if\" // TODO fix\nfunc f() {}\n"
        let spans = CodeHighlighter.spans(for: text, languageId: "swift")
        assertToken(.keyword, for: "let", in: text, spans: spans)
        assertToken(.string, for: "\"if\"", in: text, spans: spans)
        assertToken(.todo, for: "TODO", in: text, spans: spans)
        assertToken(.comment, for: " fix", in: text, spans: spans)
        assertToken(.keyword, for: "func", in: text, spans: spans)
        XCTAssertEqual(token(atStartOf: "f()", in: text, spans: spans), .function)
    }

    func testKeywordsInsideStringsAndCommentsAreNotColored() {
        let text = "/* return */ \"while\" let"
        let spans = CodeHighlighter.spans(for: text, languageId: "swift")
        assertToken(.comment, for: "/* return */", in: text, spans: spans)
        assertToken(.string, for: "\"while\"", in: text, spans: spans)
        assertToken(.keyword, for: "let", in: text, spans: spans)
    }

    func testNestedBlockCommentsInSwift() {
        let text = "/* a /* b */ c */ let"
        let spans = CodeHighlighter.spans(for: text, languageId: "swift")
        assertToken(.comment, for: "c */", in: text, spans: spans)
        assertToken(.keyword, for: "let", in: text, spans: spans)
    }

    func testEscapesInStrings() {
        let text = "let s = \"a\\nb\""
        let spans = CodeHighlighter.spans(for: text, languageId: "swift")
        assertToken(.escape, for: "\\n", in: text, spans: spans)
        assertToken(.string, for: "\"a", in: text, spans: spans)
    }

    func testPythonDefinitionsAndConstants() {
        let text = "# comment\ndef area(r):\n    return None\n@decorator\n"
        let spans = CodeHighlighter.spans(for: text, languageId: "python")
        assertToken(.comment, for: "# comment", in: text, spans: spans)
        assertToken(.keyword, for: "def", in: text, spans: spans)
        assertToken(.function, for: "area", in: text, spans: spans)
        assertToken(.constant, for: "None", in: text, spans: spans)
        assertToken(.attribute, for: "@decorator", in: text, spans: spans)
    }

    func testRustLifetimesAndCharacters() {
        let text = "fn f<'a>(x: &'a str) -> char { 'c' }"
        let spans = CodeHighlighter.spans(for: text, languageId: "rust")
        assertToken(.label, for: "'a", in: text, spans: spans)
        assertToken(.string, for: "'c'", in: text, spans: spans)
        assertToken(.keyword, for: "fn", in: text, spans: spans)
    }

    func testShellVariablesAndHashComments() {
        let text = "echo $HOME ${USER} # note\nx=a#b\n"
        let spans = CodeHighlighter.spans(for: text, languageId: "bash")
        assertToken(.property, for: "$HOME", in: text, spans: spans)
        assertToken(.property, for: "${USER}", in: text, spans: spans)
        assertToken(.comment, for: "# note", in: text, spans: spans)
        let hash = (text as NSString).range(of: "#b").location
        XCTAssertNotEqual(token(at: hash, in: spans), .comment, "# inside a word is not a comment")
    }

    func testJSONKeysValuesAndNumbers() {
        let text = "{\"key\": \"value\", \"n\": 1.5e3, \"b\": true}"
        let spans = CodeHighlighter.spans(for: text, languageId: "json")
        assertToken(.property, for: "\"key\"", in: text, spans: spans)
        assertToken(.string, for: "\"value\"", in: text, spans: spans)
        assertToken(.number, for: "1.5e3", in: text, spans: spans)
        assertToken(.constant, for: "true", in: text, spans: spans)
    }

    func testYAMLKeysAndComments() {
        let text = "name: value # c\nlist:\n  - item\n"
        let spans = CodeHighlighter.spans(for: text, languageId: "yaml")
        assertToken(.property, for: "name", in: text, spans: spans)
        assertToken(.comment, for: "# c", in: text, spans: spans)
        assertToken(.property, for: "list", in: text, spans: spans)
    }

    func testCPreprocessorTypesAndHexNumbers() {
        let text = "#include <stdio.h>\nint x = 0x1F;\n"
        let spans = CodeHighlighter.spans(for: text, languageId: "c")
        assertToken(.preprocessor, for: "#include <stdio.h>", in: text, spans: spans)
        assertToken(.type, for: "int", in: text, spans: spans)
        assertToken(.number, for: "0x1F", in: text, spans: spans)
    }

    func testSQLIsCaseInsensitive() {
        let text = "SELECT * FROM t -- c\nselect 1"
        let spans = CodeHighlighter.spans(for: text, languageId: "sql")
        assertToken(.keyword, for: "SELECT", in: text, spans: spans)
        assertToken(.keyword, for: "FROM", in: text, spans: spans)
        assertToken(.keyword, for: "select", in: text, spans: spans)
        assertToken(.comment, for: "-- c", in: text, spans: spans)
    }

    func testTOMLSectionsAndKeys() {
        let text = "[package]\nname = \"u\"\n"
        let spans = CodeHighlighter.spans(for: text, languageId: "toml")
        assertToken(.type, for: "[package]", in: text, spans: spans)
        assertToken(.property, for: "name", in: text, spans: spans)
        assertToken(.string, for: "\"u\"", in: text, spans: spans)
    }

    func testRangesAreUTF16WithNonASCIIText() {
        let text = "let s = \"😀ä\" // ö\nlet y = 42"
        let spans = CodeHighlighter.spans(for: text, languageId: "swift")
        assertToken(.string, for: "\"😀ä\"", in: text, spans: spans)
        assertToken(.comment, for: "// ö", in: text, spans: spans)
        assertToken(.number, for: "42", in: text, spans: spans)
        XCTAssertEqual(token(atStartOf: "let y", in: text, spans: spans), .keyword)
    }

    func testUnknownLanguagesStillGetStringsAndNumbers() {
        let text = "value \"str\" 42"
        let spans = CodeHighlighter.spans(for: text, languageId: "something-new")
        assertToken(.string, for: "\"str\"", in: text, spans: spans)
        assertToken(.number, for: "42", in: text, spans: spans)
    }

    func testUnterminatedConstructsStayInBounds() {
        let samples = ["\"abc\\", "/* open", "'x", "#", "\"\"\"\nmulti", "${", "0x", "@", "--[[", "`tmpl ${x"]
        let languages = ["swift", "javascript", "python", "rust", "c", "cpp", "objc", "java", "csharp", "ruby", "bash",
                         "php", "lua", "sql", "haskell", "clojure", "json", "yaml", "toml", "makefile", "css", "go",
                         "basic", "fortran", "pascal", "powershell", "elixir", "zig", "matlab", "nothing"]
        for language in languages {
            for sample in samples {
                assertInBounds(CodeHighlighter.spans(for: sample, languageId: language), sample, "\(language): \(sample)")
            }
        }
    }

    // MARK: - Markdown

    func testMarkdownInlineMarkup() {
        let text = "# Title\n\nSome **bold** and *it* and `code` [link](http://x.y) ~~del~~ ==mark==\n"
        let spans = ProseHighlighter.markdown(text)
        assertToken(.heading1, for: "# Title", in: text, spans: spans)
        assertToken(.strong, for: "**bold**", in: text, spans: spans)
        assertToken(.emphasis, for: "*it*", in: text, spans: spans)
        assertToken(.codeSpan, for: "`code`", in: text, spans: spans)
        assertToken(.link, for: "[link]", in: text, spans: spans)
        assertToken(.url, for: "(http://x.y)", in: text, spans: spans)
        assertToken(.strikethrough, for: "~~del~~", in: text, spans: spans)
        assertToken(.highlight, for: "==mark==", in: text, spans: spans)
    }

    func testMarkdownCodeInsideBoldKeepsItsColor() {
        let text = "**a `b` c**"
        let spans = ProseHighlighter.markdown(text)
        assertToken(.codeSpan, for: "`b`", in: text, spans: spans)
        assertToken(.strong, for: "a", in: text, spans: spans)
    }

    func testMarkdownSnakeCaseIsNotEmphasis() {
        let text = "call snake_case_name here"
        let spans = ProseHighlighter.markdown(text)
        assertToken(nil, for: "case", in: text, spans: spans)
    }

    func testMarkdownFencedCodeIsHighlightedInItsLanguage() {
        let text = "Intro\n```swift\nlet x = 1\n```\n# After\n"
        var calls: [(String, String)] = []
        let spans = ProseHighlighter.markdown(text) { code, language in
            calls.append((code, language))
            return [HighlightSpan(NSRange(location: 0, length: 3), .keyword)]
        }
        XCTAssertEqual(calls.count, 1)
        XCTAssertEqual(calls.first?.0, "let x = 1\n")
        XCTAssertEqual(calls.first?.1, "swift")
        assertToken(.keyword, for: "let", in: text, spans: spans)
        XCTAssertEqual(token(atStartOf: "```\n#", in: text, spans: spans), .codeBlock, "closing fence")
        assertToken(.heading1, for: "# After", in: text, spans: spans)
    }

    func testMarkdownHashInsideCodeBlockIsNotAHeading() {
        let text = "```\n# not a heading\n```\n"
        let spans = ProseHighlighter.markdown(text)
        assertToken(.codeBlock, for: "# not a heading", in: text, spans: spans)
    }

    func testMarkdownFrontMatterListsAndTasks() {
        let text = "---\ntitle: x\n---\n- [x] done\n1. one\n> quote\n"
        let spans = ProseHighlighter.markdown(text)
        assertToken(.frontMatter, for: "title: x", in: text, spans: spans)
        assertToken(.listMarker, for: "[x]", in: text, spans: spans)
        assertToken(.listMarker, for: "1.", in: text, spans: spans)
        assertToken(.quote, for: "quote", in: text, spans: spans)
    }

    func testMarkdownSetextHeadingsRulesAndTables() {
        let text = "Title\n=====\n\n***\n\n| a | b |\n|---|---|\n| 1 | 2 |\n"
        let spans = ProseHighlighter.markdown(text)
        assertToken(.heading1, for: "Title", in: text, spans: spans)
        assertToken(.rule, for: "***", in: text, spans: spans)
        assertToken(.rule, for: "|---|---|", in: text, spans: spans)
        let firstPipe = (text as NSString).range(of: "| a").location
        XCTAssertEqual(token(at: firstPipe, in: spans), .operator)
    }

    func testMarkdownMathButNotPrices() {
        let text = "$x^2$ costs $5 and \\$3\n"
        let spans = ProseHighlighter.markdown(text)
        assertToken(.math, for: "$x^2$", in: text, spans: spans)
        assertToken(nil, for: "$5", in: text, spans: spans)
    }

    func testMarkdownCommentsMarkTodos() {
        let text = "<!-- TODO write this -->\nText\n"
        let spans = ProseHighlighter.markdown(text)
        assertToken(.todo, for: "TODO", in: text, spans: spans)
        assertToken(.comment, for: " write this", in: text, spans: spans)
    }

    // MARK: - LaTeX

    func testLaTeXCommandsMathAndEnvironments() {
        let text = "\\section{Intro} % TODO later\n$a+b$ and \\textbf{bold} \\cite{key}\n"
            + "\\begin{equation}x=1\\end{equation}\n50\\% done\n\\verb|x%y|\n"
        let spans = ProseHighlighter.latex(text)
        assertToken(.command, for: "\\section", in: text, spans: spans)
        assertToken(.heading2, for: "{Intro}", in: text, spans: spans)
        assertToken(.todo, for: "TODO", in: text, spans: spans)
        assertToken(.math, for: "$a+b$", in: text, spans: spans)
        assertToken(.strong, for: "{bold}", in: text, spans: spans)
        assertToken(.link, for: "{key}", in: text, spans: spans)
        assertToken(.environment, for: "\\begin{equation}", in: text, spans: spans)
        assertToken(.math, for: "x=", in: text, spans: spans)
        assertToken(.escape, for: "\\%", in: text, spans: spans)
        assertToken(nil, for: "done", in: text, spans: spans)
        assertToken(.codeSpan, for: "\\verb|x%y|", in: text, spans: spans)
    }

    // MARK: - HTML

    func testHTMLTagsAttributesEntitiesAndScripts() {
        let text = "<!DOCTYPE html>\n<p class=\"x\">a &amp; b</p><!-- c -->\n<script>let y = 1</script>"
        var languages: [String] = []
        let spans = ProseHighlighter.html(text) { _, language in
            languages.append(language)
            return [HighlightSpan(NSRange(location: 0, length: 3), .keyword)]
        }
        XCTAssertEqual(languages, ["javascript"])
        assertToken(.preprocessor, for: "<!DOCTYPE html>", in: text, spans: spans)
        XCTAssertEqual(token(atStartOf: "p class", in: text, spans: spans), .tag)
        assertToken(.attribute, for: "class", in: text, spans: spans)
        assertToken(.string, for: "\"x\"", in: text, spans: spans)
        assertToken(.escape, for: "&amp;", in: text, spans: spans)
        assertToken(.comment, for: "<!-- c -->", in: text, spans: spans)
        assertToken(.keyword, for: "let", in: text, spans: spans)
        assertToken(.tag, for: "script", in: text, spans: spans)
    }

    // MARK: - Engine

    func testEngineHighlightsCodeBlocksInsideMarkdown() {
        let text = "# T\n```swift\nlet x = 1 // TODO\n```\n"
        let spans = HighlightEngine.spans(for: text, languageId: "markdown", engine: .regex)
        assertToken(.heading1, for: "# T", in: text, spans: spans)
        assertToken(.keyword, for: "let", in: text, spans: spans)
        assertToken(.todo, for: "TODO", in: text, spans: spans)
    }

    func testEnginePlainTextHasNoSpans() {
        XCTAssertTrue(HighlightEngine.spans(for: "if let x = 1", languageId: "text").isEmpty)
        XCTAssertTrue(HighlightEngine.spans(for: "if let x = 1", languageId: nil).isEmpty)
    }

    func testEngineUsesTheLexerForLanguagesWithoutAGrammar() {
        let text = "fun main() {\n  val ok = true\n}"
        let spans = HighlightEngine.spans(for: text, languageId: "kotlin")
        assertToken(.keyword, for: "val", in: text, spans: spans)
        assertToken(.constant, for: "true", in: text, spans: spans)
    }

    func testProseHighlightersStayInBoundsOnBrokenInput() {
        let samples = ["```", "$$", "<!--", "\\begin{", "\\", "<", "[", "**", "`", "![", "[^", "[[x", "~~", "==",
                       "---\nfront", "| a |\n|---", "\\verb|x", "<script>", "<a href=\"x", "&amp", "$x", "\\section{",
                       "> [!NOTE", "1. ", "- [ ]", "\\(", "\\["]
        for sample in samples {
            assertInBounds(ProseHighlighter.markdown(sample) { code, language in
                CodeHighlighter.spans(for: code, languageId: language)
            }, sample, "markdown: \(sample)")
            assertInBounds(ProseHighlighter.latex(sample), sample, "latex: \(sample)")
            assertInBounds(ProseHighlighter.html(sample), sample, "html: \(sample)")
        }
    }
}
