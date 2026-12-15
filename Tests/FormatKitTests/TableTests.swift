import XCTest
@testable import FormatKit

final class TableTests: XCTestCase {
    private func data(_ s: String) -> Data { Data(s.utf8) }

    func testParseQuotedFieldsAndLineBreaks() {
        let rows = CSVParser.parse("a,b\n\"x,1\",\"he said \"\"hi\"\"\"\n\"two\nlines\",z\n", dialect: .comma)
        XCTAssertEqual(rows, [["a", "b"], ["x,1", "he said \"hi\""], ["two\nlines", "z"]])
    }

    func testParseCRLFBOMAndEmptyLines() {
        var bytes = Data([0xEF, 0xBB, 0xBF])
        bytes.append(data("a,b\r\n\r\n1,\r\n,2"))
        XCTAssertEqual(CSVParser.parse(bytes, dialect: .comma), [["a", "b"], ["1", ""], ["", "2"]])
    }

    func testParseLimitStopsEarly() {
        XCTAssertEqual(CSVParser.parse("1\n2\n3\n", dialect: .comma, limit: 2).count, 2)
    }

    func testQuotedEmptyFieldIsKept() {
        XCTAssertEqual(CSVParser.parse("\"\"\n", dialect: .comma), [[""]])
    }

    func testSniffDelimiters() {
        XCTAssertEqual(CSVSniffer.sniff(data("a;b;c\n1;2;3\n4;5;6\n")).delimiter, ";")
        XCTAssertEqual(CSVSniffer.sniff(data("a\tb\n1\t2\n3\t4\n")).delimiter, "\t")
        XCTAssertEqual(CSVSniffer.sniff(data("a|b|c\n1|2|3\n")).delimiter, "|")
        XCTAssertEqual(CSVSniffer.sniff(data("name,city\nAnn,\"Berlin, DE\"\nBob,Wien\n")).delimiter, ",")
    }

    func testSniffBOMAndLineEnding() {
        var bytes = Data([0xEF, 0xBB, 0xBF])
        bytes.append(data("a,b\r\n1,2\r\n"))
        let dialect = CSVSniffer.sniff(bytes)
        XCTAssertTrue(dialect.hasBOM)
        XCTAssertEqual(dialect.lineEnding, "\r\n")
        XCTAssertEqual(CSVSniffer.sniff(data("a,b\n1,2\n")).lineEnding, "\n")
    }

    func testHeaderDetection() {
        XCTAssertTrue(CSVSniffer.detectHeader([["name", "age"], ["Ann", "3"]]))
        XCTAssertFalse(CSVSniffer.detectHeader([["1", "2"], ["3", "4"]]))
        XCTAssertFalse(CSVSniffer.detectHeader([["a", "a"], ["b", "c"]]))
        XCTAssertFalse(CSVSniffer.detectHeader([["a", ""], ["b", "c"]]))
    }

    func testColumnTypes() {
        XCTAssertEqual(CSVColumnType.of("12"), .integer)
        XCTAssertEqual(CSVColumnType.of("1.5"), .number)
        XCTAssertEqual(CSVColumnType.of("nan"), .text)
        XCTAssertEqual(CSVColumnType.of("TRUE"), .boolean)
        XCTAssertEqual(CSVColumnType.of("2024-02-29"), .date)
        XCTAssertEqual(CSVColumnType.of("2024-13-01"), .text)
        XCTAssertEqual(CSVColumnType.of(" "), .empty)
        let types = CSVColumnType.infer(rows: [["1", "x", ""], ["2.5", "y", ""], ["", "3", ""]], columnCount: 3)
        XCTAssertEqual(types, [.number, .text, .empty])
    }

    func testDocumentWithoutHeaderGetsLetters() {
        var dialect = CSVDialect()
        dialect.hasHeader = false
        let document = CSVDocument.parse("1,2\n3,4\n", dialect: dialect)
        XCTAssertEqual(document.header, ["A", "B"])
        XCTAssertEqual(document.rows.count, 2)
        XCTAssertEqual(CSVDocument.columnLetters(26), "AA")
    }

    func testRoundTripKeepsDialect() {
        let text = "a;b\r\n\"x;1\";\"q\"\"r\"\r\n"
        let document = CSVDocument.parse(data(text))
        XCTAssertEqual(document.dialect.delimiter, ";")
        XCTAssertEqual(String(data: document.serialized(), encoding: .utf8), text)
    }

    func testExcelSafeExport() {
        let out = CSVExporter.serialize(header: ["h"], rows: [["=SUM(A1)"], ["-5"], ["@x"], ["+1+2"], ["ok"]],
                                        dialect: .comma, excelSafe: true)
        XCTAssertEqual(Array(out.prefix(3)), [0xEF, 0xBB, 0xBF])
        let text = String(decoding: out.dropFirst(3), as: UTF8.self)
        XCTAssertEqual(text, "h\r\n'=SUM(A1)\r\n-5\r\n'@x\r\n'+1+2\r\nok\r\n")
    }

    func testExcelDelimiterForLocale() {
        XCTAssertEqual(CSVExporter.excelDelimiter(for: Locale(identifier: "de_DE")), ";")
        XCTAssertEqual(CSVExporter.excelDelimiter(for: Locale(identifier: "en_US")), ",")
    }

    func testSortNumericAndEmptyLast() {
        let rows = [["b", "10"], ["a", "9"], ["c", ""], ["d", "100"]]
        let asc = TableIndex.build(rows: rows, types: [.text, .integer], sort: TableSort(column: 1))
        XCTAssertEqual(asc, [1, 0, 3, 2])
        let desc = TableIndex.build(rows: rows, types: [.text, .integer], sort: TableSort(column: 1, ascending: false))
        XCTAssertEqual(desc, [3, 0, 1, 2])
    }

    func testSortTextNaturalAndStable() {
        let rows = [["item10"], ["Item2"], ["item2"]]
        XCTAssertEqual(TableIndex.build(rows: rows, sort: TableSort(column: 0)), [1, 2, 0])
    }

    func testFilterAllAndOneColumn() {
        let rows = [["Ann", "Berlin"], ["Bob", "Wien"], ["Berta", "Graz"]]
        XCTAssertEqual(TableIndex.build(rows: rows, filter: TableFilter(query: "ber")), [0, 2])
        XCTAssertEqual(TableIndex.build(rows: rows, filter: TableFilter(query: "ber", column: 1)), [0])
        XCTAssertEqual(TableIndex.build(rows: rows, filter: TableFilter(query: "BER", caseSensitive: true)), [])
        let both = TableIndex.build(rows: rows, filter: TableFilter(query: "b"), sort: TableSort(column: 0, ascending: false))
        XCTAssertEqual(both, [1, 2, 0])
    }

    func testCSVFormatRegistered() throws {
        XCTAssertEqual(FormatRegistry.standard.format(forExtension: "tsv")?.id, "csv")
        let format = CSVFormat()
        guard case .table(let table) = try format.read(data("a,b\n1,2\n")) else { return XCTFail("table expected") }
        XCTAssertEqual(table, TableModel(header: ["a", "b"], rows: [["1", "2"]]))
        XCTAssertEqual(String(data: try format.write(.table(table)), encoding: .utf8), "a,b\n1,2\n")
    }

    func testSQLiteHelpers() {
        XCTAssertEqual(SQLiteBrowser.quoteIdentifier("my\"t"), "\"my\"\"t\"")
        XCTAssertEqual(SQLiteBrowser.rowsSQL(table: "t", limit: 10, offset: 5), "SELECT * FROM \"t\" LIMIT 10 OFFSET 5;")
        var header = Data("SQLite format 3".utf8)
        header.append(0)
        XCTAssertTrue(SQLiteBrowser.isSQLite(header))
        XCTAssertFalse(SQLiteBrowser.isSQLite(data("hello")))
    }

    func testParquetHelpers() {
        XCTAssertEqual(ParquetBrowser.literal("it's"), "'it''s'")
        XCTAssertEqual(ParquetBrowser.previewSQL(path: "/a b.parquet", limit: 3),
                       "SELECT * FROM read_parquet('/a b.parquet') LIMIT 3;")
        XCTAssertTrue(ParquetBrowser.isParquet(data("PAR1xxxx")))
    }

    func testXLSXEntriesAndEscaping() throws {
        let table = TableModel(header: ["Name", "Qty"], rows: [["A&B <x>", "12"], ["007", "1.5"]])
        let entries = XLSXWriter.entries(for: table, sheetName: "Re:port*")
        XCTAssertEqual(entries.first?.name, "[Content_Types].xml")
        let sheet = try XCTUnwrap(entries.first { $0.name == "xl/worksheets/sheet1.xml" })
        let xml = String(decoding: sheet.data, as: UTF8.self)
        XCTAssertTrue(xml.contains("A&amp;B &lt;x&gt;"))
        XCTAssertTrue(xml.contains("<c r=\"B2\"><v>12</v></c>"))
        XCTAssertTrue(xml.contains("<c r=\"A3\" t=\"inlineStr\">"))
        XCTAssertTrue(xml.contains("<t xml:space=\"preserve\">007</t>"))
        let workbook = String(decoding: try XCTUnwrap(entries.first { $0.name == "xl/workbook.xml" }).data, as: UTF8.self)
        XCTAssertTrue(workbook.contains("name=\"Report\""))
    }
}
