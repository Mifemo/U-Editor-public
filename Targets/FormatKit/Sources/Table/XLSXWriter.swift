import Foundation

/// Minimal XLSX writer: one sheet, numbers as numbers, everything else as inline strings. Formatting of an
/// existing workbook is not preserved.
public enum XLSXWriter {
    /// The zip entries of a workbook holding `table` (header row first when present).
    public static func entries(for table: TableModel, sheetName: String = "Sheet1") -> [(name: String, data: Data)] {
        let name = sanitizeSheetName(sheetName)
        let contentTypes = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/></Types>
        """
        let rootRels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>
        """
        let workbook = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="\(escape(name))" sheetId="1" r:id="rId1"/></sheets></workbook>
        """
        let workbookRels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/></Relationships>
        """
        return [
            (name: "[Content_Types].xml", data: Data(contentTypes.utf8)),
            (name: "_rels/.rels", data: Data(rootRels.utf8)),
            (name: "xl/workbook.xml", data: Data(workbook.utf8)),
            (name: "xl/_rels/workbook.xml.rels", data: Data(workbookRels.utf8)),
            (name: "xl/worksheets/sheet1.xml", data: Data(sheetXML(table).utf8)),
        ]
    }

    /// Writes the workbook to `url` (needs the `zip` tool; throws `toolMissing` otherwise).
    public static func write(_ table: TableModel, sheetName: String = "Sheet1", to url: URL) throws {
        try ShellZipArchive.write(entries: entries(for: table, sheetName: sheetName), to: url)
    }

    static func sheetXML(_ table: TableModel) -> String {
        var allRows: [[String]] = []
        if !table.header.isEmpty { allRows.append(table.header) }
        allRows.append(contentsOf: table.rows)
        var xml = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
        xml += "<worksheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\"><sheetData>"
        for (rowIndex, row) in allRows.enumerated() {
            xml += "<row r=\"\(rowIndex + 1)\">"
            for (columnIndex, cell) in row.enumerated() where !cell.isEmpty {
                let ref = CSVDocument.columnLetters(columnIndex) + String(rowIndex + 1)
                let isHeader = !table.header.isEmpty && rowIndex == 0
                if !isHeader, isPlainNumber(cell) {
                    xml += "<c r=\"\(ref)\"><v>\(cell)</v></c>"
                } else {
                    xml += "<c r=\"\(ref)\" t=\"inlineStr\"><is><t xml:space=\"preserve\">\(escape(cell))</t></is></c>"
                }
            }
            xml += "</row>"
        }
        xml += "</sheetData></worksheet>"
        return xml
    }

    /// A decimal number Excel reads back unchanged (no leading zeros, no hex, no inf/nan, no surrounding spaces).
    static func isPlainNumber(_ cell: String) -> Bool {
        guard let value = Double(cell), value.isFinite, cell == cell.trimmingCharacters(in: .whitespaces) else { return false }
        let lower = cell.lowercased()
        if lower.contains("x") || lower.contains("p") { return false }
        let digits = cell.hasPrefix("-") ? String(cell.dropFirst()) : cell
        if digits.count > 1, digits.hasPrefix("0"), !digits.hasPrefix("0.") { return false }
        return digits.count <= 15
    }

    static func sanitizeSheetName(_ name: String) -> String {
        let forbidden = CharacterSet(charactersIn: "[]:*?/\\")
        let cleaned = String(String.UnicodeScalarView(name.unicodeScalars.filter { !forbidden.contains($0) }))
        let trimmed = String(cleaned.prefix(31))
        return trimmed.isEmpty ? "Sheet1" : trimmed
    }

    /// XML-escapes text and drops characters XML 1.0 cannot hold.
    static func escape(_ text: String) -> String {
        var result = ""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "&": result += "&amp;"
            case "<": result += "&lt;"
            case ">": result += "&gt;"
            case "\"": result += "&quot;"
            case "\t", "\n", "\r": result.unicodeScalars.append(scalar)
            default:
                if scalar.value >= 0x20 { result.unicodeScalars.append(scalar) }
            }
        }
        return result
    }
}
