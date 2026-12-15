import XCTest
@testable import FormatKit

final class WriterTests: XCTestCase {
    private let sample = """
    # Title

    Some **bold** and *italic* with ~~gone~~ and `code` and [a link](https://example.com/x?a=1&b=2).

    ## List

    - one
        - nested
    - two

    1. first
    2. second

    > quoted text

    | Name | Qty |
    | --- | --- |
    | Ann | 3 |
    """

    private func archive(_ entries: [(name: String, data: Data)]) -> MemoryZipArchive {
        MemoryZipArchive(entries: entries)
    }

    func testModelParsesBlocks() {
        let blocks = MarkdownModel.parse(sample)
        XCTAssertEqual(blocks.count, 7)
        if case .heading(1, let runs) = blocks[0] { XCTAssertEqual(MarkdownModel.plain(runs), "Title") } else { XCTFail("heading") }
        if case .list(let ordered, let items) = blocks[3] {
            XCTAssertFalse(ordered)
            XCTAssertEqual(items.map { $0.depth }, [0, 1, 0])
        } else { XCTFail("list") }
        if case .table(let header, let rows) = blocks[6] {
            XCTAssertEqual(header.count, 2)
            XCTAssertEqual(rows.count, 1)
        } else { XCTFail("table") }
    }

    func testInlineStyles() {
        let runs = MarkdownModel.inline("a **b** *c* ~~d~~ `e` [f](u)")
        XCTAssertTrue(runs.contains { $0.text == "b" && $0.bold })
        XCTAssertTrue(runs.contains { $0.text == "c" && $0.italic })
        XCTAssertTrue(runs.contains { $0.text == "d" && $0.strike })
        XCTAssertTrue(runs.contains { $0.text == "e" && $0.code })
        XCTAssertTrue(runs.contains { $0.text == "f" && $0.link == "u" })
        XCTAssertEqual(MarkdownModel.plain(MarkdownModel.inline("snake_case_name")), "snake_case_name")
    }

    func testDocxRoundTrip() throws {
        let entries = DocxWriter.entries(markdown: sample)
        XCTAssertEqual(entries.first?.name, "[Content_Types].xml")
        let md = try DocxReader.markdown(from: archive(entries))
        XCTAssertTrue(md.contains("# Title"))
        XCTAssertTrue(md.contains("## List"))
        XCTAssertTrue(md.contains("**bold**"))
        XCTAssertTrue(md.contains("*italic*"))
        XCTAssertTrue(md.contains("- one"))
        XCTAssertTrue(md.contains("    - nested"))
        XCTAssertTrue(md.contains("1. first"))
        XCTAssertTrue(md.contains("(https://example.com/x?a=1&b=2)"))
        XCTAssertTrue(md.contains("| Name | Qty |"))
        XCTAssertTrue(md.contains("| Ann | 3 |"))
    }

    func testOdtRoundTrip() throws {
        let entries = OpenDocumentWriter.entries(markdown: sample, title: "T")
        XCTAssertEqual(entries.first?.name, "mimetype")
        let md = try OpenDocumentReader.markdown(fromODT: archive(entries))
        XCTAssertTrue(md.contains("# Title"))
        XCTAssertTrue(md.contains("**bold**"))
        XCTAssertTrue(md.contains("- one"))
        XCTAssertTrue(md.contains("    - nested"))
        XCTAssertTrue(md.contains("1. first"))
        XCTAssertTrue(md.contains("| Ann | 3 |"))
    }

    func testEpubRoundTripAndChapters() throws {
        let book = "# One\n\nAlpha text.\n\n# Two\n\nBeta text.\n"
        let entries = EpubWriter.entries(markdown: book, title: "Book", author: "Me", identifier: "urn:test")
        XCTAssertEqual(entries.first?.name, "mimetype")
        XCTAssertEqual(entries.filter { $0.name.hasPrefix("OEBPS/chapter") }.count, 2)
        let md = try EpubReader.markdown(from: archive(entries))
        XCTAssertTrue(md.hasPrefix("# Book"))
        XCTAssertTrue(md.contains("Alpha text."))
        XCTAssertTrue(md.contains("Beta text."))
    }

    func testXMLEscapingInWriters() throws {
        let md = "Tom & <Jerry>"
        let docx = String(decoding: DocxWriter.entries(markdown: md).first { $0.name == "word/document.xml" }!.data, as: UTF8.self)
        XCTAssertTrue(docx.contains("Tom &amp; &lt;Jerry&gt;"))
        XCTAssertEqual(MarkdownExportFormat.allCases.map { $0.fileExtension }, ["docx", "odt", "epub"])
    }

    // MARK: Diagrams

    func testPreviewToolLookup() {
        XCTAssertEqual(PreviewTool.forExtension(".PUML")?.id, "plantuml")
        XCTAssertEqual(PreviewTool.forExtension("gv")?.id, "graphviz")
        XCTAssertEqual(PreviewTool.forExtension("typ")?.output, .pdf)
        XCTAssertNil(PreviewTool.forExtension("zzz"))
        XCTAssertEqual(Set(PreviewTool.all.map { $0.id }).count, PreviewTool.all.count)
    }

    func testSVGPassThrough() throws {
        let tool = try XCTUnwrap(PreviewTool.forExtension("svg"))
        XCTAssertEqual(try tool.render(Data("<svg/>".utf8)), .svg("<svg/>"))
    }

    func testDrawIOUncompressedToSVG() throws {
        let xml = """
        <mxfile><diagram name="P"><mxGraphModel><root><mxCell id="0"/><mxCell id="1" parent="0"/>\
        <mxCell id="a" value="Start &amp; go" style="ellipse;fillColor=#ff0000;" vertex="1" parent="1"><mxGeometry x="10" y="10" width="80" height="40" as="geometry"/></mxCell>\
        <mxCell id="b" value="End" style="rounded=1;" vertex="1" parent="1"><mxGeometry x="200" y="10" width="80" height="40" as="geometry"/></mxCell>\
        <mxCell id="e" edge="1" source="a" target="b" parent="1"><mxGeometry relative="1" as="geometry"/></mxCell>\
        </root></mxGraphModel></diagram></mxfile>
        """
        let svg = try DrawIO.svg(from: Data(xml.utf8))
        XCTAssertTrue(svg.hasPrefix("<svg"))
        XCTAssertTrue(svg.contains("<ellipse"))
        XCTAssertTrue(svg.contains("<rect"))
        XCTAssertTrue(svg.contains("<line"))
        XCTAssertTrue(svg.contains("Start &amp; go"))
        XCTAssertEqual(DrawIO.plainLabel("a<br>b&nbsp;c"), "a b c")
    }

    // MARK: Fountain

    func testFountainParse() {
        let source = """
        Title: Big Fish
        Author: Ann

        INT. HOUSE - DAY

        Bob walks in.

        BOB (V.O.)
        (quietly)
        Hello there.

        CUT TO:

        > THE END <
        """
        let script = Fountain.parse(source)
        XCTAssertEqual(script.titlePage.first?.key, "Title")
        XCTAssertEqual(script.titlePage.first?.value, "Big Fish")
        XCTAssertEqual(script.scenes, ["INT. HOUSE - DAY"])
        let kinds = script.elements.map { $0.kind }
        XCTAssertEqual(kinds, [.sceneHeading, .action, .character, .parenthetical, .dialogue, .transition, .centered])
        XCTAssertEqual(script.elements[2].text, "BOB (V.O.)")
        XCTAssertEqual(script.elements[6].text, "THE END")
        let md = Fountain.markdown(script)
        XCTAssertTrue(md.hasPrefix("# Big Fish"))
        XCTAssertTrue(md.contains("## INT. HOUSE - DAY"))
        XCTAssertTrue(md.contains("**BOB (V.O.)**  \n*(quietly)*  \nHello there."))
    }

    func testFountainForcedAndNotes() {
        let script = Fountain.parse(".SNEAK\n\n@McCLANE\nYippee [[note]] ki\n\n/* hidden */\n===\n# Act One\n= short")
        XCTAssertEqual(script.elements.map { $0.kind }, [.sceneHeading, .character, .dialogue, .pageBreak, .section, .synopsis])
        XCTAssertEqual(script.elements[1].text, "McCLANE")
        XCTAssertEqual(script.elements[2].text, "Yippee  ki")
        XCTAssertNotNil(FormatRegistry.standard.format(forExtension: "fountain"))
    }

    // MARK: Log

    func testLogLevelDetection() {
        XCTAssertEqual(LogParser.detectLevel("2024-05-01 12:00:00 [ERROR] boom"), .error)
        XCTAssertEqual(LogParser.detectLevel("2024-05-01T12:00:00Z WARN disk low"), .warning)
        XCTAssertEqual(LogParser.detectLevel("ts=1 level=debug msg=x"), .debug)
        XCTAssertEqual(LogParser.detectLevel("05-01 12:00:00.123 1234 5678 E/Tag: crash"), .error)
        XCTAssertEqual(LogParser.detectLevel("<Critical> out of memory"), .critical)
        XCTAssertNil(LogParser.detectLevel("an error occurred somewhere"))
    }

    func testLogParseContinuationAndFilter() {
        let text = "2024-05-01 10:00:00 INFO start\n2024-05-01 10:00:01 ERROR failed\n    at Foo.bar(Foo.java:1)\nplain line\n"
        let entries = LogParser.parse(text)
        XCTAssertEqual(entries.count, 4)
        XCTAssertEqual(entries[0].timestamp, "2024-05-01 10:00:00")
        XCTAssertEqual(entries[2].level, .error)
        XCTAssertTrue(entries[2].isContinuation)
        XCTAssertNil(entries[3].level)
        XCTAssertEqual(LogFilter(minimumLevel: .error).apply(entries).map { $0.lineNumber }, [2, 3, 4])
        XCTAssertEqual(LogFilter(query: "START").apply(entries).count, 1)
        XCTAssertFalse(LogFilter().isActive)
        let counts = logLevelCounts(entries)
        XCTAssertEqual(counts[.info], 1)
        XCTAssertEqual(counts[.error], 1)
    }

    func testLogTailStateReadsAppendedAndTruncated() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("tail-\(UUID().uuidString).log")
        defer { try? FileManager.default.removeItem(at: url) }
        try Data("one\n".utf8).write(to: url)
        var state = LogTailState()
        XCTAssertEqual(state.readNew(from: url), "one\n")
        XCTAssertNil(state.readNew(from: url))
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("two\n".utf8))
        try handle.close()
        XCTAssertEqual(state.readNew(from: url), "two\n")
        try Data("x\n".utf8).write(to: url)
        XCTAssertEqual(state.readNew(from: url), "x\n")
    }
}

final class FormatExportTests: XCTestCase {
    func testFirstTable() {
        let table = FormatExport.firstTable(in: "intro\n\n| A | B |\n| --- | --- |\n| 1 | 2 |\n| 3 | 4 |\n\nend")
        XCTAssertEqual(table, TableModel(header: ["A", "B"], rows: [["1", "2"], ["3", "4"]]))
        XCTAssertNil(FormatExport.firstTable(in: "no table"))
    }

    func testCanWrite() {
        XCTAssertTrue(FormatExport.canWrite(targetExtension: "docx"))
        XCTAssertTrue(FormatExport.canWrite(targetExtension: "csv"))
        XCTAssertTrue(FormatExport.canWrite(targetExtension: "json", sourceExtension: "json"))
        XCTAssertFalse(FormatExport.canWrite(targetExtension: "docx", sourceExtension: "json"))
    }

    func testCSVFromMarkdownTable() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("fe-\(UUID().uuidString).csv")
        defer { try? FileManager.default.removeItem(at: url) }
        try FormatExport.write(text: "| A | B |\n|---|---|\n| 1 | 2 |\n", to: url)
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "A,B\r\n1,2\r\n")
    }

    func testUnsupportedThrows() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("fe.xyz")
        XCTAssertThrowsError(try FormatExport.write(text: "x", to: url))
    }
}
