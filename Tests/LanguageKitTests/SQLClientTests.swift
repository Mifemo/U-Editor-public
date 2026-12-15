import XCTest
import LanguageKit

final class SQLClientTests: XCTestCase {
    func testParsesCSVWithQuotesAndLineBreaks() {
        let rows = SQLCLI.parseCSV("id,name\n1,\"Doe, \"\"J\"\"\"\n2,\"a\nb\"\n")
        XCTAssertEqual(rows, [["id", "name"], ["1", "Doe, \"J\""], ["2", "a\nb"]])
    }

    func testParseOutputKeepsEmptyFieldsAndCRLF() {
        let table = SQLCLI.parseOutput("a,b,c\r\n1,,3\r\n", driver: .sqlite)
        XCTAssertEqual(table.columns, ["a", "b", "c"])
        XCTAssertEqual(table.rows, [["1", "", "3"]])
    }

    func testEmptyOutputIsEmptyTable() {
        XCTAssertTrue(SQLCLI.parseOutput("", driver: .postgres).isEmpty)
    }

    func testParsesMySQLBatchOutput() {
        let table = SQLCLI.parseOutput("id\ttext\n1\ta\\tb\\nc\n2\tNULL\n", driver: .mysql)
        XCTAssertEqual(table.columns, ["id", "text"])
        XCTAssertEqual(table.rows, [["1", "a\tb\nc"], ["2", "NULL"]])
    }

    func testSplitsStatementsOutsideQuotesAndComments() {
        let script = "SELECT ';' AS x; -- a; b\nSELECT 2;\n/* ; */ UPDATE t SET a = 'it''s;';"
        let statements = SQLCLI.splitStatements(script)
        XCTAssertEqual(statements.map(\.text), ["SELECT ';' AS x;", "SELECT 2;", "UPDATE t SET a = 'it''s;';"])
        XCTAssertEqual(statements.map(\.firstLine), [0, 1, 2])
    }

    func testDollarQuotedBodyIsOneStatement() {
        let statements = SQLCLI.splitStatements("CREATE FUNCTION f() AS $$ SELECT 1; SELECT 2; $$ LANGUAGE sql;\nSELECT 3")
        XCTAssertEqual(statements.count, 2)
        XCTAssertEqual(statements.last?.text, "SELECT 3")
    }

    func testStatementAtLineSpansLinesAndFallsBack() {
        let script = "SELECT a,\n  b\nFROM t;\n\nSELECT 2;"
        XCTAssertEqual(SQLCLI.statement(in: script, line: 1)?.text, "SELECT a,\n  b\nFROM t;")
        XCTAssertEqual(SQLCLI.statement(in: script, line: 3)?.text, "SELECT a,\n  b\nFROM t;")
        XCTAssertEqual(SQLCLI.statement(in: script, line: 4)?.text, "SELECT 2;")
        XCTAssertNil(SQLCLI.statement(in: "  \n", line: 0))
    }

    func testInvocationKeepsPasswordOutOfArguments() {
        let pg = SQLConnection(id: "1", name: "pg", driver: .postgres, host: "db", port: 5433, database: "shop", user: "me")
        let call = SQLCLI.invocation(for: pg, password: "secret")
        XCTAssertEqual(call.environment["PGPASSWORD"], "secret")
        XCTAssertFalse(call.arguments.contains("secret"))
        XCTAssertTrue(call.arguments.contains("--csv"))
        XCTAssertEqual(Array(call.arguments.suffix(2)), ["-d", "shop"])
        let my = SQLConnection(id: "2", name: "my", driver: .mysql, host: "h", database: "d", user: "u")
        let mysql = SQLCLI.invocation(for: my, password: "pw")
        XCTAssertEqual(mysql.environment["MYSQL_PWD"], "pw")
        XCTAssertEqual(mysql.arguments.last, "d")
        let lite = SQLConnection(id: "3", name: "l", driver: .sqlite, path: "/tmp/a.db")
        XCTAssertEqual(SQLCLI.invocation(for: lite, password: nil).arguments.last, "/tmp/a.db")
    }

    func testQuotingAndQueries() {
        XCTAssertEqual(SQLCLI.literal("it's"), "'it''s'")
        XCTAssertEqual(SQLCLI.identifier("a\"b", driver: .sqlite), "\"a\"\"b\"")
        XCTAssertEqual(SQLCLI.identifier("a`b", driver: .mysql), "`a``b`")
        XCTAssertEqual(SQLCLI.previewQuery(driver: .postgres, table: "public.users"), "SELECT * FROM \"public\".\"users\" LIMIT 100;")
        XCTAssertTrue(SQLCLI.columnsQuery(driver: .postgres, table: "app.t").contains("table_schema = 'app'"))
        XCTAssertEqual(SQLCLI.explain("SELECT 1;\n", driver: .sqlite), "EXPLAIN QUERY PLAN SELECT 1;")
        XCTAssertEqual(SQLCLI.explain("SELECT 1", driver: .mysql), "EXPLAIN SELECT 1")
    }

    func testConnectionSummary() {
        XCTAssertEqual(SQLConnection(name: "a", driver: .sqlite, path: "/x/y/data.db").summary, "data.db")
        XCTAssertEqual(SQLConnection(name: "a", driver: .postgres, host: "h", port: 1, database: "d", user: "u").summary, "u@h:1/d")
    }
}

