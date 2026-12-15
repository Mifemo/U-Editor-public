import Foundation

/// One colored column span of a delimited text, in UTF-16 offsets of the whole text.
public struct RainbowSpan: Sendable, Equatable {
    public var location: Int
    public var length: Int
    public var column: Int

    public init(location: Int, length: Int, column: Int) {
        self.location = location
        self.length = length
        self.column = column
    }
}

/// "Rainbow CSV" for text mode: which column every character of a delimited text belongs to. Delimiters and line
/// breaks are not part of a span; quoted fields may hold delimiters and line breaks.
public enum RainbowCSV {
    /// Spans for the first `maxRecords` records, one per non-empty field.
    public static func spans(in text: String, dialect: CSVDialect, maxRecords: Int = 5000) -> [RainbowSpan] {
        var spans: [RainbowSpan] = []
        var column = 0
        var records = 0
        var inQuotes = false
        var start = -1
        var offset = 0
        func close(_ end: Int) {
            if start >= 0, end > start { spans.append(RainbowSpan(location: start, length: end - start, column: column)) }
            start = -1
        }
        for character in text {
            let width = character.utf16.count
            if inQuotes {
                if character == dialect.quote { inQuotes = false }
                if start < 0 { start = offset }
            } else if character == dialect.quote {
                inQuotes = true
                if start < 0 { start = offset }
            } else if character == dialect.delimiter {
                close(offset)
                column += 1
            } else if character == "\n" || character == "\r" || character == "\r\n" {
                close(offset)
                column = 0
                records += 1
                if records >= maxRecords { return spans }
            } else if start < 0 {
                start = offset
            }
            offset += width
        }
        close(offset)
        return spans
    }
}

extension CSVDocument {
    /// Loads a large file without reading it into memory first (memory-mapped) and stops after `rowLimit` data
    /// rows. `truncated` tells whether more rows follow. The dialect is sniffed from the first records.
    public static func load(fileAt url: URL, rowLimit: Int, dialect: CSVDialect? = nil) throws -> (document: CSVDocument, truncated: Bool) {
        let data = try Data(contentsOf: url, options: .alwaysMapped)
        let used = dialect ?? CSVSniffer.sniff(data)
        let wanted = max(rowLimit, 0) + (used.hasHeader ? 1 : 0)
        let records = CSVParser.parse(data, dialect: used, limit: wanted + 1)
        let truncated = records.count > wanted
        var rows = Array(records.prefix(wanted))
        var header: [String] = []
        if used.hasHeader, !rows.isEmpty { header = rows.removeFirst() }
        let width = max(header.count, rows.map { $0.count }.max() ?? 0)
        if header.count < width {
            header += (header.count..<width).map { header.isEmpty ? columnLetters($0) : "Column \($0 + 1)" }
        }
        let types = CSVColumnType.infer(rows: rows, columnCount: width)
        return (CSVDocument(dialect: used, header: header, rows: rows, types: types), truncated)
    }
}
