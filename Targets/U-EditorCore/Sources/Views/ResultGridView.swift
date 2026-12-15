import SwiftUI
import LanguageKit
#if os(macOS)
import AppKit

/// A table view that copies the selected rows as tab separated text (⌘C), which pastes into spreadsheets.
final class ResultGridTableView: NSTableView {
    var rows: [[String]] = []

    @objc func copy(_ sender: Any?) {
        let selected = selectedRowIndexes.isEmpty ? IndexSet(rows.indices) : selectedRowIndexes
        var lines: [String] = []
        lines.append(tableColumns.map(\.title).joined(separator: "\t"))
        for index in selected where rows.indices.contains(index) {
            lines.append(rows[index].joined(separator: "\t"))
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
    }
}

/// A read-only grid for a `SQLTable`: sortable by column, resizable columns, multi-row selection, ⌘C copies. Built on
/// `NSTableView` so thousands of rows stay fast. Reusable for CSV files.
struct ResultGridView: NSViewRepresentable {
    let table: SQLTable
    /// Accessibility label of the grid.
    var label = "Results"

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        let grid = ResultGridTableView()
        grid.usesAlternatingRowBackgroundColors = true
        grid.allowsMultipleSelection = true
        grid.allowsColumnReordering = true
        grid.allowsColumnResizing = true
        grid.columnAutoresizingStyle = .noColumnAutoresizing
        grid.style = .inset
        grid.rowHeight = 20
        grid.delegate = context.coordinator
        grid.dataSource = context.coordinator
        grid.setAccessibilityLabel(label)
        scroll.documentView = grid
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.borderType = .noBorder
        context.coordinator.grid = grid
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.update(table)
    }

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        weak var grid: ResultGridTableView?
        private var table = SQLTable()
        private var order: [Int] = []

        func update(_ new: SQLTable) {
            guard new != table || order.count != new.rows.count, let grid else { return }
            let columnsChanged = new.columns != table.columns
            table = new
            order = Array(new.rows.indices)
            if columnsChanged {
                for column in grid.tableColumns { grid.removeTableColumn(column) }
                for (index, name) in new.columns.enumerated() {
                    let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(String(index)))
                    column.title = name
                    column.minWidth = 40
                    column.width = Self.width(for: index, in: new)
                    column.sortDescriptorPrototype = NSSortDescriptor(key: String(index), ascending: true)
                    grid.addTableColumn(column)
                }
            }
            grid.rows = new.rows
            grid.reloadData()
        }

        /// A width that fits the header and the first rows.
        private static func width(for column: Int, in table: SQLTable) -> CGFloat {
            var longest = table.columns[column].count + 2
            for row in table.rows.prefix(100) where column < row.count {
                longest = max(longest, min(row[column].count, 60))
            }
            return CGFloat(min(max(longest * 8, 60), 420))
        }

        func numberOfRows(in tableView: NSTableView) -> Int { order.count }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard let tableColumn, let column = Int(tableColumn.identifier.rawValue), row < order.count else { return nil }
            let source = table.rows[order[row]]
            let value = column < source.count ? source[column] : ""
            let identifier = NSUserInterfaceItemIdentifier("cell")
            let cell: NSTextField
            if let reused = tableView.makeView(withIdentifier: identifier, owner: nil) as? NSTextField {
                cell = reused
            } else {
                cell = NSTextField(labelWithString: "")
                cell.identifier = identifier
                cell.lineBreakMode = .byTruncatingTail
                cell.font = .monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
            }
            cell.stringValue = value
            cell.textColor = value == "NULL" || value.isEmpty ? .tertiaryLabelColor : .labelColor
            cell.toolTip = value
            return cell
        }

        func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
            guard let descriptor = tableView.sortDescriptors.first, let key = descriptor.key, let column = Int(key) else {
                order = Array(table.rows.indices)
                grid?.rows = table.rows
                tableView.reloadData()
                return
            }
            let rows = table.rows
            order.sort { lhs, rhs in
                let a = column < rows[lhs].count ? rows[lhs][column] : ""
                let b = column < rows[rhs].count ? rows[rhs][column] : ""
                let result = a.compare(b, options: [.numeric, .caseInsensitive])
                return descriptor.ascending ? result == .orderedAscending : result == .orderedDescending
            }
            grid?.rows = order.map { rows[$0] }
            tableView.reloadData()
        }
    }
}
#endif
