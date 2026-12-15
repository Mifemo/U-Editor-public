import XCTest
@testable import FormatKit

final class OfficeReadTests: XCTestCase {
    private func zip(_ entries: [String: String]) -> MemoryZipArchive {
        MemoryZipArchive(entries: entries.keys.sorted().map { (name: $0, data: Data(entries[$0]!.utf8)) })
    }

    private let w = "xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\""

    // MARK: DOCX

    private func docx(body: String, styles: String = "", numbering: String = "", rels: String = "") -> MemoryZipArchive {
        zip([
            "word/document.xml": "<w:document \(w)><w:body>\(body)</w:body></w:document>",
            "word/styles.xml": "<w:styles \(w)>\(styles)</w:styles>",
            "word/numbering.xml": "<w:numbering \(w)>\(numbering)</w:numbering>",
            "word/_rels/document.xml.rels": "<Relationships>\(rels)</Relationships>",
        ])
    }

    func testDocxHeadingsAndInlineFormatting() throws {
        let styles = "<w:style w:styleId=\"Heading1\"><w:name w:val=\"heading 1\"/></w:style>"
            + "<w:style w:styleId=\"H2\"><w:name w:val=\"Sub\"/><w:pPr><w:outlineLvl w:val=\"1\"/></w:pPr></w:style>"
        let body = "<w:p><w:pPr><w:pStyle w:val=\"Heading1\"/></w:pPr><w:r><w:t>Title</w:t></w:r></w:p>"
            + "<w:p><w:pPr><w:pStyle w:val=\"H2\"/></w:pPr><w:r><w:t>Part</w:t></w:r></w:p>"
            + "<w:p><w:r><w:t xml:space=\"preserve\">Plain </w:t></w:r><w:r><w:rPr><w:b/></w:rPr><w:t>bold</w:t></w:r>"
            + "<w:r><w:rPr><w:i/></w:rPr><w:t xml:space=\"preserve\"> it</w:t></w:r><w:r><w:rPr><w:strike/></w:rPr><w:t> x</w:t></w:r></w:p>"
        let md = try DocxReader.markdown(from: docx(body: body, styles: styles))
        XCTAssertEqual(md, "# Title\n\n## Part\n\nPlain **bold** *it* ~~x~~\n")
    }

    func testDocxListsLinksAndImages() throws {
        let numbering = "<w:abstractNum w:abstractNumId=\"0\"><w:lvl w:ilvl=\"0\"><w:numFmt w:val=\"bullet\"/></w:lvl></w:abstractNum>"
            + "<w:abstractNum w:abstractNumId=\"1\"><w:lvl w:ilvl=\"0\"><w:numFmt w:val=\"decimal\"/></w:lvl></w:abstractNum>"
            + "<w:num w:numId=\"1\"><w:abstractNumId w:val=\"0\"/></w:num><w:num w:numId=\"2\"><w:abstractNumId w:val=\"1\"/></w:num>"
        func item(_ num: String, _ lvl: Int, _ text: String) -> String {
            "<w:p><w:pPr><w:numPr><w:ilvl w:val=\"\(lvl)\"/><w:numId w:val=\"\(num)\"/></w:numPr></w:pPr><w:r><w:t>\(text)</w:t></w:r></w:p>"
        }
        let body = item("1", 0, "one") + item("1", 1, "nested") + item("2", 0, "first")
            + "<w:p><w:hyperlink r:id=\"rId9\"><w:r><w:t>site</w:t></w:r></w:hyperlink></w:p>"
            + "<w:p><w:r><w:drawing><wp:docPr xmlns:wp=\"x\" descr=\"A cat\"/><a:blip xmlns:a=\"y\" r:embed=\"rId8\"/></w:drawing></w:r></w:p>"
        let rels = "<Relationship Id=\"rId9\" Type=\"hyperlink\" Target=\"https://example.com\" TargetMode=\"External\"/>"
            + "<Relationship Id=\"rId8\" Type=\"image\" Target=\"media/cat.png\"/>"
        let md = try DocxReader.markdown(from: docx(body: body, numbering: numbering, rels: rels))
        XCTAssertEqual(md, "- one\n    - nested\n1. first\n\n[site](https://example.com)\n\n![A cat](media/cat.png)\n")
    }

    func testDocxTableAndEscaping() throws {
        let cell = { (t: String) in "<w:tc><w:p><w:r><w:t>\(t)</w:t></w:r></w:p></w:tc>" }
        let body = "<w:tbl><w:tr>\(cell("A"))\(cell("B"))</w:tr><w:tr>\(cell("1"))\(cell("x|y"))</w:tr></w:tbl>"
            + "<w:p><w:r><w:t>snake_case *star*</w:t></w:r></w:p>"
        let md = try DocxReader.markdown(from: docx(body: body))
        XCTAssertEqual(md, "| A | B |\n| --- | --- |\n| 1 | x\\|y |\n\nsnake\\_case \\*star\\*\n")
    }

    func testDocxMissingDocumentThrows() {
        XCTAssertThrowsError(try DocxReader.markdown(from: zip(["other.xml": "<a/>"])))
    }

    // MARK: ODT / FODT

    private let office = "xmlns:office=\"o\" xmlns:text=\"t\" xmlns:style=\"s\" xmlns:fo=\"f\" xmlns:table=\"tb\" xmlns:xlink=\"x\" xmlns:draw=\"d\" xmlns:presentation=\"p\""

    func testODTHeadingsSpansListsAndLinks() throws {
        let content = """
        <office:document-content \(office)><office:automatic-styles>
        <style:style style:name="T1" style:family="text"><style:text-properties fo:font-weight="bold"/></style:style>
        <style:style style:name="T2" style:family="text"><style:text-properties fo:font-style="italic"/></style:style>
        <text:list-style style:name="L1"><text:list-level-style-number text:level="1"/></text:list-style>
        </office:automatic-styles><office:body><office:text>
        <text:h text:outline-level="2">Intro</text:h>
        <text:p>Hello <text:span text:style-name="T1">bold</text:span> and <text:span text:style-name="T2">it</text:span><text:s text:c="2"/>end <text:a xlink:href="http://a.b">link</text:a></text:p>
        <text:list text:style-name="L1"><text:list-item><text:p>one</text:p></text:list-item><text:list-item><text:p>two</text:p></text:list-item></text:list>
        <text:p>mid</text:p>
        <text:list><text:list-item><text:p>dot</text:p></text:list-item></text:list>
        </office:text></office:body></office:document-content>
        """
        let md = try OpenDocumentReader.markdown(fromODT: zip(["content.xml": content]))
        XCTAssertEqual(md, "## Intro\n\nHello **bold** and *it*  end [link](http://a.b)\n\n1. one\n1. two\n\nmid\n\n- dot\n")
    }

    func testFODTAndTable() throws {
        let xml = """
        <office:document \(office)><office:body><office:text>
        <text:p>Top</text:p>
        <table:table><table:table-row><table:table-cell><text:p>H1</text:p></table:table-cell><table:table-cell><text:p>H2</text:p></table:table-cell></table:table-row>
        <table:table-row><table:table-cell><text:p>a</text:p></table:table-cell><table:table-cell><text:p>b</text:p></table:table-cell></table:table-row></table:table>
        </office:text></office:body></office:document>
        """
        let md = try OpenDocumentReader.markdown(fromFODT: Data(xml.utf8))
        XCTAssertEqual(md, "Top\n\n| H1 | H2 |\n| --- | --- |\n| a | b |\n")
    }

    // MARK: XLSX / ODS

    func testXLSXSharedInlineNumbersBooleansAndDates() throws {
        let archive = zip([
            "xl/workbook.xml": "<workbook xmlns:r=\"r\"><sheets><sheet name=\"Data\" sheetId=\"1\" r:id=\"rId1\"/></sheets></workbook>",
            "xl/_rels/workbook.xml.rels": "<Relationships><Relationship Id=\"rId1\" Type=\"worksheet\" Target=\"worksheets/sheet1.xml\"/></Relationships>",
            "xl/sharedStrings.xml": "<sst><si><t>Name</t></si><si><r><t>Rich</t></r><r><t> Text</t></r></si><si><t>Date</t></si></sst>",
            "xl/styles.xml": "<styleSheet><numFmts><numFmt numFmtId=\"164\" formatCode=\"dd/mm/yyyy\"/></numFmts><cellXfs><xf numFmtId=\"0\"/><xf numFmtId=\"14\"/><xf numFmtId=\"164\"/></cellXfs></styleSheet>",
            "xl/worksheets/sheet1.xml": """
            <worksheet><sheetData>
            <row r="1"><c r="A1" t="s"><v>0</v></c><c r="C1" t="s"><v>2</v></c></row>
            <row r="2"><c r="A2" t="s"><v>1</v></c><c r="B2"><v>3.5</v></c><c r="C2" s="1"><v>45000</v></c></row>
            <row r="4"><c r="A4" t="inlineStr"><is><t>inline</t></is></c><c r="B4" t="b"><v>1</v></c><c r="C4" s="2"><v>45000.5</v></c></row>
            </sheetData></worksheet>
            """,
        ])
        let sheets = try SpreadsheetReader.sheets(fromXLSX: archive)
        XCTAssertEqual(sheets.count, 1)
        XCTAssertEqual(sheets[0].name, "Data")
        XCTAssertEqual(sheets[0].table.header, ["Name", "", "Date"])
        XCTAssertEqual(sheets[0].table.rows, [["Rich Text", "3.5", "2023-03-15"], [], ["inline", "TRUE", "2023-03-15 12:00:00"]])
    }

    func testExcelDateConversion() {
        XCTAssertEqual(SpreadsheetReader.dateString(serial: 1), "1900-01-01")
        XCTAssertEqual(SpreadsheetReader.dateString(serial: 61), "1900-03-01")
        XCTAssertEqual(SpreadsheetReader.dateString(serial: 25569), "1970-01-01")
        XCTAssertEqual(SpreadsheetReader.dateString(serial: 0.75), "18:00:00")
        XCTAssertEqual(SpreadsheetReader.dateString(serial: 1462, date1904: true), "1908-01-02")
        XCTAssertEqual(SpreadsheetReader.columnIndex("AB12"), 27)
        XCTAssertTrue(SpreadsheetReader.isDateFormat("yyyy-mm-dd hh:mm"))
        XCTAssertFalse(SpreadsheetReader.isDateFormat("#,##0.00 \"days\" [Red]"))
    }

    func testODSValues() throws {
        let content = """
        <office:document-content \(office)><office:body><office:spreadsheet>
        <table:table table:name="S1"><table:table-row>
        <table:table-cell office:value-type="string"><text:p>Item</text:p></table:table-cell>
        <table:table-cell office:value-type="string"><text:p>Qty</text:p></table:table-cell></table:table-row>
        <table:table-row><table:table-cell office:value-type="string"><text:p>Pen</text:p></table:table-cell>
        <table:table-cell office:value-type="float" office:value="12"><text:p>12,00</text:p></table:table-cell>
        <table:table-cell table:number-columns-repeated="1000"/></table:table-row></table:table>
        </office:spreadsheet></office:body></office:document-content>
        """
        let sheets = try OpenDocumentReader.sheets(fromODS: zip(["content.xml": content]))
        XCTAssertEqual(sheets.first?.table, TableModel(header: ["Item", "Qty"], rows: [["Pen", "12"]]))
    }

    func testMultiSheetDocumentIsMarkdown() {
        let sheets = [SheetTable(name: "A", table: TableModel(header: ["x"], rows: [["1"]])),
                      SheetTable(name: "B", table: TableModel(header: ["y"], rows: [["2"]]))]
        guard case .markdown(let md) = SheetDocument.make(sheets) else { return XCTFail("expected markdown") }
        XCTAssertTrue(md.contains("## A") && md.contains("## B"))
        if case .table(let table) = SheetDocument.make([sheets[0]]) { XCTAssertEqual(table.header, ["x"]) } else { XCTFail("expected table") }
    }

    // MARK: PPTX / ODP / EPUB / iWork

    func testPPTXOutlineWithNotes() throws {
        let ns = "xmlns:p=\"p\" xmlns:a=\"a\" xmlns:r=\"r\""
        func shape(_ type: String, _ paragraphs: [String]) -> String {
            "<p:sp><p:nvSpPr><p:nvPr><p:ph type=\"\(type)\"/></p:nvPr></p:nvSpPr><p:txBody>"
                + paragraphs.map { "<a:p><a:r><a:t>\($0)</a:t></a:r></a:p>" }.joined() + "</p:txBody></p:sp>"
        }
        let archive = zip([
            "ppt/presentation.xml": "<p:presentation \(ns)><p:sldIdLst><p:sldId id=\"256\" r:id=\"rId2\"/></p:sldIdLst></p:presentation>",
            "ppt/_rels/presentation.xml.rels": "<Relationships><Relationship Id=\"rId2\" Type=\"slide\" Target=\"slides/slide1.xml\"/></Relationships>",
            "ppt/slides/slide1.xml": "<p:sld \(ns)><p:cSld><p:spTree>\(shape("title", ["Welcome"]))\(shape("body", ["Point A", "Point B"]))\(shape("sldNum", ["1"]))</p:spTree></p:cSld></p:sld>",
            "ppt/slides/_rels/slide1.xml.rels": "<Relationships><Relationship Id=\"rId1\" Type=\"http://x/relationships/notesSlide\" Target=\"../notesSlides/notesSlide1.xml\"/></Relationships>",
            "ppt/notesSlides/notesSlide1.xml": "<p:notes \(ns)><p:cSld><p:spTree>\(shape("body", ["Say hi"]))</p:spTree></p:cSld></p:notes>",
        ])
        let md = try PresentationReader.markdown(fromPPTX: archive)
        XCTAssertEqual(md, "## Slide 1: Welcome\n\n- Point A\n- Point B\n\n> **Notes**\n> Say hi\n")
    }

    func testODPOutline() throws {
        let content = """
        <office:document-content \(office)><office:body><office:presentation>
        <draw:page draw:name="p1">
        <draw:frame presentation:class="title"><draw:text-box><text:p>Deck</text:p></draw:text-box></draw:frame>
        <draw:frame presentation:class="outline"><draw:text-box><text:list><text:list-item><text:p>Item</text:p></text:list-item></text:list></draw:text-box></draw:frame>
        <presentation:notes><draw:frame presentation:class="notes"><draw:text-box><text:p>Note</text:p></draw:text-box></draw:frame></presentation:notes>
        </draw:page></office:presentation></office:body></office:document-content>
        """
        let md = try PresentationReader.markdown(fromODP: zip(["content.xml": content]))
        XCTAssertEqual(md, "## Slide 1: Deck\n\n- Item\n\n> **Notes**\n> Note\n")
    }

    func testEPUBSpineOrderAndBody() throws {
        let archive = zip([
            "META-INF/container.xml": "<container><rootfiles><rootfile full-path=\"OEBPS/content.opf\"/></rootfiles></container>",
            "OEBPS/content.opf": "<package xmlns:dc=\"d\"><metadata><dc:title>Book</dc:title><dc:creator>Ann</dc:creator></metadata><manifest><item id=\"a\" href=\"ch1.xhtml\"/><item id=\"b\" href=\"text/ch2.xhtml\"/></manifest><spine><itemref idref=\"b\"/><itemref idref=\"a\"/></spine></package>",
            "OEBPS/ch1.xhtml": "<html><head><title>IGNORED</title></head><body><h1>One</h1><p>First</p></body></html>",
            "OEBPS/text/ch2.xhtml": "<html><body><h1>Two</h1></body></html>",
        ])
        let md = try EpubReader.markdown(from: archive)
        XCTAssertFalse(md.contains("IGNORED"))
        XCTAssertTrue(md.hasPrefix("# Book\n\n*Ann*"))
        let two = try XCTUnwrap(md.range(of: "Two"))
        let one = try XCTUnwrap(md.range(of: "One"))
        XCTAssertTrue(two.lowerBound < one.lowerBound)
    }

    func testIWorkIndexXMLAndPreview() {
        let withText = zip(["index.xml": "<sf:document xmlns:sf=\"s\"><sf:p>Hello</sf:p><sf:p> </sf:p><sf:p>World</sf:p></sf:document>"])
        XCTAssertEqual(IWorkReader.markdown(from: withText), "Hello\n\nWorld\n")
        let preview = zip(["QuickLook/Preview.pdf": "%PDF-1.4"])
        XCTAssertEqual(IWorkReader.markdown(from: preview), "")
        XCTAssertEqual(IWorkReader.previewPDF(from: preview), Data("%PDF-1.4".utf8))
    }

    // MARK: Google, registry, converter

    func testGoogleLinks() throws {
        let doc = try GoogleLink.parse(Data("{\"url\":\"https://docs.google.com/document/d/ABC/edit\",\"doc_id\":\"ABC\"}".utf8), kind: .document)
        XCTAssertEqual(doc.url.absoluteString, "https://docs.google.com/document/d/ABC/edit")
        XCTAssertEqual(doc.exportURL?.absoluteString, "https://docs.google.com/document/d/ABC/export?format=docx")
        let sheet = try GoogleLink.parse(Data("{\"resource_id\":\"spreadsheet:XYZ\"}".utf8), kind: .spreadsheet)
        XCTAssertEqual(sheet.url.absoluteString, "https://docs.google.com/spreadsheets/d/XYZ/edit")
        XCTAssertTrue(doc.markdown.contains("[Open in browser]"))
        XCTAssertThrowsError(try GoogleLink.parse(Data("nope".utf8), kind: .document))
        XCTAssertEqual(GoogleLink.kind(forExtension: "GSLIDES"), .presentation)
    }

    func testRegistryKnowsOfficeExtensions() {
        for ext in ["docx", "odt", "fodt", "xlsx", "ods", "pptx", "odp", "epub", "pages", "numbers", "key", "doc", "xls", "ppt", "gdoc", "gsheet", "gslides"] {
            XCTAssertNotNil(FormatRegistry.standard.format(forExtension: ext), ext)
        }
        XCTAssertThrowsError(try OfficeFormat(kind: .docx).read(Data("not a zip".utf8)))
    }

    func testFODTThroughRegistryAndConverterCSV() throws {
        let xml = "<office:document xmlns:office=\"o\" xmlns:text=\"t\"><office:body><office:text><text:p>Hi</text:p></office:text></office:body></office:document>"
        XCTAssertEqual(try FormatRegistry.standard.markdown(fileName: "a.fodt", data: Data(xml.utf8)), "Hi\n")
        let table = FormatDocument.table(TableModel(header: ["a", "b"], rows: [["x,y", "q\"z"]]))
        let csv = try FormatConverter.render(table, toExtension: "csv")
        XCTAssertEqual(String(decoding: csv, as: UTF8.self), "a,b\r\n\"x,y\",\"q\"\"z\"\r\n")
        XCTAssertThrowsError(try FormatConverter.render(.markdown("x"), toExtension: "csv"))
        XCTAssertThrowsError(try FormatConverter.render(.markdown("x"), toExtension: "docx"))
    }

    func testShellZipRoundTripIntoDocx() throws {
        guard ExternalTool.find("zip") != nil, ExternalTool.find("unzip") != nil else { throw XCTSkip("zip/unzip missing") }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("office-\(UUID().uuidString).zip")
        defer { try? FileManager.default.removeItem(at: url) }
        let xml = "<w:document \(w)><w:body><w:p><w:r><w:t>Zipped</w:t></w:r></w:p></w:body></w:document>"
        try ShellZipArchive.write(entries: [("word/document.xml", Data(xml.utf8))], to: url)
        XCTAssertEqual(try FormatRegistry.standard.markdown(fileName: "x.docx", data: Data(contentsOf: url)), "Zipped\n")
    }
}
