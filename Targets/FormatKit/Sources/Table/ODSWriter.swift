import Foundation

/// Minimal OpenDocument spreadsheet (.ods) writer: one sheet, numbers as floats, everything else as strings.
public enum ODSWriter {
    /// The zip entries of a spreadsheet holding `table` (header row first when present). "mimetype" comes first.
    public static func entries(for table: TableModel, sheetName: String = "Sheet1") -> [(name: String, data: Data)] {
        let header = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
        let ns = "xmlns:office=\"urn:oasis:names:tc:opendocument:xmlns:office:1.0\" xmlns:text=\"urn:oasis:names:tc:opendocument:xmlns:text:1.0\" xmlns:table=\"urn:oasis:names:tc:opendocument:xmlns:table:1.0\""
        var allRows: [[String]] = []
        if !table.header.isEmpty { allRows.append(table.header) }
        allRows.append(contentsOf: table.rows)
        var body = "<table:table table:name=\"\(XLSXWriter.escape(XLSXWriter.sanitizeSheetName(sheetName)))\">"
        for (rowIndex, row) in allRows.enumerated() {
            body += "<table:table-row>"
            let isHeader = !table.header.isEmpty && rowIndex == 0
            for cell in row {
                if !isHeader, XLSXWriter.isPlainNumber(cell) {
                    body += "<table:table-cell office:value-type=\"float\" office:value=\"\(cell)\"><text:p>\(cell)</text:p></table:table-cell>"
                } else if cell.isEmpty {
                    body += "<table:table-cell/>"
                } else {
                    body += "<table:table-cell office:value-type=\"string\"><text:p>\(XLSXWriter.escape(cell))</text:p></table:table-cell>"
                }
            }
            body += "</table:table-row>"
        }
        body += "</table:table>"
        let content = header + "<office:document-content \(ns) office:version=\"1.2\"><office:body><office:spreadsheet>\(body)</office:spreadsheet></office:body></office:document-content>"
        let manifest = header + "<manifest:manifest xmlns:manifest=\"urn:oasis:names:tc:opendocument:xmlns:manifest:1.0\" manifest:version=\"1.2\"><manifest:file-entry manifest:full-path=\"/\" manifest:version=\"1.2\" manifest:media-type=\"application/vnd.oasis.opendocument.spreadsheet\"/><manifest:file-entry manifest:full-path=\"content.xml\" manifest:media-type=\"text/xml\"/></manifest:manifest>"
        return [
            (name: "mimetype", data: Data("application/vnd.oasis.opendocument.spreadsheet".utf8)),
            (name: "META-INF/manifest.xml", data: Data(manifest.utf8)),
            (name: "content.xml", data: Data(content.utf8)),
        ]
    }

    /// Writes the spreadsheet to `url` (needs the `zip` tool; throws `toolMissing` otherwise).
    public static func write(_ table: TableModel, sheetName: String = "Sheet1", to url: URL) throws {
        try ShellZipArchive.write(entries: entries(for: table, sheetName: sheetName), to: url)
    }
}
