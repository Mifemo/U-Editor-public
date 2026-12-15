import SwiftUI
import FormatKit
import LanguageKit
#if os(macOS)
import AppKit

/// Read-only viewer for SQLite databases (`sqlite3` CLI) and Parquet files (`duckdb` CLI): pick a table, see rows in
/// the results grid. A missing tool shows an install hint instead of crashing.
struct TableFileView: View {
    let path: String

    private enum Phase {
        case loading
        case failed(String)
        case ready
    }

    @State private var phase = Phase.loading
    @State private var tables: [SQLiteObject] = []
    @State private var selected: String?
    @State private var grid = SQLTable()
    @State private var totalRows = 0
    @State private var rowError: String?

    private static let rowLimit = 5000
    private var isParquet: Bool { (path as NSString).pathExtension.lowercased() == "parquet" }

    var body: some View {
        Group {
            switch phase {
            case .loading:
                ProgressView("Reading \((path as NSString).lastPathComponent)…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed(let message):
                ContentUnavailableView("Cannot Show Table", systemImage: "exclamationmark.triangle", description: Text(message))
            case .ready:
                content
            }
        }
        .task(id: path) { await loadObjects() }
    }

    @ViewBuilder
    private var content: some View {
        VStack(spacing: 0) {
            HStack(spacing: HIGMetrics.controlSpacing) {
                if !isParquet {
                    Picker("Table", selection: Binding(get: { selected ?? "" }, set: { choose($0) })) {
                        ForEach(tables, id: \.name) { object in
                            Text(object.isView ? "\(object.name) (View)" : object.name).tag(object.name)
                        }
                    }
                    .fixedSize()
                }
                Spacer()
                Text(summary)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, HIGMetrics.barPadding)
            .frame(height: 32)
            Divider()
            ResultGridView(table: grid, label: isParquet ? "Parquet rows" : "Rows of \(selected ?? "table")")
                .overlay {
                    if let rowError { ContentUnavailableView("Cannot Read Rows", systemImage: "exclamationmark.triangle", description: Text(rowError)) }
                }
        }
    }

    private var summary: String {
        let shown = grid.rows.count
        return totalRows > shown ? "First \(shown) of \(totalRows) rows" : "\(shown) rows"
    }

    private func choose(_ name: String) {
        selected = name
        Task { await loadRows(table: name) }
    }

    private func loadObjects() async {
        phase = .loading
        let file = path
        let parquet = isParquet
        let result: Result<[SQLiteObject], Error> = await Task.detached {
            Result { () throws -> [SQLiteObject] in
                if parquet { return [SQLiteObject(name: "Parquet")] }
                return try SQLiteBrowser.objects(at: file)
            }
        }.value
        switch result {
        case .failure(let error):
            phase = .failed(error.localizedDescription)
        case .success(let objects):
            tables = objects
            guard let first = objects.first else {
                phase = .failed("This database has no tables.")
                return
            }
            selected = first.name
            await loadRows(table: first.name)
        }
    }

    private func loadRows(table: String) async {
        let file = path
        let parquet = isParquet
        let limit = Self.rowLimit
        let result: Result<(TableModel, Int), Error> = await Task.detached {
            Result { () throws -> (TableModel, Int) in
                if parquet {
                    return (try ParquetBrowser.preview(path: file, limit: limit), try ParquetBrowser.rowCount(path: file))
                }
                return (try SQLiteBrowser.rows(table: table, at: file, limit: limit),
                        try SQLiteBrowser.rowCount(table: table, at: file))
            }
        }.value
        switch result {
        case .failure(let error):
            grid = SQLTable()
            totalRows = 0
            rowError = error.localizedDescription
            phase = .ready
        case .success(let (model, count)):
            grid = SQLTable(columns: model.header, rows: model.rows)
            totalRows = count
            rowError = nil
            phase = .ready
        }
    }
}
#endif
