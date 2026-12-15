import XCTest
@testable import UEditorKit

final class SnippetLanguagesTests: XCTestCase {

    private let newLanguages = ["ruby", "php", "kotlin", "csharp", "dart", "lua"]

    func testNewLanguageAliasesNormalize() {
        XCTAssertEqual(SnippetLibrary.normalizedLanguage("rb"), "ruby")
        XCTAssertEqual(SnippetLibrary.normalizedLanguage("PHP"), "php")
        XCTAssertEqual(SnippetLibrary.normalizedLanguage("kt"), "kotlin")
        XCTAssertEqual(SnippetLibrary.normalizedLanguage("c#"), "csharp")
        XCTAssertEqual(SnippetLibrary.normalizedLanguage("cs"), "csharp")
        XCTAssertEqual(SnippetLibrary.normalizedLanguage("dart"), "dart")
        XCTAssertEqual(SnippetLibrary.normalizedLanguage("lua"), "lua")
    }

    func testUnknownLanguageHasNoBuiltInSnippets() {
        XCTAssertEqual(SnippetLibrary.builtInSnippets(forLanguage: "brainfuck"), [])
        XCTAssertEqual(SnippetLibrary.builtInSnippets(forLanguage: nil), [])
    }

    func testEachNewLanguageHasAStarterKit() {
        for language in newLanguages {
            let snippets = SnippetLibrary.builtInSnippets(forLanguage: language)
            XCTAssertGreaterThanOrEqual(snippets.count, 6, language)
        }
    }

    func testTriggersAreUniquePerLanguage() {
        for language in newLanguages {
            let triggers = SnippetLibrary.builtInSnippets(forLanguage: language).map(\.trigger)
            XCTAssertEqual(Set(triggers).count, triggers.count, language)
        }
    }

    func testBodiesExpandWithoutLeakingPlaceholderSyntax() {
        for language in newLanguages {
            for snippet in SnippetLibrary.builtInSnippets(forLanguage: language) {
                let text = snippet.expand().text
                XCTAssertFalse(text.contains("${"), "\(language) \(snippet.trigger)")
                XCTAssertFalse(text.contains("$0"), "\(language) \(snippet.trigger)")
                XCTAssertFalse(snippet.title.isEmpty, "\(language) \(snippet.trigger)")
            }
        }
    }

    func testPhpSigilStaysLiteral() throws {
        let snippets = SnippetLibrary.builtInSnippets(forLanguage: "php")
        let foreach = try XCTUnwrap(snippets.first { $0.trigger == "foreach" })
        XCTAssertTrue(foreach.expand().text.hasPrefix("foreach ($items as $item) {"))
    }

    func testRubyDefinitionSnippetEndsWithEnd() throws {
        let snippets = SnippetLibrary.builtInSnippets(forLanguage: "ruby")
        let def = try XCTUnwrap(snippets.first { $0.trigger == "def" })
        XCTAssertTrue(def.expand().text.hasSuffix("end"))
    }

    func testFileIconsForBuildAndConfigNames() {
        XCTAssertEqual(FileIcons.symbol(forFileNamed: "Jenkinsfile"), "hammer")
        XCTAssertEqual(FileIcons.symbol(forFileNamed: "Vagrantfile"), "hammer")
        XCTAssertEqual(FileIcons.symbol(forFileNamed: ".env"), "gearshape")
        XCTAssertEqual(FileIcons.symbol(forFileNamed: ".editorconfig"), "gearshape")
        XCTAssertEqual(FileIcons.symbol(forFileNamed: ".dockerignore"), "arrow.triangle.branch")
    }

    func testFileIconsForNewExtensions() {
        let code = "chevron.left.forwardslash.chevron.right"
        XCTAssertEqual(FileIcons.symbol(forFileNamed: "server.ex"), code)
        XCTAssertEqual(FileIcons.symbol(forFileNamed: "Main.hs"), code)
        XCTAssertEqual(FileIcons.symbol(forFileNamed: "main.tf"), "gearshape")
        XCTAssertEqual(FileIcons.symbol(forFileNamed: "flow.mmd"), "point.3.connected.trianglepath.dotted")
        XCTAssertEqual(FileIcons.symbol(forFileNamed: "change.diff"), "plusminus")
        XCTAssertEqual(FileIcons.symbol(forFileNamed: "notes.rst"), "doc.text")
    }

    func testFileIconsFallBackForUnknownExtension() {
        XCTAssertEqual(FileIcons.symbol(forFileNamed: "mystery.zzqq"), "doc")
    }

    func testLanguageNamesForNewIds() {
        XCTAssertEqual(FileIcons.languageName(for: "gcode"), "G-code")
        XCTAssertEqual(FileIcons.languageName(for: "github-actions"), "GitHub Actions")
        XCTAssertEqual(FileIcons.languageName(for: "fsharp"), "F#")
        XCTAssertEqual(FileIcons.languageName(for: nil), "Plain Text")
    }
}
