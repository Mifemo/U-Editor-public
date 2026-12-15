import SwiftUI
import FormatKit
import UniformTypeIdentifiers
#if os(macOS)
import AppKit

/// State of the editable table grid: the parsed CSV plus the filter and sort that decide which rows show (as a
/// permutation of row indices; the rows never move).
@MainActor
final class TableGridModel: ObservableObject {
    @Published private(set) var document: CSVDocument
    @Published private(set) var visible: [Int] = []
    @Published private(set) var sort: TableSort?
    @Published private(set) var isEdited = false
    /// Bumps when the grid must reload its rows; `structure` when its columns change.
    @Published private(set) var revision = 0
    @Published private(set) var structure = 0
    @Published var filterText = "" { didSet { if filterText != oldValue { rebuild() } } }
    /// nil filters on every column.
    @Published var filterColumn: Int? = nil { didSet { if filterColumn != oldValue { rebuild() } } }

    /// Selected rows of the grid (positions in `visible`), kept up to date by the grid.
    var selectedRows: [Int] = []
    private let source: Data

    init(text: String, fileExtension: String) {
        let data = Data(text.utf8)
        var dialect = CSVSniffer.sniff(data)
        switch fileExtension.lowercased() {
        case "tsv", "tab": dialect.delimiter = "\t"
        case "psv": dialect.delimiter = "|"
        default: break
        }
        source = data
        document = CSVDocument.parse(data, dialect: dialect)
        rebuild()
    }

    var rowCount: Int { visible.count }
    var columnCount: Int { document.columnCount }

    func cell(row: Int, column: Int) -> String {
        guard visible.indices.contains(row) else { return "" }
        let values = document.rows[visible[row]]
        return column < values.count ? values[column] : ""
    }

    func setCell(row: Int, column: Int, value: String) {
        guard visible.indices.contains(row), column < columnCount else { return }
        let index = visible[row]
        if document.rows[index].count <= column {
            document.rows[index] += Array(repeating: "", count: column + 1 - document.rows[index].count)
        }
        guard document.rows[index][column] != value else { return }
        document.rows[index][column] = value
        document.types = CSVColumnType.infer(rows: document.rows, columnCount: columnCount)
        isEdited = true
    }

    func sortBy(column: Int, ascending: Bool) {
        sort = TableSort(column: column, ascending: ascending)
        rebuild()
    }

    func clearSort() {
        sort = nil
        rebuild()
    }

    /// Appends an empty row and returns its position in the visible list (nil when a filter hides it).
    @discardableResult
    func addRow() -> Int? {
        document.rows.append(Array(repeating: "", count: columnCount))
        isEdited = true
        rebuild()
        return visible.firstIndex(of: document.rows.count - 1)
    }

    func deleteRows(at visibleRows: [Int]) {
        let doomed = Set(visibleRows.compactMap { visible.indices.contains($0) ? visible[$0] : nil })
        guard !doomed.isEmpty else { return }
        document.rows = document.rows.enumerated().filter { !doomed.contains($0.offset) }.map { $0.element }
        isEdited = true
        rebuild()
    }

    /// Changes the delimiter or the header setting by parsing the original text again (only before edits).
    func reparse(delimiter: Character? = nil, hasHeader: Bool? = nil) {
        guard !isEdited else { return }
        var dialect = document.dialect
        if let delimiter { dialect.delimiter = delimiter }
        if let hasHeader { dialect.hasHeader = hasHeader }
        document = CSVDocument.parse(source, dialect: dialect)
        sort = nil
        filterColumn = nil
        structure += 1
        rebuild()
    }

    /// The edited table as text in the file's own dialect.
    var text: String { String(decoding: document.serialized(), as: UTF8.self) }

    /// Excel-friendly copy: BOM, CRLF, list separator of the current locale, formulas neutralized.
    func excelData() -> Data {
        var dialect = document.dialect
        dialect.delimiter = CSVExporter.excelDelimiter(for: .current)
        return CSVExporter.serialize(header: document.header, rows: document.rows, dialect: dialect, excelSafe: true)
    }

    /// The edited table for the xlsx/ods writers.
    var tableModel: TableModel { TableModel(header: document.dialect.hasHeader ? document.header : [], rows: document.rows) }

    /// Tab separated text of `visibleRows` (pastes into spreadsheets).
    func tsv(rows visibleRows: [Int]) -> String {
        var lines = [document.header.joined(separator: "\t")]
        for row in visibleRows where visible.indices.contains(row) {
            lines.append(document.rows[visible[row]].joined(separator: "\t"))
        }
        return lines.joined(separator: "\n")
    }

    private func rebuild() {
        let filter = filterText.isEmpty ? nil : TableFilter(query: filterText, column: filterColumn)
        visible = TableIndex.build(rows: document.rows, types: document.types, filter: filter, sort: sort)
        revision += 1
    }
}

/// `NSTableView` that copies the selected rows as tab separated text.
final class TableGridNSTableView: NSTableView {
    var onCopy: (() -> Void)?

    @objc func copy(_ sender: Any?) { onCopy?() }
}

/// Virtualized, sortable, editable grid for a `TableGridModel`.
struct TableGridView: NSViewRepresentable {
    @ObservedObject var model: TableGridModel
    let label: String

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        let grid = TableGridNSTableView()
        grid.usesAlternatingRowBackgroundColors = true
        grid.allowsMultipleSelection = true
        grid.allowsColumnReordering = false
        grid.allowsColumnResizing = true
        grid.columnAutoresizingStyle = .noColumnAutoresizing
        grid.style = .inset
        grid.rowHeight = 22
        grid.delegate = context.coordinator
        grid.dataSource = context.coordinator
        grid.setAccessibilityLabel(label)
        grid.onCopy = { [weak coordinator = context.coordinator] in coordinator?.copySelection() }
        scroll.documentView = grid
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.borderType = .noBorder
        context.coordinator.grid = grid
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.sync()
    }

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
        let model: TableGridModel
        weak var grid: TableGridNSTableView?
        private var shownRevision = -1
        private var shownStructure = -1

        init(model: TableGridModel) { self.model = model }

        func sync() {
            guard let grid else { return }
            if shownStructure != model.structure || grid.tableColumns.count != model.document.header.count {
                shownStructure = model.structure
                for column in grid.tableColumns { grid.removeTableColumn(column) }
                for (index, name) in model.document.header.enumerated() {
                    let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(String(index)))
                    column.title = name
                    column.minWidth = 40
                    column.width = width(for: index)
                    column.sortDescriptorPrototype = NSSortDescriptor(key: String(index), ascending: true)
                    grid.addTableColumn(column)
                }
            }
            if shownRevision != model.revision {
                shownRevision = model.revision
                grid.reloadData()
            }
        }

        private func width(for column: Int) -> CGFloat {
            var longest = model.document.header[column].count + 3
            for row in model.document.rows.prefix(100) where column < row.count {
                longest = max(longest, min(row[column].count, 60))
            }
            return CGFloat(min(max(longest * 8, 60), 420))
        }

        func copySelection() {
            guard let grid else { return }
            var rows = Array(grid.selectedRowIndexes)
            if rows.isEmpty { rows = Array(0..<model.rowCount) }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(model.tsv(rows: rows), forType: .string)
        }

        func numberOfRows(in tableView: NSTableView) -> Int { model.rowCount }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard let tableColumn, let column = Int(tableColumn.identifier.rawValue) else { return nil }
            let identifier = NSUserInterfaceItemIdentifier("editableCell")
            let field: NSTextField
            if let reused = tableView.makeView(withIdentifier: identifier, owner: nil) as? NSTextField {
                field = reused
            } else {
                field = NSTextField(string: "")
                field.identifier = identifier
                field.isBordered = false
                field.drawsBackground = false
                field.isEditable = true
                field.lineBreakMode = .byTruncatingTail
                field.font = .monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
                field.delegate = self
            }
            let value = model.cell(row: row, column: column)
            field.stringValue = value
            field.toolTip = value
            field.setAccessibilityLabel("\(model.document.header[column]), row \(row + 1)")
            return field
        }

        func controlTextDidEndEditing(_ notification: Notification) {
            guard let field = notification.object as? NSTextField, let grid else { return }
            let row = grid.row(for: field)
            let columnIndex = grid.column(for: field)
            guard row >= 0, columnIndex >= 0, let column = Int(grid.tableColumns[columnIndex].identifier.rawValue) else { return }
            model.setCell(row: row, column: column, value: field.stringValue)
            field.toolTip = field.stringValue
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            model.selectedRows = Array(grid?.selectedRowIndexes ?? [])
        }

        func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
            if let descriptor = tableView.sortDescriptors.first, let key = descriptor.key, let column = Int(key) {
                model.sortBy(column: column, ascending: descriptor.ascending)
            } else {
                model.clearSort()
            }
            shownRevision = model.revision
            tableView.reloadData()
        }
    }
}

/// Edit ▸ Show as Table: the document's delimited text as an editable grid. "Apply to Document" writes the table
/// back as text in the original delimiter.
struct TableGridSheet: View {
    @StateObject private var model: TableGridModel
    private let fileName: String
    var onApply: (String) -> Void
    var onClose: () -> Void

    init(text: String, fileName: String, onApply: @escaping (String) -> Void, onClose: @escaping () -> Void) {
        _model = StateObject(wrappedValue: TableGridModel(text: text, fileExtension: (fileName as NSString).pathExtension))
        self.fileName = fileName
        self.onApply = onApply
        self.onClose = onClose
    }

    var body: some View {
        VStack(alignment: .leading, spacing: HIGMetrics.controlSpacing) {
            HStack(spacing: HIGMetrics.controlSpacing) {
                Image(systemName: "tablecells")
                    .font(.title2)
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
                Text(fileName.isEmpty ? "Table" : fileName)
                    .font(.title2.weight(.semibold))
                    .lineLimit(1)
                Spacer()
                Text("\(model.rowCount) of \(model.document.rows.count) rows · \(model.columnCount) columns")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            controls
            TableGridView(model: model, label: "Table \(fileName)")
                .frame(minHeight: 300)
                .overlay { if model.document.rows.isEmpty { ContentUnavailableView("No Rows", systemImage: "tablecells") } }
            HStack {
                Menu("Export") {
                    Button("Excel-Safe CSV…", action: saveExcelCopy)
                    Button("Excel Workbook (.xlsx)…") { saveWorkbook(ext: "xlsx") }
                    Button("OpenDocument Spreadsheet (.ods)…") { saveWorkbook(ext: "ods") }
                }
                .fixedSize()
                Spacer()
                Button("Cancel", role: .cancel, action: onClose)
                    .keyboardShortcut(.cancelAction)
                Button("Apply to Document") {
                    onApply(model.text)
                    onClose()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!model.isEdited)
            }
        }
        .padding(HIGMetrics.groupSpacing)
        .frame(minWidth: 720, idealWidth: 900, minHeight: 440, idealHeight: 580)
    }

    private var controls: some View {
        HStack(spacing: HIGMetrics.controlSpacing) {
            HStack(spacing: HIGMetrics.tightSpacing) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField("Find in Table", text: $model.filterText)
                    .textFieldStyle(.roundedBorder)
                    .frame(minWidth: 160, maxWidth: 260)
                    .accessibilityLabel("Find in Table")
            }
            Picker("In", selection: $model.filterColumn) {
                Text("All Columns").tag(Int?.none)
                ForEach(Array(model.document.header.enumerated()), id: \.offset) { index, name in
                    Text(name.isEmpty ? "Column \(index + 1)" : name).tag(Int?.some(index))
                }
            }
            .fixedSize()
            Spacer()
            Picker("Delimiter", selection: Binding(get: { model.document.dialect.delimiter },
                                                   set: { model.reparse(delimiter: $0) })) {
                Text("Comma").tag(Character(","))
                Text("Semicolon").tag(Character(";"))
                Text("Tab").tag(Character("\t"))
                Text("Pipe").tag(Character("|"))
            }
            .fixedSize()
            .disabled(model.isEdited)
            Toggle("First row is header", isOn: Binding(get: { model.document.dialect.hasHeader },
                                                        set: { model.reparse(hasHeader: $0) }))
                .disabled(model.isEdited)
                .help(model.isEdited ? "Apply or cancel your edits first." : "Treat the first row as column names.")
            IconButton("Add Row", systemImage: "plus") {
                model.filterText = ""
                model.addRow()
            }
            IconButton("Delete Selected Rows", systemImage: "minus", role: .destructive) {
                deleteSelection()
            }
        }
    }

    private func deleteSelection() {
        model.deleteRows(at: model.selectedRows)
    }

    /// Saves the grid as .xlsx or .ods (needs the `zip` tool; a missing tool shows its install hint).
    private func saveWorkbook(ext: String) {
        let panel = NSSavePanel()
        if let type = UTType(filenameExtension: ext) { panel.allowedContentTypes = [type] }
        let base = (fileName as NSString).deletingPathExtension
        panel.nameFieldStringValue = (base.isEmpty ? "Table" : base) + "." + ext
        panel.prompt = "Save"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let table = model.tableModel
        let sheet = base.isEmpty ? "Sheet1" : base
        do {
            if ext == "ods" {
                try ODSWriter.write(table, sheetName: sheet, to: url)
            } else {
                try XLSXWriter.write(table, sheetName: sheet, to: url)
            }
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    private func saveExcelCopy() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        let base = (fileName as NSString).deletingPathExtension
        panel.nameFieldStringValue = (base.isEmpty ? "Table" : base) + " (Excel).csv"
        panel.prompt = "Save"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try model.excelData().write(to: url, options: .atomic)
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}
#endif
