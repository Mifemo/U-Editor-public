import Foundation

/// A table or view of a SQLite database.
public struct SQLiteObject: Sendable, Equatable {
    public var name: String
    public var isView: Bool

    public init(name: String, isView: Bool = false) {
        self.name = name
        self.isView = isView
    }
}

/// Read-only SQLite browser on top of the `sqlite3` command-line tool (installed with macOS).
public enum SQLiteBrowser {
    /// True when `data` starts with the SQLite file header.
    public static func isSQLite(_ data: Data) -> Bool {
        data.starts(with: Array("SQLite format 3".utf8)) && data.count > 15 && data[data.startIndex + 15] == 0
    }

    /// `"name"` with embedded quotes doubled.
    public static func quoteIdentifier(_ name: String) -> String {
        "\"" + name.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    public static let listSQL = "SELECT name, type FROM sqlite_master WHERE type IN ('table','view') "
        + "AND name NOT LIKE 'sqlite_%' ORDER BY name;"

    public static func rowsSQL(table: String, limit: Int, offset: Int = 0) -> String {
        "SELECT * FROM \(quoteIdentifier(table)) LIMIT \(max(1, limit)) OFFSET \(max(0, offset));"
    }

    public static func countSQL(table: String) -> String {
        "SELECT COUNT(*) FROM \(quoteIdentifier(table));"
    }

    /// Tables and views of the database at `path`. Throws `toolMissing` / `toolFailed`.
    public static func objects(at path: String) throws -> [SQLiteObject] {
        let records = try query(listSQL, path: path)
        return records.dropFirst().compactMap { record in
            record.first.map { SQLiteObject(name: $0, isView: record.count > 1 && record[1] == "view") }
        }
    }

    /// The first `limit` rows of `table`.
    public static func rows(table: String, at path: String, limit: Int = 5000, offset: Int = 0) throws -> TableModel {
        let records = try query(rowsSQL(table: table, limit: limit, offset: offset), path: path)
        return TableModel(header: records.first ?? [], rows: Array(records.dropFirst()))
    }

    public static func rowCount(table: String, at path: String) throws -> Int {
        let records = try query(countSQL(table: table), path: path)
        return records.dropFirst().first?.first.flatMap { Int($0) } ?? 0
    }

    static func query(_ sql: String, path: String) throws -> [[String]] {
        let output = try ExternalTool.run("sqlite3", arguments: ["-readonly", "-csv", "-header", path, sql])
        return CSVParser.parse(output, dialect: CSVDialect(hasHeader: true))
    }
}

/// Parquet preview through the `duckdb` command-line tool (brew install duckdb).
public enum ParquetBrowser {
    /// True when `data` starts with the Parquet magic `PAR1`.
    public static func isParquet(_ data: Data) -> Bool { data.starts(with: Array("PAR1".utf8)) }

    /// `'text'` as an SQL string literal.
    public static func literal(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "''") + "'"
    }

    public static func previewSQL(path: String, limit: Int) -> String {
        "SELECT * FROM read_parquet(\(literal(path))) LIMIT \(max(1, limit));"
    }

    public static func countSQL(path: String) -> String {
        "SELECT COUNT(*) FROM read_parquet(\(literal(path)));"
    }

    public static var isAvailable: Bool { ExternalTool.find("duckdb") != nil }

    /// The first `limit` rows. Throws `toolMissing` with an install hint when duckdb is absent.
    public static func preview(path: String, limit: Int = 5000) throws -> TableModel {
        let records = try run(previewSQL(path: path, limit: limit))
        return TableModel(header: records.first ?? [], rows: Array(records.dropFirst()))
    }

    public static func rowCount(path: String) throws -> Int {
        try run(countSQL(path: path)).dropFirst().first?.first.flatMap { Int($0) } ?? 0
    }

    static func run(_ sql: String) throws -> [[String]] {
        let output = try ExternalTool.run("duckdb", arguments: ["-csv", "-c", sql])
        return CSVParser.parse(output, dialect: CSVDialect(hasHeader: true))
    }
}
