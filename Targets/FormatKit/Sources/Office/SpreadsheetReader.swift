import Foundation

/// XLSX to tables: shared strings, inline strings, numbers, booleans and dates.
public enum SpreadsheetReader {
    public static func sheets(fromXLSX archive: any ZipArchive) throws -> [SheetTable] {
        guard let workbook = OfficeArchive.parseXML(archive, "xl/workbook.xml") else {
            throw FormatError.parse("Not an Excel workbook (xl/workbook.xml missing).")
        }
        let rels = OfficePath.relationships(archive, part: "xl/workbook.xml")
        let shared = sharedStrings(OfficeArchive.parseXML(archive, "xl/sharedStrings.xml"))
        let dateStyles = dateStyleIndexes(OfficeArchive.parseXML(archive, "xl/styles.xml"))
        let date1904 = workbook.descendants("workbookPr").first?.attr("date1904") == "1"

        var sheets: [SheetTable] = []
        for sheet in workbook.descendants("sheet") {
            guard let rid = sheet.attrs["r:id"], let rel = rels[rid] else { continue }
            let path = OfficePath.resolve(rel.target, relativeTo: "xl/workbook.xml")
            guard let root = OfficeArchive.parseXML(archive, path) else { continue }
            let rows = readRows(root, shared: shared, dateStyles: dateStyles, date1904: date1904)
            sheets.append(SheetTable(name: sheet.attr("name") ?? "Sheet\(sheets.count + 1)", table: tableModel(rows)))
        }
        return sheets
    }

    /// "AB12" gives zero-based column 27.
    static func columnIndex(_ reference: String) -> Int {
        var value = 0
        for scalar in reference.unicodeScalars {
            let code = scalar.value
            guard (code >= 65 && code <= 90) || (code >= 97 && code <= 122) else { break }
            value = value * 26 + Int(code & 0x1F)
        }
        return max(value - 1, 0)
    }

    private static func sharedStrings(_ root: OXNode?) -> [String] {
        guard let root else { return [] }
        var out: [String] = []
        for si in root.kids("si") {
            // Plain <t> or rich text <r><t>; phonetic runs (<rPh>) are skipped.
            var text = si.kids("t").map { $0.plainText }.joined()
            for run in si.kids("r") { text += run.kids("t").map { $0.plainText }.joined() }
            out.append(text)
        }
        return out
    }

    private static let builtinDateFormats: Set<Int> = [14, 15, 16, 17, 18, 19, 20, 21, 22, 45, 46, 47]

    /// Style (cellXfs) indexes whose number format is a date or time.
    private static func dateStyleIndexes(_ root: OXNode?) -> Set<Int> {
        guard let root else { return [] }
        var customDate: Set<Int> = []
        for format in root.descendants("numFmt") {
            guard let id = format.attr("numFmtId").flatMap({ Int($0) }), let code = format.attr("formatCode") else { continue }
            if isDateFormat(code) { customDate.insert(id) }
        }
        var out: Set<Int> = []
        if let xfs = root.child("cellXfs") {
            for (index, xf) in xfs.kids("xf").enumerated() {
                let id = xf.attr("numFmtId").flatMap { Int($0) } ?? 0
                if builtinDateFormats.contains(id) || customDate.contains(id) { out.insert(index) }
            }
        }
        return out
    }

    static func isDateFormat(_ code: String) -> Bool {
        var inQuote = false
        var inBracket = false
        for ch in code.lowercased() {
            if ch == "\"" { inQuote.toggle(); continue }
            if ch == "[" { inBracket = true; continue }
            if ch == "]" { inBracket = false; continue }
            if inQuote || inBracket { continue }
            if "ymdhs".contains(ch) { return true }
        }
        return false
    }

    private static func readRows(_ root: OXNode, shared: [String], dateStyles: Set<Int>, date1904: Bool) -> [[String]] {
        guard let data = root.child("sheetData") else { return [] }
        var rows: [[String]] = []
        var rowNumber = 0
        for row in data.kids("row") {
            rowNumber = row.attr("r").flatMap { Int($0) } ?? (rowNumber + 1)
            while rows.count < rowNumber - 1 { rows.append([]) }
            var cells: [String] = []
            var nextColumn = 0
            for cell in row.kids("c") {
                let column = cell.attr("r").map { columnIndex($0) } ?? nextColumn
                while cells.count < column { cells.append("") }
                nextColumn = column + 1
                let value = cellText(cell, shared: shared, dateStyles: dateStyles, date1904: date1904)
                if cells.count == column { cells.append(value) } else { cells[column] = value }
            }
            while let last = cells.last, last.isEmpty { cells.removeLast() }
            rows.append(cells)
        }
        while let last = rows.last, last.isEmpty { rows.removeLast() }
        return rows
    }

    private static func cellText(_ cell: OXNode, shared: [String], dateStyles: Set<Int>, date1904: Bool) -> String {
        let raw = cell.child("v")?.plainText ?? ""
        switch cell.attr("t") ?? "n" {
        case "s":
            guard let index = Int(raw.trimmingCharacters(in: .whitespaces)), shared.indices.contains(index) else { return "" }
            return shared[index]
        case "inlineStr":
            return cell.child("is")?.descendants("t").map { $0.plainText }.joined() ?? ""
        case "b":
            return raw == "1" ? "TRUE" : "FALSE"
        case "str", "e", "d":
            return raw
        default:
            let style = cell.attr("s").flatMap { Int($0) } ?? 0
            if dateStyles.contains(style), let serial = Double(raw), serial >= 0, serial < 2958466 {
                return dateString(serial: serial, date1904: date1904)
            }
            return raw
        }
    }

    private static func pad(_ value: Int, _ width: Int) -> String {
        let text = String(value)
        return String(repeating: "0", count: max(0, width - text.count)) + text
    }

    /// Excel serial number to "yyyy-MM-dd", "yyyy-MM-dd HH:mm:ss", or just the time for values below 1.
    public static func dateString(serial: Double, date1904: Bool = false) -> String {
        let whole = Int(serial.rounded(.down))
        var seconds = Int(((serial - Double(whole)) * 86400).rounded())
        var days = whole
        if seconds >= 86400 { seconds -= 86400; days += 1 }
        let time = pad(seconds / 3600, 2) + ":" + pad((seconds % 3600) / 60, 2) + ":" + pad(seconds % 60, 2)
        if serial < 1 && !date1904 { return time }
        // Days since 1970-01-01. Excel's 1900 system counts a phantom 1900-02-29, hence 25569 (25568 before March 1900).
        let unixDays = date1904 ? days - 24107 : (days >= 61 ? days - 25569 : days - 25568)
        let (y, m, d) = civil(fromUnixDays: unixDays)
        let date = pad(y, 4) + "-" + pad(m, 2) + "-" + pad(d, 2)
        return seconds == 0 ? date : date + " " + time
    }

    /// Proleptic Gregorian date from days since 1970-01-01 (Howard Hinnant's algorithm).
    static func civil(fromUnixDays days: Int) -> (Int, Int, Int) {
        let z = days + 719468
        let era = (z >= 0 ? z : z - 146096) / 146097
        let doe = z - era * 146097
        let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp < 10 ? mp + 3 : mp - 9
        let y = yoe + era * 400 + (m <= 2 ? 1 : 0)
        return (y, m, d)
    }
}

/// Sheets as a `FormatDocument`: one sheet is a table, several sheets become Markdown sections.
enum SheetDocument {
    static func make(_ sheets: [SheetTable]) -> FormatDocument {
        let filled = sheets.filter { !$0.table.header.isEmpty || !$0.table.rows.isEmpty }
        if filled.count <= 1 { return .table(filled.first?.table ?? sheets.first?.table ?? TableModel()) }
        var blocks = MDBlocks()
        for sheet in filled {
            blocks.add("## " + OfficeMarkdown.escape(sheet.name))
            blocks.add(FormatMarkdown.renderTable(sheet.table).trimmingCharacters(in: .newlines))
        }
        return .markdown(blocks.joined() + "\n")
    }
}
