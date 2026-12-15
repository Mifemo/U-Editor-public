import XCTest
@testable import UEditorKit

final class RecentItemsStoreTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suiteName = "RecentItemsStoreTests"

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    func testAddingMovesToFrontWithoutDuplicates() {
        XCTAssertEqual(RecentItemsStore.adding("b", to: ["a", "b", "c"]), ["b", "a", "c"])
        XCTAssertEqual(RecentItemsStore.adding("d", to: ["a"]), ["d", "a"])
    }

    func testAddingIsCapped() {
        let full = (0..<RecentItemsStore.limit).map { "/p\($0)" }
        let result = RecentItemsStore.adding("/new", to: full)
        XCTAssertEqual(result.count, RecentItemsStore.limit)
        XCTAssertEqual(result.first, "/new")
        XCTAssertFalse(result.contains(full.last!))
    }

    func testPersistsAndRemoves() {
        let store = RecentItemsStore(defaults: defaults)
        store.addProject("/tmp/project")
        store.addFile("/tmp/notes.md")
        XCTAssertEqual(RecentItemsStore(defaults: defaults).projects, ["/tmp/project"])
        XCTAssertEqual(RecentItemsStore(defaults: defaults).files, ["/tmp/notes.md"])
        store.remove("/tmp/notes.md")
        XCTAssertTrue(RecentItemsStore(defaults: defaults).files.isEmpty)
    }
}

final class NewFileTemplateTests: XCTestCase {
    func testIdsAreUnique() {
        let ids = NewFileTemplate.all.map(\.id)
        XCTAssertEqual(ids.count, Set(ids).count)
    }

    func testStartersAreListedAndNeverWinExtensionLookup() {
        XCTAssertFalse(NewFileTemplate.starters.isEmpty)
        XCTAssertTrue(NewFileTemplate.starters.allSatisfy { $0.category == .starters && $0.id.hasPrefix("starter-") && !$0.contents.isEmpty })
        XCTAssertEqual(NewFileTemplate.template(forExtension: "py")?.id, "blank-py")
    }

    func testLookupByExtensionPrefersBlankTemplate() {
        XCTAssertEqual(NewFileTemplate.template(forExtension: "md")?.id, "blank-md")
        XCTAssertEqual(NewFileTemplate.template(forExtension: "TEX")?.id, "blank-tex")
        XCTAssertEqual(NewFileTemplate.template(forExtension: "py")?.id, "blank-py")
        XCTAssertNil(NewFileTemplate.template(forExtension: "nope"))
    }

    func testDocumentTemplatesHaveContents() {
        for id in ["readme", "article", "report", "notes", "letter", "beamer"] {
            XCTAssertFalse(NewFileTemplate.template(id: id)?.contents.isEmpty ?? true, id)
        }
    }

    func testCalculationTemplatesProduceResults() {
        let options = CalcOptions(enabled: true, inline: true, blocks: true, tables: true, fractionDigits: 2)
        let sheet = NewFileTemplate.template(id: "calc")!
        let sheetResults = CalcAnalyzer.annotations(for: sheet.contents, languageId: "markdown", options: options)
        XCTAssertTrue(sheetResults.contains { $0.kind == .table && $0.text == "1270" })
        XCTAssertTrue(sheetResults.contains { $0.kind == .inline && $0.text == "23.8" })

        let calculator = NewFileTemplate.template(id: "blank-calc")!
        let values = CalcAnalyzer.annotations(for: calculator.contents, languageId: "calc", options: options)
            .filter { $0.kind == .value }.map(\.text)
        XCTAssertEqual(values, ["950", "320", "85", "1355", "16260", "1104.15"])
    }
}

final class HeadingExtractorTests: XCTestCase {
    func testMarkdownHeadingsSkipCodeFences() {
        let text = "# Title\n\n```\n# not a heading\n```\n## Section\nSub\n---\n"
        let headings = HeadingExtractor.headings(in: text, languageId: "markdown")
        XCTAssertEqual(headings.map(\.level), [1, 2, 2])
        XCTAssertEqual(headings.map(\.lineIndex), [0, 5, 6])
    }

    func testLaTeXSections() {
        let text = "\\section{Intro}\n% \\section{Hidden}\n\\subsection*{Details}\n"
        let headings = HeadingExtractor.headings(in: text, languageId: "latex")
        XCTAssertEqual(headings.map(\.title), ["Intro", "Details"])
    }

    func testHTMLHeadingsAreCaseInsensitiveAndUnicodeSafe() {
        // "İ" lowercases to two scalars; slicing the original line with indices of the lowercased one used to crash.
        let text = "<H1 id=\"top\">İstanbul &amp; more</H1>\n<p>x</p>\n<h2>Next</h2>"
        let headings = HeadingExtractor.headings(in: text, languageId: "html")
        XCTAssertEqual(headings.map(\.title), ["İstanbul & more", "Next"])
        XCTAssertEqual(headings.first?.anchor, "top")
    }

    func testCodeHasNoHeadings() {
        XCTAssertTrue(HeadingExtractor.headings(in: "# comment", languageId: "python").isEmpty)
    }

    func testRecentMenuTitlesShowFolderOnlyForDuplicateNames() {
        let paths = ["/tmp/a/README.md", "/tmp/b/README.md", "/tmp/a/notes.md"]
        XCTAssertEqual(RecentItemsStore.menuTitle(for: paths[0], among: paths), "README.md — /tmp/a")
        XCTAssertEqual(RecentItemsStore.menuTitle(for: paths[1], among: paths), "README.md — /tmp/b")
        XCTAssertEqual(RecentItemsStore.menuTitle(for: paths[2], among: paths), "notes.md")
    }
}
