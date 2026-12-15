import Foundation

/// How a delimited text file is laid out.
public struct CSVDialect: Sendable, Equatable {
    /// Field separator, one ASCII character (`,` `;` tab `|`).
    public var delimiter: Character
    /// Quote character, normally `"`.
    public var quote: Character
    /// The file starts with a UTF-8 byte order mark.
    public var hasBOM: Bool
    /// `"\n"` or `"\r\n"`.
    public var lineEnding: String
    /// The first record holds column names.
    public var hasHeader: Bool

    public init(delimiter: Character = ",", quote: Character = "\"", hasBOM: Bool = false,
                lineEnding: String = "\n", hasHeader: Bool = true) {
        self.delimiter = delimiter
        self.quote = quote
        self.hasBOM = hasBOM
        self.lineEnding = lineEnding
        self.hasHeader = hasHeader
    }

    public static let comma = CSVDialect()
    public static let tab = CSVDialect(delimiter: "\t")

    /// Delimiter for a file extension (csv, tsv, psv…).
    public static func forExtension(_ ext: String) -> CSVDialect {
        switch ext.lowercased() {
        case "tsv", "tab": return CSVDialect(delimiter: "\t")
        case "psv": return CSVDialect(delimiter: "|")
        default: return CSVDialect()
        }
    }
}

/// Streaming RFC 4180 parser over UTF-8 bytes. Quoted fields may hold delimiters, quotes (`""`) and line breaks.
public enum CSVParser {
    /// Calls `body` for each record; return false to stop early. Empty lines are skipped.
    public static func forEachRecord(in data: Data, dialect: CSVDialect, _ body: ([String]) -> Bool) {
        let delimiter = dialect.delimiter.asciiValue ?? 44
        let quote = dialect.quote.asciiValue ?? 34
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> Void in
            let bytes = raw.assumingMemoryBound(to: UInt8.self)
            let count = bytes.count
            var index = 0
            if count >= 3, bytes[0] == 0xEF, bytes[1] == 0xBB, bytes[2] == 0xBF { index = 3 }
            var record: [String] = []
            var field: [UInt8] = []
            var inQuotes = false
            var fieldStarted = false
            var recordHasContent = false

            func endField() {
                record.append(String(decoding: field, as: UTF8.self))
                field.removeAll(keepingCapacity: true)
                fieldStarted = false
            }
            func endRecord() -> Bool {
                endField()
                defer { record = []; recordHasContent = false }
                if record.count == 1, record[0].isEmpty, !recordHasContent { return true }
                return body(record)
            }

            while index < count {
                let byte = bytes[index]
                if inQuotes {
                    if byte == quote {
                        if index + 1 < count, bytes[index + 1] == quote {
                            field.append(quote)
                            index += 1
                        } else {
                            inQuotes = false
                        }
                    } else {
                        field.append(byte)
                    }
                } else if byte == quote, !fieldStarted {
                    inQuotes = true
                    fieldStarted = true
                    recordHasContent = true
                } else if byte == delimiter {
                    recordHasContent = true
                    endField()
                } else if byte == 10 || byte == 13 {
                    if byte == 13, index + 1 < count, bytes[index + 1] == 10 { index += 1 }
                    if !endRecord() { return }
                } else {
                    field.append(byte)
                    fieldStarted = true
                    recordHasContent = true
                }
                index += 1
            }
            if recordHasContent || !field.isEmpty || !record.isEmpty { _ = endRecord() }
        }
    }

    /// All records, or the first `limit` records.
    public static func parse(_ data: Data, dialect: CSVDialect, limit: Int = Int.max) -> [[String]] {
        var records: [[String]] = []
        guard limit > 0 else { return records }
        forEachRecord(in: data, dialect: dialect) { record in
            records.append(record)
            return records.count < limit
        }
        return records
    }

    public static func parse(_ text: String, dialect: CSVDialect, limit: Int = Int.max) -> [[String]] {
        parse(Data(text.utf8), dialect: dialect, limit: limit)
    }
}

/// Guesses delimiter, BOM, line ending and header of a delimited file.
public enum CSVSniffer {
    static let candidates: [Character] = [",", ";", "\t", "|"]

    public static func sniff(_ data: Data, sampleRecords: Int = 100) -> CSVDialect {
        var dialect = CSVDialect()
        dialect.hasBOM = data.starts(with: [0xEF, 0xBB, 0xBF])
        let head = data.prefix(65536)
        if let newline = head.firstIndex(of: 10), newline > head.startIndex, head[newline - 1] == 13 {
            dialect.lineEnding = "\r\n"
        }
        var best: (fraction: Double, columns: Int)?
        for candidate in candidates {
            var trial = dialect
            trial.delimiter = candidate
            let records = CSVParser.parse(Data(head), dialect: trial, limit: sampleRecords)
            guard !records.isEmpty else { continue }
            var histogram: [Int: Int] = [:]
            for record in records { histogram[record.count, default: 0] += 1 }
            guard let mode = histogram.max(by: { ($0.value, $0.key) < ($1.value, $1.key) }), mode.key > 1 else { continue }
            let score = (fraction: Double(mode.value) / Double(records.count), columns: mode.key)
            if best == nil || (score.fraction, score.columns) > (best!.fraction, best!.columns) {
                best = score
                dialect.delimiter = candidate
            }
        }
        let rows = CSVParser.parse(Data(head), dialect: dialect, limit: sampleRecords)
        dialect.hasHeader = detectHeader(rows)
        return dialect
    }

    /// True when the first row looks like column names: no empty or numeric cells, all distinct.
    public static func detectHeader(_ rows: [[String]]) -> Bool {
        guard let first = rows.first, !first.isEmpty else { return false }
        if first.contains(where: { $0.trimmingCharacters(in: .whitespaces).isEmpty }) { return false }
        if first.contains(where: { CSVColumnType.of($0) != .text }) { return false }
        if Set(first).count != first.count { return false }
        return true
    }
}

/// The inferred type of a column.
public enum CSVColumnType: String, Sendable, Equatable {
    case empty, integer, number, boolean, date, text

    /// Type of one cell (empty strings are `.empty`).
    public static func of(_ cell: String) -> CSVColumnType {
        let value = cell.trimmingCharacters(in: .whitespaces)
        if value.isEmpty { return .empty }
        if Int64(value) != nil { return .integer }
        if Double(value) != nil, !value.lowercased().contains("n"), !value.lowercased().contains("i") { return .number }
        let lower = value.lowercased()
        if lower == "true" || lower == "false" { return .boolean }
        if isISODate(value) { return .date }
        return .text
    }

    /// yyyy-mm-dd, optionally followed by a time.
    static func isISODate(_ value: String) -> Bool {
        let chars = Array(value.utf8)
        guard chars.count >= 10, chars[4] == 45, chars[7] == 45 else { return false }
        for position in [0, 1, 2, 3, 5, 6, 8, 9] where !(48...57).contains(chars[position]) { return false }
        let month = Int(chars[5] - 48) * 10 + Int(chars[6] - 48)
        let day = Int(chars[8] - 48) * 10 + Int(chars[9] - 48)
        guard (1...12).contains(month), (1...31).contains(day) else { return false }
        return chars.count == 10 || chars[10] == 32 || chars[10] == 84
    }

    /// One type per column from the first `sample` rows: the common type, integer + number = number, else text.
    public static func infer(rows: [[String]], columnCount: Int, sample: Int = 1000) -> [CSVColumnType] {
        var types = [CSVColumnType](repeating: .empty, count: columnCount)
        for row in rows.prefix(sample) {
            for column in 0..<min(columnCount, row.count) {
                types[column] = merge(types[column], of: row[column])
            }
        }
        return types
    }

    private static func merge(_ current: CSVColumnType, of cell: String) -> CSVColumnType {
        let next = of(cell)
        if next == .empty || current == next { return current }
        if current == .empty { return next }
        if current == .text { return .text }
        if (current == .integer && next == .number) || (current == .number && next == .integer) { return .number }
        return .text
    }
}

/// A parsed delimited file: header, rows, dialect and column types.
public struct CSVDocument: Sendable, Equatable {
    public var dialect: CSVDialect
    public var header: [String]
    public var rows: [[String]]
    public var types: [CSVColumnType]

    public init(dialect: CSVDialect, header: [String], rows: [[String]], types: [CSVColumnType]) {
        self.dialect = dialect
        self.header = header
        self.rows = rows
        self.types = types
    }

    public var columnCount: Int { max(header.count, rows.map { $0.count }.max() ?? 0) }

    /// Parses `data` with a sniffed dialect (or the given one). Without a header, columns are named A, B, C…
    public static func parse(_ data: Data, dialect: CSVDialect? = nil) -> CSVDocument {
        let usedDialect = dialect ?? CSVSniffer.sniff(data)
        var records = CSVParser.parse(data, dialect: usedDialect)
        var header: [String] = []
        if usedDialect.hasHeader, !records.isEmpty { header = records.removeFirst() }
        let width = max(header.count, records.map { $0.count }.max() ?? 0)
        if header.count < width {
            header += (header.count..<width).map { header.isEmpty ? columnLetters($0) : "Column \($0 + 1)" }
        }
        let types = CSVColumnType.infer(rows: records, columnCount: width)
        return CSVDocument(dialect: usedDialect, header: header, rows: records, types: types)
    }

    public static func parse(_ text: String, dialect: CSVDialect? = nil) -> CSVDocument {
        parse(Data(text.utf8), dialect: dialect)
    }

    /// Spreadsheet column name: 0 → A, 25 → Z, 26 → AA.
    public static func columnLetters(_ index: Int) -> String {
        var value = index + 1
        var result = ""
        while value > 0 {
            let remainder = (value - 1) % 26
            result = String(UnicodeScalar(UInt8(65 + remainder))) + result
            value = (value - 1) / 26
        }
        return result
    }

    /// Serializes with the document's dialect (header only when the dialect has one).
    public func serialized() -> Data {
        CSVExporter.serialize(header: header, rows: rows, dialect: dialect)
    }
}

/// Writes delimited text.
public enum CSVExporter {
    /// Plain export in `dialect`; the header row is written when `dialect.hasHeader`.
    /// `excelSafe` adds a BOM, CRLF and neutralizes formulas (cells starting with = + - @ get a leading apostrophe,
    /// except real numbers).
    public static func serialize(header: [String], rows: [[String]], dialect: CSVDialect, excelSafe: Bool = false) -> Data {
        let ending = excelSafe ? "\r\n" : dialect.lineEnding
        var lines: [String] = []
        if dialect.hasHeader, !header.isEmpty { lines.append(line(header, dialect, excelSafe)) }
        for row in rows { lines.append(line(row, dialect, excelSafe)) }
        var data = Data()
        if dialect.hasBOM || excelSafe { data.append(contentsOf: [0xEF, 0xBB, 0xBF]) }
        data.append(Data(lines.joined(separator: ending).utf8))
        if !lines.isEmpty { data.append(Data(ending.utf8)) }
        return data
    }

    /// The list separator Excel expects for `locale`: `;` where the decimal separator is a comma.
    public static func excelDelimiter(for locale: Locale) -> Character {
        (locale.decimalSeparator ?? ".") == "," ? ";" : ","
    }

    /// Neutralizes a cell that Excel would run as a formula.
    public static func neutralizeFormula(_ cell: String) -> String {
        guard let first = cell.unicodeScalars.first else { return cell }
        if "=+-@\t\r".unicodeScalars.contains(first) {
            if Double(cell) != nil { return cell }
            return "'" + cell
        }
        return cell
    }

    static func line(_ cells: [String], _ dialect: CSVDialect, _ excelSafe: Bool) -> String {
        cells.map { escape(excelSafe ? neutralizeFormula($0) : $0, dialect) }.joined(separator: String(dialect.delimiter))
    }

    static func escape(_ cell: String, _ dialect: CSVDialect) -> String {
        let quote = String(dialect.quote)
        let needsQuotes = cell.contains(dialect.delimiter) || cell.contains(dialect.quote)
            || cell.unicodeScalars.contains(where: { $0 == "\n" || $0 == "\r" }) || cell.hasPrefix(" ") || cell.hasSuffix(" ")
        guard needsQuotes else { return cell }
        return quote + cell.replacingOccurrences(of: quote, with: quote + quote) + quote
    }
}

/// Sort and filter as a permutation of row indices; the rows themselves never move.
public struct TableSort: Sendable, Equatable {
    public var column: Int
    public var ascending: Bool

    public init(column: Int, ascending: Bool = true) {
        self.column = column
        self.ascending = ascending
    }
}

/// Keeps rows containing `query` in one column, or in any column when `column` is nil.
public struct TableFilter: Sendable, Equatable {
    public var query: String
    public var column: Int?
    public var caseSensitive: Bool

    public init(query: String, column: Int? = nil, caseSensitive: Bool = false) {
        self.query = query
        self.column = column
        self.caseSensitive = caseSensitive
    }

    public func matches(_ row: [String]) -> Bool {
        if query.isEmpty { return true }
        let options: String.CompareOptions = caseSensitive ? [] : [.caseInsensitive]
        if let column {
            return column < row.count && row[column].range(of: query, options: options) != nil
        }
        return row.contains { $0.range(of: query, options: options) != nil }
    }
}

public enum TableIndex {
    /// Indices of the rows to show, filtered then sorted. Numeric columns compare as numbers, empty cells sort last.
    public static func build(rows: [[String]], types: [CSVColumnType] = [], filter: TableFilter? = nil,
                             sort: TableSort? = nil) -> [Int] {
        var indices = Array(rows.indices)
        if let filter, !filter.query.isEmpty { indices = indices.filter { filter.matches(rows[$0]) } }
        guard let sort else { return indices }
        let column = sort.column
        let numeric = column < types.count && (types[column] == .integer || types[column] == .number)
        func cell(_ index: Int) -> String { column < rows[index].count ? rows[index][column] : "" }
        indices.sort { lhs, rhs in
            let a = cell(lhs), b = cell(rhs)
            if a.isEmpty != b.isEmpty { return b.isEmpty }
            if a.isEmpty && b.isEmpty { return lhs < rhs }
            let order: ComparisonResult
            if numeric, let x = Double(a.trimmingCharacters(in: .whitespaces)), let y = Double(b.trimmingCharacters(in: .whitespaces)) {
                order = x < y ? .orderedAscending : (x > y ? .orderedDescending : .orderedSame)
            } else {
                order = a.compare(b, options: [.numeric, .caseInsensitive])
            }
            if order == .orderedSame { return lhs < rhs }
            return sort.ascending ? order == .orderedAscending : order == .orderedDescending
        }
        return indices
    }
}

/// CSV, TSV and PSV as a `DocumentFormat` (table view, text editing, export).
public struct CSVFormat: DocumentFormat {
    public init() {}
    public let id = "csv"
    public let name = "Delimited Text"
    public let extensions = ["csv", "tsv", "tab", "psv"]
    public let capabilities: FormatCapabilities = [.view, .editText, .export]

    public func read(_ data: Data) throws -> FormatDocument {
        let document = CSVDocument.parse(data)
        return .table(TableModel(header: document.header, rows: document.rows))
    }

    public func write(_ document: FormatDocument) throws -> Data {
        guard case .table(let table) = document else { throw FormatError.unsupported("writing \(name) from this document") }
        return CSVExporter.serialize(header: table.header, rows: table.rows, dialect: CSVDialect(hasHeader: !table.header.isEmpty))
    }
}
