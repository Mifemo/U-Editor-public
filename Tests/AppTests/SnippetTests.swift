import XCTest
@testable import UEditorKit

final class SnippetTests: XCTestCase {

    private let allLanguages = [
        "markdown", "latex", "html", "swift", "python", "javascript", "typescript",
        "c", "cpp", "go", "rust", "java", "shell",
    ]

    private func make(_ body: String) -> Snippet {
        Snippet(trigger: "t", title: "Test", detail: "", body: body)
    }

    private func librarySnippet(_ trigger: String, _ language: String) throws -> Snippet {
        let found = SnippetLibrary.snippets(forLanguage: language).first { $0.trigger == trigger }
        return try XCTUnwrap(found, "missing snippet \(trigger) for \(language)")
    }

    private func packagePrefix(_ text: String) -> String? {
        SnippetLibrary.packagePrefix(in: text, at: (text as NSString).length)
    }

    // MARK: - Expansion

    func testExpansionReplacesDefaultsAndReportsRanges() throws {
        let expanded = make("[${1:text}](${2:url})").expand()
        XCTAssertEqual(expanded.text, "[text](url)")
        XCTAssertEqual(expanded.placeholders, [NSRange(location: 1, length: 4), NSRange(location: 7, length: 3)])

        XCTAssertEqual(try librarySnippet("link", "markdown").expand(), expanded)

        let table = try librarySnippet("table", "markdown").expand()
        XCTAssertEqual(table.text, "| Header | Header |\n| --- | --- |\n| Cell | Cell |")
        XCTAssertEqual(table.placeholders, [
            NSRange(location: 2, length: 6), NSRange(location: 11, length: 6),
            NSRange(location: 36, length: 4), NSRange(location: 43, length: 4),
        ])
    }

    func testFinalCaretComesLastAndStopsAreOrderedByNumber() {
        let expanded = make("a$0b${1:x}").expand()
        XCTAssertEqual(expanded.text, "abx")
        XCTAssertEqual(expanded.placeholders, [NSRange(location: 2, length: 1), NSRange(location: 1, length: 0)])

        // Tab-stop order follows the numbers, not the position in the text; no implicit $0 is added.
        let reversed = make("${2:b} ${1:a}").expand()
        XCTAssertEqual(reversed.text, "b a")
        XCTAssertEqual(reversed.placeholders, [NSRange(location: 2, length: 1), NSRange(location: 0, length: 1)])

        let plain = make(#"\alpha"#).expand()
        XCTAssertEqual(plain.text, #"\alpha"#)
        XCTAssertEqual(plain.placeholders, [])
    }

    func testLiteralDollarSignsAreKept() throws {
        let inline = try librarySnippet("math", "markdown").expand()
        XCTAssertEqual(inline.text, "$x$")
        XCTAssertEqual(inline.placeholders, [NSRange(location: 1, length: 1)])

        let block = try librarySnippet("mathblock", "markdown").expand()
        XCTAssertEqual(block.text, "$$\nE = mc^2\n$$")
        XCTAssertEqual(block.placeholders, [NSRange(location: 3, length: 8)])

        let shell = make("echo \"$@\" ${HOME}").expand()
        XCTAssertEqual(shell.text, "echo \"$@\" ${HOME}")
        XCTAssertEqual(shell.placeholders, [])
    }

    func testMirroredStopUsesTheDefinitionsDefault() throws {
        let environment = try librarySnippet(#"\begin"#, "latex").expand()
        XCTAssertEqual(environment.text, #"\begin{environment}"# + "\n  \n" + #"\end{environment}"#)
        XCTAssertEqual(environment.placeholders, [NSRange(location: 7, length: 11), NSRange(location: 22, length: 0)])

        // A mirror that appears before the definition still shows the default; the definition is the tab stop.
        let early = make("$1 and ${1:x}").expand()
        XCTAssertEqual(early.text, "x and x")
        XCTAssertEqual(early.placeholders, [NSRange(location: 6, length: 1)])
    }

    func testNestedPlaceholdersAndBracesInDefaults() throws {
        let nested = make("${1:outer ${2:inner}}!").expand()
        XCTAssertEqual(nested.text, "outer inner!")
        XCTAssertEqual(nested.placeholders, [NSRange(location: 0, length: 11), NSRange(location: 6, length: 5)])

        let braces = make(#"${1:\frac{a}{b}} end"#).expand()
        XCTAssertEqual(braces.text, #"\frac{a}{b} end"#)
        XCTAssertEqual(braces.placeholders, [NSRange(location: 0, length: 11)])

        let date = try librarySnippet(#"\date"#, "latex").expand()
        XCTAssertEqual(date.text, #"\date{\today}"#)
        XCTAssertEqual(date.placeholders, [NSRange(location: 6, length: 6)])
    }

    func testContinuationLinesAreIndented() throws {
        let itemize = try librarySnippet("itemize", "latex").expand(indentation: "    ")
        XCTAssertEqual(itemize.text, #"\begin{itemize}"# + "\n      " + #"\item "# + "\n    " + #"\end{itemize}"#)
        XCTAssertEqual(itemize.placeholders, [NSRange(location: 28, length: 0)])

        let swiftIf = try librarySnippet("if", "swift")
        let indented = swiftIf.expand(indentation: "\t")
        XCTAssertEqual(indented.text, "if condition {\n\t    \n\t}")
        XCTAssertEqual(indented.placeholders, [NSRange(location: 3, length: 9), NSRange(location: 20, length: 0)])

        let unindented = swiftIf.expand()
        XCTAssertEqual(unindented.text, "if condition {\n    \n}")
        XCTAssertEqual(unindented.placeholders, [NSRange(location: 3, length: 9), NSRange(location: 19, length: 0)])
    }

    func testEveryLibraryBodyExpandsCleanly() {
        for language in allLanguages {
            for snippet in SnippetLibrary.snippets(forLanguage: language) {
                let expanded = snippet.expand(indentation: "  ")
                let length = (expanded.text as NSString).length
                XCTAssertFalse(expanded.text.contains("${"), "\(language) \(snippet.trigger)")
                for range in expanded.placeholders {
                    XCTAssertLessThanOrEqual(NSMaxRange(range), length, "\(language) \(snippet.trigger)")
                }
            }
        }
    }

    // MARK: - Matching

    func testPrefixMatchesComeBeforeContainsMatches() throws {
        let triggers = SnippetLibrary.matches(prefix: "ta", languageId: "markdown").map(\.trigger)
        XCTAssertEqual(Array(triggers.prefix(3)), ["task", "table", "table3"])
        XCTAssertTrue(triggers.contains("details"))
        let firstContains = try XCTUnwrap(triggers.firstIndex { !$0.lowercased().hasPrefix("ta") })
        XCTAssertTrue(triggers[firstContains...].allSatisfy { !$0.lowercased().hasPrefix("ta") })

        XCTAssertEqual(SnippetLibrary.matches(prefix: "table", languageId: "markdown").map(\.trigger), ["table", "table3"])
        XCTAssertEqual(SnippetLibrary.matches(prefix: "TA", languageId: "md"),
                       SnippetLibrary.matches(prefix: "ta", languageId: "markdown"))
        XCTAssertEqual(SnippetLibrary.matches(prefix: "ta", languageId: "markdown", limit: 2).count, 2)
    }

    func testLatexBackslashPrefix() {
        let backslashed = SnippetLibrary.matches(prefix: #"\fr"#, languageId: "latex").map(\.trigger)
        XCTAssertEqual(backslashed.first, #"\frac"#)
        XCTAssertTrue(backslashed.allSatisfy { $0.hasPrefix("\\") })

        let commands = SnippetLibrary.matches(prefix: "\\", languageId: "latex", limit: 1000)
        XCTAssertFalse(commands.isEmpty)
        XCTAssertTrue(commands.allSatisfy { $0.trigger.hasPrefix("\\") })
        XCTAssertFalse(commands.contains { $0.trigger == "itemize" })

        // Without a backslash the leading backslash of command triggers is ignored.
        let plain = SnippetLibrary.matches(prefix: "fr", languageId: "latex").map(\.trigger)
        XCTAssertEqual(plain.first, #"\frac"#)
        XCTAssertTrue(plain.contains("frame"))
        XCTAssertEqual(SnippetLibrary.matches(prefix: "item", languageId: "tex").map(\.trigger), [#"\item"#, "itemize"])

        // Case-sensitive matches win over case-insensitive ones.
        XCTAssertEqual(SnippetLibrary.matches(prefix: #"\Gam"#, languageId: "latex").map(\.trigger), [#"\Gamma"#, #"\gamma"#])
        XCTAssertEqual(SnippetLibrary.matches(prefix: #"\pi"#, languageId: "latex").map(\.trigger), [#"\pi"#, #"\Pi"#])
    }

    func testPrefixExtraction() {
        let latexText = #"Some \fra"#
        XCTAssertEqual(SnippetLibrary.prefix(in: latexText, at: 9, languageId: "latex"), #"\fra"#)
        XCTAssertEqual(SnippetLibrary.prefix(in: #"\fra"#, at: 4, languageId: "markdown"), "fra")
        XCTAssertEqual(SnippetLibrary.prefix(in: #"a \\item"#, at: 8, languageId: "latex"), "item")
        XCTAssertEqual(SnippetLibrary.prefix(in: #"\section*"#, at: 9, languageId: "latex"), #"\section*"#)
        XCTAssertEqual(SnippetLibrary.prefix(in: "a *", at: 3, languageId: "latex"), "")
        XCTAssertEqual(SnippetLibrary.prefix(in: "x \\", at: 3, languageId: "latex"), "\\")
        XCTAssertEqual(SnippetLibrary.prefix(in: "hello tab", at: 9, languageId: "markdown"), "tab")
        XCTAssertEqual(SnippetLibrary.prefix(in: "hello tab", at: 7, languageId: "markdown"), "t")
        XCTAssertEqual(SnippetLibrary.prefix(in: "abc ", at: 4, languageId: "markdown"), "")
        XCTAssertEqual(SnippetLibrary.prefix(in: "\u{1F600}ab", at: 4, languageId: "markdown"), "ab")
        XCTAssertEqual(SnippetLibrary.prefix(in: "abc", at: 99, languageId: nil), "abc")
    }

    // MARK: - Packages

    func testPackagePrefixInsideUsepackage() {
        XCTAssertEqual(packagePrefix(#"\usepackage{ams"#), "ams")
        XCTAssertEqual(packagePrefix(#"\usepackage{"#), "")
        XCTAssertEqual(packagePrefix(#"\usepackage[utf8]{inp"#), "inp")
        XCTAssertEqual(packagePrefix(#"\usepackage{amsmath, gra"#), "gra")
        XCTAssertEqual(packagePrefix("\\usepackage{\n  amsmath,\n  tikz-c"), "tikz-c")
        XCTAssertEqual(packagePrefix(#"\RequirePackage{xc"#), "xc")
        // Caret in the middle of a name: only the part before the caret counts.
        XCTAssertEqual(SnippetLibrary.packagePrefix(in: #"\usepackage{amsmath}"#, at: 15), "ams")
        // The general prefix function defers to the package prefix in LaTeX.
        XCTAssertEqual(SnippetLibrary.prefix(in: #"\usepackage{ams"#, at: 15, languageId: "latex"), "ams")
    }

    func testNoPackagePrefixOutsideUsepackage() {
        XCTAssertNil(packagePrefix(#"\textbf{ams"#))
        XCTAssertNil(packagePrefix(#"\usepackage{amsmath} ams"#))
        XCTAssertNil(packagePrefix(#"\usepackage[ut"#))
        XCTAssertNil(packagePrefix(#"\documentclass{art"#))
        XCTAssertNil(packagePrefix("plain text"))
        XCTAssertNil(packagePrefix(""))
        XCTAssertEqual(SnippetLibrary.prefix(in: #"\textbf{ams"#, at: 11, languageId: "latex"), "ams")
    }

    func testLatexPackageCatalog() {
        let packages = SnippetLibrary.latexPackages()
        XCTAssertGreaterThan(packages.count, 500)
        XCTAssertEqual(packages.first?.name, "amsmath")
        let names = packages.map { $0.name }
        XCTAssertEqual(Set(names).count, names.count)
        XCTAssertTrue(names.contains("tikz-cd"))
        XCTAssertTrue(names.allSatisfy { !$0.isEmpty && !$0.contains(" ") })
        let amsmath = packages.first { $0.name == "amsmath" }
        XCTAssertFalse(amsmath?.description.isEmpty ?? true)

        XCTAssertEqual(SnippetLibrary.packageMatches(prefix: "ams").first?.name, "amsmath")
        XCTAssertEqual(SnippetLibrary.packageMatches(prefix: "AMS", limit: 3).count, 3)
    }

    // MARK: - Library

    func testLanguageFallback() {
        // Unknown languages (and nil) get no snippets rather than a generic list.
        XCTAssertTrue(SnippetLibrary.snippets(forLanguage: nil).isEmpty)
        XCTAssertTrue(SnippetLibrary.snippets(forLanguage: "cobol").isEmpty)
        XCTAssertTrue(SnippetLibrary.matches(prefix: "ta", languageId: "cobol").isEmpty)
        XCTAssertNil(SnippetLibrary.normalizedLanguage("cobol"))

        XCTAssertEqual(SnippetLibrary.snippets(forLanguage: "md"), SnippetLibrary.snippets(forLanguage: "markdown"))
        XCTAssertEqual(SnippetLibrary.snippets(forLanguage: "TeX"), SnippetLibrary.snippets(forLanguage: "latex"))
        XCTAssertTrue(SnippetLibrary.snippets(forLanguage: "tsx").contains { $0.trigger == "interface" })
        XCTAssertFalse(SnippetLibrary.snippets(forLanguage: "javascript").contains { $0.trigger == "interface" })

        for language in ["swift", "python", "javascript", "typescript", "c", "cpp", "go", "rust", "java", "shell"] {
            let triggers = Set(SnippetLibrary.snippets(forLanguage: language).map(\.trigger))
            for common in ["for", "if", "print"] {
                XCTAssertTrue(triggers.contains(common), "\(language) lacks \(common)")
            }
        }
    }

    func testTriggersAndIdsAreUniquePerLanguage() {
        for language in allLanguages {
            let snippets = SnippetLibrary.snippets(forLanguage: language)
            XCTAssertFalse(snippets.isEmpty, language)
            let triggers = snippets.map(\.trigger)
            XCTAssertEqual(Set(triggers).count, triggers.count, "duplicate trigger in \(language)")
            let ids = snippets.map(\.id)
            XCTAssertEqual(Set(ids).count, ids.count, "duplicate id in \(language)")
        }
    }

    func testCoreSnippetsArePresent() {
        let markdown = Set(SnippetLibrary.snippets(forLanguage: "markdown").map(\.trigger))
        for trigger in ["table", "codeblock", "link", "image", "task", "fn", "h1", "h6", "quote", "details",
                        "mathblock", "admonition", "front", "calc", "hr", "toc"] {
            XCTAssertTrue(markdown.contains(trigger), "markdown lacks \(trigger)")
        }
        let latex = Set(SnippetLibrary.snippets(forLanguage: "latex").map(\.trigger))
        for trigger in ["itemize", "enumerate", "figure", "table", "tabular", "equation", "align", "theorem", "proof",
                        "minipage", "verbatim", "lstlisting", "tikzpicture", "frame", "preamble",
                        #"\frac"#, #"\sqrt"#, #"\sum"#, #"\int"#, #"\lim"#, #"\alpha"#, #"\Omega"#, #"\textbf"#,
                        #"\section"#, #"\cite"#, #"\ref"#, #"\label"#] {
            XCTAssertTrue(latex.contains(trigger), "latex lacks \(trigger)")
        }
    }

    func testCalcSnippetEvaluates() throws {
        let calc = try librarySnippet("calc", "markdown").expand()
        XCTAssertTrue(calc.text.hasPrefix("```calc\n"))
        let values = CalcAnalyzer.annotations(for: calc.text, languageId: "markdown", options: CalcOptions())
            .filter { $0.kind == .value }
            .map(\.text)
        XCTAssertTrue(values.contains("50"), "calc values: \(values)")
    }

    func testRepeatedFieldsAreRecordedAsMirrors() throws {
        let footnote = try librarySnippet("fn", "markdown").expand(indentation: "")
        XCTAssertEqual(footnote.text, "[^1]\n\n[^1]: footnote text")
        let ns = footnote.text as NSString
        XCTAssertEqual(ns.substring(with: footnote.placeholders[0]), "1")
        XCTAssertEqual(footnote.mirrors.count, footnote.placeholders.count)
        XCTAssertEqual(footnote.mirrors[0].map { ns.substring(with: $0) }, ["1"])
        XCTAssertEqual(footnote.mirrors[0].first?.location, 8)
        XCTAssertTrue(footnote.mirrors[1].isEmpty)
    }
}
