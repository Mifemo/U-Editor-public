import XCTest
@testable import FormatKit

final class TableExtrasTests: XCTestCase {
    func testODSEntries() {
        let table = TableModel(header: ["n", "t"], rows: [["1", "a<b"], ["007", ""]])
        let entries = ODSWriter.entries(for: table)
        XCTAssertEqual(entries.first?.name, "mimetype")
        let content = String(decoding: entries.first { $0.name == "content.xml" }!.data, as: UTF8.self)
        XCTAssertTrue(content.contains("office:value-type=\"float\" office:value=\"1\""))
        XCTAssertTrue(content.contains("a&lt;b"))
        XCTAssertTrue(content.contains("<text:p>007</text:p>"))
        XCTAssertFalse(content.contains("office:value=\"007\""))
    }

    func testRainbowSpansColumnsAndQuotes() {
        let spans = RainbowCSV.spans(in: "a,\"b,c\"\nd,,e", dialect: .comma)
        XCTAssertEqual(spans, [
            RainbowSpan(location: 0, length: 1, column: 0),
            RainbowSpan(location: 2, length: 5, column: 1),
            RainbowSpan(location: 8, length: 1, column: 0),
            RainbowSpan(location: 11, length: 1, column: 2),
        ])
    }

    func testRainbowRecordLimit() {
        XCTAssertEqual(RainbowCSV.spans(in: "a\nb\nc\n", dialect: .comma, maxRecords: 2).count, 2)
    }

    func testLoadFileStopsAtRowLimit() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("stream-\(UUID().uuidString).csv")
        defer { try? FileManager.default.removeItem(at: url) }
        let text = "id,name\n" + (1...50).map { "\($0),n\($0)" }.joined(separator: "\n") + "\n"
        try Data(text.utf8).write(to: url)
        let limited = try CSVDocument.load(fileAt: url, rowLimit: 10)
        XCTAssertEqual(limited.document.rows.count, 10)
        XCTAssertEqual(limited.document.header, ["id", "name"])
        XCTAssertTrue(limited.truncated)
        let all = try CSVDocument.load(fileAt: url, rowLimit: 100)
        XCTAssertEqual(all.document.rows.count, 50)
        XCTAssertFalse(all.truncated)
    }
}
