import Foundation

/// The database tools the SQL client drives through their command line programs.
public enum SQLDriver: String, Sendable, Codable, CaseIterable {
    case sqlite, postgres, mysql

    /// The executable name looked up with `ToolProbe`.
    public var tool: String {
        switch self {
        case .sqlite: return "sqlite3"
        case .postgres: return "psql"
        case .mysql: return "mysql"
        }
    }

    public var title: String {
        switch self {
        case .sqlite: return "SQLite"
        case .postgres: return "PostgreSQL"
        case .mysql: return "MySQL"
        }
    }

    /// What to run to get the tool.
    public var installHint: String {
        switch self {
        case .sqlite: return "Install it with: brew install sqlite"
        case .postgres: return "Install it with: brew install libpq"
        case .mysql: return "Install it with: brew install mysql-client"
        }
    }
}

/// A saved database connection. The password is not part of it: it lives in the Keychain under `keychainService`.
public struct SQLConnection: Sendable, Codable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var driver: SQLDriver
    /// SQLite: the database file.
    public var path: String
    public var host: String
    public var port: Int?
    public var database: String
    public var user: String

    public init(id: String = UUID().uuidString, name: String, driver: SQLDriver, path: String = "",
                host: String = "localhost", port: Int? = nil, database: String = "", user: String = "") {
        self.id = id
        self.name = name
        self.driver = driver
        self.path = path
        self.host = host
        self.port = port
        self.database = database
        self.user = user
    }

    /// The Keychain service name of the password.
    public var keychainService: String { "com.u-editor.sql." + id }

    /// A short line for lists: the file or `user@host/database`.
    public var summary: String {
        if driver == .sqlite { return (path as NSString).lastPathComponent }
        var text = host.isEmpty ? "localhost" : host
        if let port { text += ":\(port)" }
        if !user.isEmpty { text = user + "@" + text }
        if !database.isEmpty { text += "/" + database }
        return text
    }
}

/// A result set: header and rows of text. Shared by the SQL result grid and (later) the CSV viewer.
public struct SQLTable: Sendable, Equatable {
    public var columns: [String]
    public var rows: [[String]]

    public init(columns: [String] = [], rows: [[String]] = []) {
        self.columns = columns
        self.rows = rows
    }

    public var isEmpty: Bool { columns.isEmpty }
}

/// One statement of a script and the 0-based lines it covers.
public struct SQLStatement: Sendable, Equatable {
    public var text: String
    public var firstLine: Int
    public var lastLine: Int

    public init(text: String, firstLine: Int, lastLine: Int) {
        self.text = text
        self.firstLine = firstLine
        self.lastLine = lastLine
    }
}

/// The command lines and output parsers of the SQL client. Pure; the app runs the tools with `ToolRunner`.
public enum SQLCLI {
    /// How to start the tool for `connection`: arguments and extra environment (the password goes through the
    /// environment, never the argument list). The statement is sent on standard input.
    public static func invocation(for connection: SQLConnection, password: String?) -> (arguments: [String], environment: [String: String]) {
        var environment: [String: String] = [:]
        var arguments: [String] = []
        switch connection.driver {
        case .sqlite:
            arguments = ["-header", "-csv", "-batch", NSString(string: connection.path).expandingTildeInPath]
        case .postgres:
            arguments = ["--csv", "-X", "-q", "-v", "ON_ERROR_STOP=1"]
            if !connection.host.isEmpty { arguments += ["-h", connection.host] }
            if let port = connection.port { arguments += ["-p", String(port)] }
            if !connection.user.isEmpty { arguments += ["-U", connection.user] }
            if !connection.database.isEmpty { arguments += ["-d", connection.database] }
            if let password, !password.isEmpty { environment["PGPASSWORD"] = password }
        case .mysql:
            arguments = ["--batch"]
            if !connection.host.isEmpty { arguments += ["-h", connection.host] }
            if let port = connection.port { arguments += ["-P", String(port)] }
            if !connection.user.isEmpty { arguments += ["-u", connection.user] }
            if !connection.database.isEmpty { arguments += [connection.database] }
            if let password, !password.isEmpty { environment["MYSQL_PWD"] = password }
        }
        return (arguments, environment)
    }

    // MARK: Output

    /// Parses the tool's output into a table: CSV for SQLite and PostgreSQL, tab separated for MySQL. Output with no
    /// rows (an `UPDATE`) gives an empty table.
    public static func parseOutput(_ output: String, driver: SQLDriver) -> SQLTable {
        let records = driver == .mysql ? parseTabular(output) : parseCSV(output)
        guard let header = records.first else { return SQLTable() }
        return SQLTable(columns: header, rows: Array(records.dropFirst()))
    }

    /// RFC 4180 records: quoted fields may hold commas, quotes (`""`) and line breaks.
    public static func parseCSV(_ text: String, separator: Character = ",") -> [[String]] {
        var records: [[String]] = []
        var record: [String] = []
        var field = ""
        var inQuotes = false
        var pendingQuote = false
        var hasContent = false
        for char in text.replacingOccurrences(of: "\r\n", with: "\n") {
            if inQuotes {
                if pendingQuote {
                    pendingQuote = false
                    if char == "\"" { field.append("\""); continue }
                    inQuotes = false
                } else if char == "\"" {
                    pendingQuote = true
                    continue
                } else {
                    field.append(char)
                    continue
                }
            }
            if char == "\"" && field.isEmpty {
                inQuotes = true
                hasContent = true
            } else if char == separator {
                record.append(field)
                field = ""
                hasContent = true
            } else if char == "\n" {
                if hasContent || !field.isEmpty {
                    record.append(field)
                    records.append(record)
                }
                record = []
                field = ""
                hasContent = false
            } else {
                field.append(char)
                hasContent = true
            }
        }
        if hasContent || !field.isEmpty {
            record.append(field)
            records.append(record)
        }
        return records
    }

    /// MySQL `--batch` output: tabs between fields, `\t`, `\n`, `\\` and `\0` escaped, `NULL` for null.
    public static func parseTabular(_ text: String) -> [[String]] {
        text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: true).map { line in
            line.split(separator: "\t", omittingEmptySubsequences: false).map { unescapeBatch(String($0)) }
        }
    }

    private static func unescapeBatch(_ field: String) -> String {
        guard field.contains("\\") else { return field }
        var result = ""
        var escaped = false
        for char in field {
            if escaped {
                switch char {
                case "t": result.append("\t")
                case "n": result.append("\n")
                case "0": result.append("\0")
                default: result.append(char)
                }
                escaped = false
            } else if char == "\\" {
                escaped = true
            } else {
                result.append(char)
            }
        }
        if escaped { result.append("\\") }
        return result
    }

    // MARK: Statements

    /// Quotes a string literal (`'` doubled).
    public static func literal(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "''") + "'"
    }

    /// Quotes an identifier the way the driver wants it.
    public static func identifier(_ name: String, driver: SQLDriver) -> String {
        if driver == .mysql { return "`" + name.replacingOccurrences(of: "`", with: "``") + "`" }
        return "\"" + name.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    /// Lists tables and views: two columns, name and kind.
    public static func tablesQuery(driver: SQLDriver) -> String {
        switch driver {
        case .sqlite:
            return "SELECT name, type FROM sqlite_master WHERE type IN ('table', 'view') AND name NOT LIKE 'sqlite_%' ORDER BY name;"
        case .postgres:
            return "SELECT table_schema || '.' || table_name AS name, lower(table_type) AS type FROM information_schema.tables WHERE table_schema NOT IN ('pg_catalog', 'information_schema') ORDER BY 1;"
        case .mysql:
            return "SELECT table_name AS name, lower(table_type) AS type FROM information_schema.tables WHERE table_schema = DATABASE() ORDER BY 1;"
        }
    }

    /// Lists the columns of `table` (as `tablesQuery` names it).
    public static func columnsQuery(driver: SQLDriver, table: String) -> String {
        switch driver {
        case .sqlite:
            return "PRAGMA table_info(\(literal(table)));"
        case .postgres:
            let parts = table.split(separator: ".", maxSplits: 1).map(String.init)
            let schema = parts.count == 2 ? parts[0] : "public"
            let name = parts.count == 2 ? parts[1] : table
            return "SELECT column_name, data_type, is_nullable FROM information_schema.columns WHERE table_schema = \(literal(schema)) AND table_name = \(literal(name)) ORDER BY ordinal_position;"
        case .mysql:
            return "SHOW COLUMNS FROM \(identifier(table, driver: .mysql));"
        }
    }

    /// A query that previews the first rows of `table`.
    public static func previewQuery(driver: SQLDriver, table: String, limit: Int = 100) -> String {
        let quoted: String
        if driver == .postgres, table.contains(".") {
            quoted = table.split(separator: ".", maxSplits: 1).map { identifier(String($0), driver: .postgres) }.joined(separator: ".")
        } else {
            quoted = identifier(table, driver: driver)
        }
        return "SELECT * FROM \(quoted) LIMIT \(limit);"
    }

    /// `sql` wrapped to show the query plan.
    public static func explain(_ sql: String, driver: SQLDriver) -> String {
        let body = sql.trimmingCharacters(in: .whitespacesAndNewlines)
        return (driver == .sqlite ? "EXPLAIN QUERY PLAN " : "EXPLAIN ") + body
    }

    /// Splits a script at `;` outside quotes, comments and `$$` bodies. Blank statements are dropped.
    public static func splitStatements(_ script: String) -> [SQLStatement] {
        let chars = Array(script.replacingOccurrences(of: "\r\n", with: "\n"))
        var result: [SQLStatement] = []
        var current = ""
        var line = 0
        var startLine: Int?
        var i = 0

        func finish(endLine: Int) {
            let trimmed = current.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, let start = startLine {
                result.append(SQLStatement(text: trimmed, firstLine: start, lastLine: endLine))
            }
            current = ""
            startLine = nil
        }

        while i < chars.count {
            let c = chars[i]
            let next: Character? = i + 1 < chars.count ? chars[i + 1] : nil
            if c == "-" && next == "-" {
                // Line comment: kept out of the statement.
                while i < chars.count && chars[i] != "\n" { i += 1 }
                continue
            }
            if c == "/" && next == "*" {
                i += 2
                while i < chars.count && !(chars[i] == "*" && i + 1 < chars.count && chars[i + 1] == "/") {
                    if chars[i] == "\n" { line += 1; current.append("\n") }
                    i += 1
                }
                i += 2
                continue
            }
            if c == "'" || c == "\"" || c == "`" {
                if startLine == nil { startLine = line }
                current.append(c)
                i += 1
                while i < chars.count {
                    let d = chars[i]
                    if d == "\n" { line += 1 }
                    current.append(d)
                    i += 1
                    if d == c {
                        if i < chars.count, chars[i] == c { current.append(c); i += 1; continue }
                        break
                    }
                }
                continue
            }
            if c == "$" && next == "$" {
                if startLine == nil { startLine = line }
                current += "$$"
                i += 2
                while i < chars.count && !(chars[i] == "$" && i + 1 < chars.count && chars[i + 1] == "$") {
                    if chars[i] == "\n" { line += 1 }
                    current.append(chars[i])
                    i += 1
                }
                if i < chars.count { current += "$$"; i += 2 }
                continue
            }
            if c == ";" {
                if startLine == nil { startLine = line }
                current.append(";")
                finish(endLine: line)
                i += 1
                continue
            }
            if c == "\n" {
                line += 1
                current.append(c)
                i += 1
                continue
            }
            if startLine == nil && !c.isWhitespace { startLine = line }
            current.append(c)
            i += 1
        }
        finish(endLine: line)
        return result
    }

    /// The statement at 0-based `line`: the one covering it, else the closest one above.
    public static func statement(in script: String, line: Int) -> SQLStatement? {
        let statements = splitStatements(script)
        if let hit = statements.first(where: { $0.firstLine <= line && line <= $0.lastLine }) { return hit }
        return statements.last { $0.lastLine < line } ?? statements.first
    }
}
