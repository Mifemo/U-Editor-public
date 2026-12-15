import Foundation

/// Markdown (GFM) tables: Format Table aligns the columns, Tab / ⇧Tab move between cells, and rows and columns can be
/// inserted. Ranges are UTF-16; edits are `TextEditing.Edit`s.
enum MarkdownTables {
    enum Alignment: Equatable { case none, left, center, right }

    struct Table: Equatable {
        /// The table's lines including their line breaks.
        var range: NSRange
        var header: [String]
        var alignments: [Alignment]
        var rows: [[String]]
        /// The column count (the widest row).
        var columns: Int { max(header.count, alignments.count, rows.map(\.count).max() ?? 0) }
    }

    // MARK: Finding

    static func isTableLine(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return trimmed.hasPrefix("|") || (trimmed.contains("|") && !trimmed.hasPrefix("```"))
    }

    static func isDelimiterLine(_ line: String) -> Bool {
        let cells = splitCells(line)
        return !cells.isEmpty && cells.allSatisfy { cell in
            let c = cell.trimmingCharacters(in: .whitespaces)
            return !c.isEmpty && c.allSatisfy { $0 == "-" || $0 == ":" } && c.contains("-")
        }
    }

    /// The table around `location`: a header line, a delimiter line and the following table lines.
    static func table(at location: Int, in text: String) -> Table? {
        let ns = text as NSString
        guard ns.length > 0 else { return nil }
        let caretLine = ns.lineRange(for: NSRange(location: min(location, ns.length), length: 0))
        guard isTableLine(lineText(caretLine, ns)) else { return nil }
        var first = caretLine
        while first.location > 0 {
            let previous = ns.lineRange(for: NSRange(location: first.location - 1, length: 0))
            guard isTableLine(lineText(previous, ns)) else { break }
            first = previous
        }
        var last = caretLine
        while NSMaxRange(last) < ns.length {
            let next = ns.lineRange(for: NSRange(location: NSMaxRange(last), length: 0))
            guard isTableLine(lineText(next, ns)) else { break }
            last = next
        }
        let range = NSRange(location: first.location, length: NSMaxRange(last) - first.location)
        let lines = lineTexts(in: range, ns)
        guard lines.count >= 2, isDelimiterLine(lines[1]) else { return nil }
        return Table(range: range, header: splitCells(lines[0]), alignments: splitCells(lines[1]).map(alignment),
                     rows: lines.dropFirst(2).map(splitCells))
    }

    // MARK: Formatting

    /// The table with every column padded to its widest cell and the delimiter row matching the alignment.
    static func format(_ table: Table) -> String {
        let count = table.columns
        func padded(_ row: [String]) -> [String] { row + Array(repeating: "", count: max(0, count - row.count)) }
        let header = padded(table.header)
        let rows = table.rows.map(padded)
        let alignments = table.alignments + Array(repeating: .none, count: max(0, count - table.alignments.count))
        var widths = (0..<count).map { column in
            ([header[column]] + rows.map { $0[column] }).map(displayWidth).max() ?? 0
        }
        widths = widths.map { max(3, $0) }
        func line(_ cells: [String], _ aligned: Bool) -> String {
            "| " + cells.enumerated().map { column, cell in
                pad(cell, to: widths[column], alignment: aligned ? alignments[column] : .left)
            }.joined(separator: " | ") + " |"
        }
        let delimiter = "| " + alignments.enumerated().map { column, alignment -> String in
            let width = widths[column]
            switch alignment {
            case .none: return String(repeating: "-", count: width)
            case .left: return ":" + String(repeating: "-", count: width - 1)
            case .right: return String(repeating: "-", count: width - 1) + ":"
            case .center: return ":" + String(repeating: "-", count: width - 2) + ":"
            }
        }.joined(separator: " | ") + " |"
        return ([line(header, false), delimiter] + rows.map { line($0, true) }).joined(separator: "\n")
    }

    /// Format Table: the edit that aligns the table at the caret (keeping the caret in its cell).
    static func formatEdit(at location: Int, in text: String) -> TextEditing.Edit? {
        guard let table = table(at: location, in: text) else { return nil }
        let ns = text as NSString
        let old = ns.substring(with: table.range)
        let trailingNewline = old.hasSuffix("\n")
        let formatted = format(table) + (trailingNewline ? "\n" : "")
        let cell = cellPosition(at: location, in: table, text: ns)
        let caret = cell.flatMap { cellRanges(in: formatted, offset: table.range.location)[safe: $0.row]?[safe: $0.column] }
            .map { NSRange(location: $0.location, length: 0) } ?? NSRange(location: table.range.location, length: 0)
        guard formatted != old else { return nil }
        return TextEditing.Edit(range: table.range, replacement: formatted, selection: caret)
    }

    // MARK: Navigation

    /// The range of the next (or previous) cell's content after formatting, for Tab / ⇧Tab inside a table. Tab in
    /// the last cell adds a row. Returns the formatting edit with the selection on that cell.
    static func moveEdit(from location: Int, in text: String, forward: Bool) -> TextEditing.Edit? {
        guard var table = table(at: location, in: text) else { return nil }
        let ns = text as NSString
        guard let position = cellPosition(at: location, in: table, text: ns) else { return nil }
        let columns = table.columns
        var row = position.row, column = position.column
        if forward {
            column += 1
            if column >= columns { column = 0; row += 1 }
            if row == 1 { row = 2 } // skip the delimiter row
            if row >= table.rows.count + 2 {
                table.rows.append(Array(repeating: "", count: columns))
            }
        } else {
            column -= 1
            if column < 0 { column = columns - 1; row -= 1 }
            if row == 1 { row = 0 }
            if row < 0 { return nil }
        }
        let trailingNewline = ns.substring(with: table.range).hasSuffix("\n")
        let formatted = format(table) + (trailingNewline ? "\n" : "")
        let cells = cellRanges(in: formatted, offset: table.range.location)
        guard let target = cells[safe: row]?[safe: column] else { return nil }
        return TextEditing.Edit(range: table.range, replacement: formatted, selection: target)
    }

    /// Insert Row (below the caret's row) or Insert Column (after the caret's column).
    static func insertEdit(at location: Int, in text: String, column insertColumn: Bool) -> TextEditing.Edit? {
        guard var table = table(at: location, in: text) else { return nil }
        let ns = text as NSString
        let position = cellPosition(at: location, in: table, text: ns) ?? (row: 0, column: 0)
        if insertColumn {
            let count = table.columns
            let at = min(position.column + 1, count)
            func insert(_ row: [String]) -> [String] {
                var row = row + Array(repeating: "", count: max(0, count - row.count))
                row.insert("", at: at)
                return row
            }
            table.header = insert(table.header)
            var alignments = table.alignments + Array(repeating: .none, count: max(0, count - table.alignments.count))
            alignments.insert(.none, at: at)
            table.alignments = alignments
            table.rows = table.rows.map(insert)
            let formatted = format(table) + (ns.substring(with: table.range).hasSuffix("\n") ? "\n" : "")
            let target = cellRanges(in: formatted, offset: table.range.location)[safe: max(position.row, 0)]?[safe: at]
            return TextEditing.Edit(range: table.range, replacement: formatted,
                                    selection: target ?? NSRange(location: table.range.location, length: 0))
        }
        let rowIndex = max(0, position.row - 2 + 1) // body index after the caret's row (header → first)
        table.rows.insert(Array(repeating: "", count: table.columns), at: min(rowIndex, table.rows.count))
        let formatted = format(table) + (ns.substring(with: table.range).hasSuffix("\n") ? "\n" : "")
        let target = cellRanges(in: formatted, offset: table.range.location)[safe: min(rowIndex, table.rows.count - 1) + 2]?[safe: 0]
        return TextEditing.Edit(range: table.range, replacement: formatted,
                                selection: target ?? NSRange(location: table.range.location, length: 0))
    }

    // MARK: Helpers

    /// The cells of a line: the text between unescaped pipes, trimmed (outer pipes optional).
    static func splitCells(_ line: String) -> [String] {
        var trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("|") { trimmed.removeFirst() }
        if trimmed.hasSuffix("|") && !trimmed.hasSuffix("\\|") { trimmed.removeLast() }
        var cells: [String] = []
        var current = ""
        var escaped = false
        var inCode = false
        for char in trimmed {
            if escaped { current.append(char); escaped = false; continue }
            if char == "\\" { current.append(char); escaped = true; continue }
            if char == "`" { inCode.toggle() }
            if char == "|" && !inCode {
                cells.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            } else {
                current.append(char)
            }
        }
        cells.append(current.trimmingCharacters(in: .whitespaces))
        return cells
    }

    static func alignment(_ cell: String) -> Alignment {
        let c = cell.trimmingCharacters(in: .whitespaces)
        switch (c.hasPrefix(":"), c.hasSuffix(":")) {
        case (true, true): return .center
        case (true, false): return .left
        case (false, true): return .right
        default: return .none
        }
    }

    /// Characters as they line up in a monospaced font (wide East Asian characters count twice).
    static func displayWidth(_ text: String) -> Int {
        text.unicodeScalars.reduce(0) { width, scalar in
            let v = scalar.value
            let wide = (0x1100...0x115F).contains(v) || (0x2E80...0xA4CF).contains(v) || (0xAC00...0xD7A3).contains(v)
                || (0xF900...0xFAFF).contains(v) || (0xFE30...0xFE4F).contains(v) || (0xFF00...0xFF60).contains(v)
                || (0x1F300...0x1FAFF).contains(v)
            let combining = (0x0300...0x036F).contains(v) || v == 0x200D || (0xFE00...0xFE0F).contains(v)
            return width + (combining ? 0 : wide ? 2 : 1)
        }
    }

    private static func pad(_ text: String, to width: Int, alignment: Alignment) -> String {
        let space = max(0, width - displayWidth(text))
        switch alignment {
        case .right: return String(repeating: " ", count: space) + text
        case .center:
            let left = space / 2
            return String(repeating: " ", count: left) + text + String(repeating: " ", count: space - left)
        default: return text + String(repeating: " ", count: space)
        }
    }

    private static func lineText(_ range: NSRange, _ ns: NSString) -> String {
        ns.substring(with: range).trimmingCharacters(in: .newlines)
    }

    private static func lineTexts(in range: NSRange, _ ns: NSString) -> [String] {
        var lines: [String] = []
        var location = range.location
        while location < NSMaxRange(range) {
            let line = ns.lineRange(for: NSRange(location: location, length: 0))
            lines.append(lineText(line, ns))
            location = NSMaxRange(line)
        }
        return lines
    }

    /// Row (0 header, 1 delimiter, 2… body) and column of `location` in the table.
    static func cellPosition(at location: Int, in table: Table, text ns: NSString) -> (row: Int, column: Int)? {
        let cells = cellRanges(in: ns.substring(with: table.range), offset: table.range.location)
        for (row, ranges) in cells.enumerated() {
            for (column, range) in ranges.enumerated()
            where location >= range.location - 1 && location <= NSMaxRange(range) + 1 {
                return (row, column)
            }
        }
        return nil
    }

    /// The content range of every cell (UTF-16, shifted by `offset`), row by row.
    static func cellRanges(in tableText: String, offset: Int) -> [[NSRange]] {
        let ns = tableText as NSString
        var result: [[NSRange]] = []
        var location = 0
        while location < ns.length {
            let line = ns.lineRange(for: NSRange(location: location, length: 0))
            var ranges: [NSRange] = []
            var index = line.location
            let end = NSMaxRange(line)
            // Skip indentation and an opening pipe.
            while index < end, ns.character(at: index) == 32 { index += 1 }
            if index < end, ns.character(at: index) == 124 { index += 1 }
            var cellStart = index
            var inCode = false
            while index <= end {
                let atEnd = index == end || ns.character(at: index) == 10
                let unit: unichar = atEnd ? 124 : ns.character(at: index)
                if unit == 96 { inCode.toggle() }
                if unit == 92, index + 1 < end { index += 2; continue }
                if (unit == 124 && !inCode) || atEnd {
                    var start = cellStart, stop = index
                    while start < stop, ns.character(at: start) == 32 { start += 1 }
                    while stop > start, ns.character(at: stop - 1) == 32 { stop -= 1 }
                    if !(atEnd && cellStart == index) {
                        ranges.append(NSRange(location: offset + start, length: stop - start))
                    }
                    cellStart = index + 1
                    if atEnd { break }
                }
                index += 1
            }
            result.append(ranges)
            location = NSMaxRange(line)
        }
        return result
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
