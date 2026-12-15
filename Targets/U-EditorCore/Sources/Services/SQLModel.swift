import Foundation
import LanguageKit

/// A table or view in the schema browser.
struct SQLSchemaItem: Identifiable, Equatable {
    var name: String
    var kind: String
    var id: String { name }
    var isView: Bool { kind.contains("view") }
}

/// Why a statement did not run.
struct SQLFailure: Error, Sendable {
    var text: String
}

/// The result of one statement: rows and how long it took, or the reason it failed.
enum SQLOutcome: Sendable {
    case success(SQLTable, TimeInterval)
    case failure(SQLFailure)
}

#if os(macOS)
import Combine

/// What the SQL client shows and does: saved connections (passwords in the Keychain), the schema browser and the
/// result of the last statement. The database tools (`sqlite3`, `psql`, `mysql`) run off the main thread.
@MainActor
final class SQLModel: ObservableObject {
    private static let defaultsKey = "sql.connections"

    @Published private(set) var connections: [SQLConnection] = []
    @Published private(set) var activeID: String?
    @Published private(set) var tables: [SQLSchemaItem] = []
    /// Column lines ("name  type") per table, read when a table is opened in the browser.
    @Published private(set) var columns: [String: [String]] = [:]
    @Published private(set) var result: SQLTable?
    /// What produced `result`: the statement, or "EXPLAIN …".
    @Published private(set) var resultTitle = ""
    /// What the last run reported when it failed.
    @Published var message: String?
    @Published private(set) var isRunning = false
    @Published private(set) var elapsed: TimeInterval = 0

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.defaultsKey),
           let saved = try? JSONDecoder().decode([SQLConnection].self, from: data) {
            connections = saved
        }
    }

    var active: SQLConnection? { connections.first { $0.id == activeID } }
    var hasActiveConnection: Bool { active != nil }

    // MARK: Connections

    /// Adds or replaces `connection`. A nil `password` keeps the stored one; an empty one removes it.
    func save(_ connection: SQLConnection, password: String?) {
        if let index = connections.firstIndex(where: { $0.id == connection.id }) {
            connections[index] = connection
        } else {
            connections.append(connection)
        }
        if let password {
            if password.isEmpty {
                try? KeychainWrapper.shared.deleteToken(service: connection.keychainService)
            } else {
                do {
                    try KeychainWrapper.shared.storeToken(password, service: connection.keychainService)
                } catch {
                    message = "The password could not be saved in the Keychain."
                }
            }
        }
        persist()
    }

    func remove(_ connection: SQLConnection) {
        connections.removeAll { $0.id == connection.id }
        try? KeychainWrapper.shared.deleteToken(service: connection.keychainService)
        if activeID == connection.id { disconnect() }
        persist()
    }

    func password(for connection: SQLConnection) -> String? {
        (try? KeychainWrapper.shared.retrieveToken(service: connection.keychainService))
    }

    /// Makes `connection` the active one and reads its tables.
    func connect(_ connection: SQLConnection) async {
        activeID = connection.id
        tables = []
        columns = [:]
        result = nil
        message = nil
        await refreshSchema()
    }

    func disconnect() {
        activeID = nil
        tables = []
        columns = [:]
        result = nil
        message = nil
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(connections) {
            UserDefaults.standard.set(data, forKey: Self.defaultsKey)
        }
    }

    // MARK: Schema

    func refreshSchema() async {
        guard let connection = active else { return }
        let outcome = await Self.execute(SQLCLI.tablesQuery(driver: connection.driver), on: connection,
                                         password: password(for: connection))
        guard activeID == connection.id else { return }
        switch outcome {
        case .failure(let failure):
            tables = []
            message = failure.text
        case .success(let table, _):
            message = nil
            tables = table.rows.compactMap { row in
                guard let name = row.first else { return nil }
                return SQLSchemaItem(name: name, kind: row.count > 1 ? row[1] : "table")
            }
        }
    }

    func loadColumns(of table: String) async {
        guard let connection = active, columns[table] == nil else { return }
        let outcome = await Self.execute(SQLCLI.columnsQuery(driver: connection.driver, table: table), on: connection,
                                         password: password(for: connection))
        guard activeID == connection.id else { return }
        if case .success(let result, _) = outcome {
            // SQLite's PRAGMA lists cid, name, type…; the others list name, type first.
            let nameIndex = connection.driver == .sqlite ? 1 : 0
            columns[table] = result.rows.compactMap { row in
                guard row.count > nameIndex else { return nil }
                let type = row.count > nameIndex + 1 ? row[nameIndex + 1] : ""
                return type.isEmpty ? row[nameIndex] : row[nameIndex] + "  " + type
            }
        }
    }

    // MARK: Running

    /// Runs `sql` on the active connection; with `explain` the query plan is shown instead.
    func run(_ sql: String, explain: Bool = false) async {
        guard let connection = active else {
            message = "Choose a connection in Navigator ▸ Data first."
            return
        }
        let text = sql.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let statement = explain ? SQLCLI.explain(text, driver: connection.driver) : text
        isRunning = true
        message = nil
        let outcome = await Self.execute(statement, on: connection, password: password(for: connection))
        isRunning = false
        guard activeID == connection.id else { return }
        resultTitle = explain ? "Explain: " + Self.firstLine(text) : Self.firstLine(text)
        switch outcome {
        case .failure(let failure):
            result = nil
            message = failure.text
        case .success(let table, let seconds):
            result = table
            elapsed = seconds
        }
    }

    private static func firstLine(_ text: String) -> String {
        let line = text.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: true).first.map(String.init) ?? text
        return line.count > 80 ? String(line.prefix(80)) + "…" : line
    }

    /// Runs one statement through the driver's tool, off the main thread.
    nonisolated static func execute(_ sql: String, on connection: SQLConnection, password: String?) async -> SQLOutcome {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                guard let tool = ToolProbe.shared.find(connection.driver.tool) else {
                    continuation.resume(returning: .failure(SQLFailure(
                        text: "\(connection.driver.tool) is not installed. \(connection.driver.installHint)")))
                    return
                }
                if connection.driver == .sqlite, connection.path.isEmpty {
                    continuation.resume(returning: .failure(SQLFailure(text: "Choose a database file for this connection.")))
                    return
                }
                let call = SQLCLI.invocation(for: connection, password: password)
                let started = Date()
                let run = ToolRunner.run(executable: tool, arguments: call.arguments, input: sql + "\n",
                                         environment: call.environment, timeout: 60)
                if let launchError = run.launchError {
                    continuation.resume(returning: .failure(SQLFailure(text: launchError)))
                } else if run.timedOut {
                    continuation.resume(returning: .failure(SQLFailure(text: "The statement took longer than 60 seconds and was stopped.")))
                } else if run.exitCode != 0 {
                    let detail = run.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                    continuation.resume(returning: .failure(SQLFailure(text: detail.isEmpty ? "\(connection.driver.tool) exited with code \(run.exitCode)." : detail)))
                } else {
                    let table = SQLCLI.parseOutput(run.stdout, driver: connection.driver)
                    continuation.resume(returning: .success(table, Date().timeIntervalSince(started)))
                }
            }
        }
    }
}
#endif
