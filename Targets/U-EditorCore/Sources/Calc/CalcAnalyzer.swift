import Foundation

/// What the calculation features may do (Settings › Editor › Calculations).
struct CalcOptions: Equatable {
    var enabled = true
    /// `12 * 3 =` shows its result (and `name = expr` defines variables in prose files).
    var inline = true
    /// ```calc blocks (and whole .calc files) evaluate every line.
    var blocks = true
    /// `=SUM(above)` style formulas in Markdown tables.
    var tables = true
    var fractionDigits = 6
}

/// A computed result shown next to the text: `location` is the UTF-16 offset right after the text it belongs to.
struct CalcAnnotation: Equatable {
    enum Kind: Equatable {
        /// `expr =`: the result can be inserted after the `=`.
        case inline
        /// A line of a calc block or a variable definition: shown as `→ value`.
        case value
        /// A table formula cell.
        case table
        case error
    }

    var line: Int
    var location: Int
    var text: String
    var kind: Kind
    /// Cell name for table formulas ("D3").
    var label: String? = nil
}

/// Finds calculations in a document. Pure and synchronous; callers debounce.
enum CalcAnalyzer {
    /// Languages whose whole lines are prose (inline calculations anywhere, variables allowed).
    static let proseLanguages: Set<String> = ["markdown", "md", "text", "plain", "plaintext", "txt", "calc", ""]

    /// Line-comment markers per language for inline calculations inside code comments.
    static func commentMarkers(for language: String) -> [String] {
        switch language {
        case "python", "shell", "bash", "sh", "zsh", "ruby", "yaml", "yml", "toml", "perl", "r", "makefile",
             "dockerfile", "elixir", "powershell", "julia", "nim", "conf", "ini":
            return ["#"]
        case "sql", "lua", "haskell", "ada", "elm":
            return ["--"]
        case "latex", "tex", "matlab", "erlang":
            return ["%"]
        case "lisp", "clojure", "scheme", "asm":
            return [";"]
        case "html", "xml":
            return ["<!--"]
        default:
            return ["//", "/*", "#", "--"] // C-like languages and CSS; # and -- cover config files of unknown type
        }
    }

    static func annotations(for text: String, languageId: String?, options: CalcOptions) -> [CalcAnnotation] {
        guard options.enabled else { return [] }
        let language = languageId?.lowercased() ?? ""
        let isProse = proseLanguages.contains(language)
        let isMarkdown = ["markdown", "md"].contains(language)
        let lines = splitLines(text)
        var result: [CalcAnnotation] = []
        var engine = CalcEngine()

        if language == "calc" {
            if options.blocks {
                result += evaluateBlock(lines: lines[...], engine: &engine, options: options)
            }
            return result
        }

        var index = 0
        while index < lines.count {
            let line = lines[index]
            let trimmed = line.text.trimmingCharacters(in: .whitespaces)

            // ```calc blocks in Markdown
            if isMarkdown, trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                let fence = String(trimmed.prefix(3))
                let info = trimmed.dropFirst(3).trimmingCharacters(in: .whitespaces).lowercased()
                var end = index + 1
                while end < lines.count, !lines[end].text.trimmingCharacters(in: .whitespaces).hasPrefix(fence) { end += 1 }
                if options.blocks, info == "calc" || info == "calculate" || info == "math-calc" {
                    var blockEngine = engine
                    result += evaluateBlock(lines: lines[(index + 1)..<end], engine: &blockEngine, options: options)
                    // Variables of a calc block stay available below it.
                    engine.variables.merge(blockEngine.variables) { _, new in new }
                }
                index = end + 1
                continue
            }

            // Markdown tables
            if isMarkdown, options.tables, trimmed.hasPrefix("|"), index + 1 < lines.count,
               isTableSeparator(lines[index + 1].text) {
                var end = index + 2
                while end < lines.count, lines[end].text.trimmingCharacters(in: .whitespaces).hasPrefix("|") { end += 1 }
                result += TableCalculator.annotations(header: lines[index], body: Array(lines[(index + 2)..<end]),
                                                      options: options)
                index = end
                continue
            }

            if options.inline {
                if let annotation = inlineAnnotation(for: line, isProse: isProse, language: language,
                                                     engine: &engine, options: options) {
                    result.append(annotation)
                }
            }
            index += 1
        }
        return result
    }

    // MARK: - Lines

    struct Line {
        var number: Int
        /// UTF-16 offset of the line start.
        var start: Int
        var text: String
        var utf16Length: Int { (text as NSString).length }
        var end: Int { start + utf16Length }
    }

    static func splitLines(_ text: String) -> [Line] {
        var lines: [Line] = []
        var offset = 0
        for (number, raw) in text.components(separatedBy: "\n").enumerated() {
            let lineText = raw.hasSuffix("\r") ? String(raw.dropLast()) : raw
            lines.append(Line(number: number, start: offset, text: lineText))
            offset += (raw as NSString).length + 1
        }
        return lines
    }

    static func isTableSeparator(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("-"), trimmed.hasPrefix("|") || trimmed.hasPrefix(":") || trimmed.hasPrefix("-") else { return false }
        return trimmed.allSatisfy { "|:- ".contains($0) }
    }

    // MARK: - Inline

    /// `expr =` at the end of a line (prose) or of a comment (code), and `name = expr` variable definitions
    /// in prose.
    static func inlineAnnotation(for line: Line, isProse: Bool, language: String,
                                 engine: inout CalcEngine, options: CalcOptions) -> CalcAnnotation? {
        var body = line.text
        var bodyOffset = 0
        if !isProse {
            // Only the comment part of a code line.
            var found = false
            for marker in commentMarkers(for: language) {
                if let range = body.range(of: marker) {
                    let prefix = String(body[..<range.lowerBound])
                    bodyOffset = (prefix as NSString).length + (marker as NSString).length
                    body = String(body[range.upperBound...])
                    found = true
                    break
                }
            }
            guard found else { return nil }
        } else {
            body = stripProsePrefix(body, offset: &bodyOffset)
        }

        var trimmedRight = trimmingTrailingWhitespace(body)
        // Closed comments: "<!-- 2 * 3 = -->", "/* 2 * 3 = */".
        if !isProse {
            for closer in ["-->", "*/"] where trimmedRight.hasSuffix(closer) {
                trimmedRight = trimmingTrailingWhitespace(String(trimmedRight.dropLast(closer.count)))
            }
        }
        if trimmedRight.hasSuffix("="), !trimmedRight.hasSuffix("==") , !trimmedRight.hasSuffix("!="),
           !trimmedRight.hasSuffix("<="), !trimmedRight.hasSuffix(">=") {
            let beforeEquals = String(trimmedRight.dropLast())
            guard let expression = bestExpressionSuffix(of: beforeEquals, engine: engine) else { return nil }
            guard let value = try? engine.evaluate(expression) else { return nil }
            let equalsLocation = line.start + bodyOffset + (trimmedRight as NSString).length
            return CalcAnnotation(line: line.number, location: equalsLocation,
                                  text: CalcEngine.format(value, fractionDigits: options.fractionDigits), kind: .inline)
        }

        // Variable definitions (prose only): "price = 120", "tax = price * 19%".
        if isProse, let definition = parseDefinition(trimmedRight) {
            guard let value = try? engine.value(of: definition.expression) else { return nil }
            engine.variables[definition.name] = value
            engine.ans = value
            guard CalcEngine.isCalculation(definition.expression) else { return nil }
            return CalcAnnotation(line: line.number, location: line.start + bodyOffset + (trimmedRight as NSString).length,
                                  text: CalcEngine.format(value, fractionDigits: options.fractionDigits), kind: .value)
        }
        return nil
    }

    private static let prosePrefixRegex = try? NSRegularExpression(
        pattern: #"^\s*(?:>\s*)*(?:[-*+]\s+(?:\[[ xX]\]\s+)?|\d+[.)]\s+|#{1,6}\s+)?"#)
    private static let definitionRegex = try? NSRegularExpression(pattern: #"^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.+?)\s*$"#)

    /// `text` without trailing spaces, tabs and line breaks.
    static func trimmingTrailingWhitespace(_ text: String) -> String {
        var result = Substring(text)
        while let last = result.last, last.isWhitespace { result.removeLast() }
        return String(result)
    }

    /// Removes list markers, quote markers and heading hashes so "- 3 * 4 =" works.
    static func stripProsePrefix(_ text: String, offset: inout Int) -> String {
        guard let regex = prosePrefixRegex,
              let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)),
              match.range.length > 0 else { return text }
        offset += match.range.length
        return (text as NSString).substring(from: match.range.length)
    }

    /// The longest suffix of `text` that is a calculation ("Total: 12 * 3" → "12 * 3", "rent + food" → itself).
    static func bestExpressionSuffix(of text: String, engine: CalcEngine) -> String? {
        let candidate = text.trimmingCharacters(in: .whitespaces)
        guard !candidate.isEmpty else { return nil }
        let chars = Array(candidate)
        for start in 0..<chars.count {
            // Only start at word boundaries.
            if start > 0 {
                let previous = chars[start - 1]
                guard previous.isWhitespace || previous == ":" else { continue }
            }
            let suffix = String(chars[start...]).trimmingCharacters(in: .whitespaces)
            guard !suffix.isEmpty else { continue }
            if (try? engine.value(of: suffix)) != nil {
                let isSingleVariable = engine.variables[suffix] != nil
                if CalcEngine.isCalculation(suffix) && (isSingleVariable || containsOperatorOrCall(suffix)) {
                    return suffix
                }
                if isSingleVariable { return suffix }
                return nil // a bare number like "5 =" is not a calculation
            }
        }
        return nil
    }

    static func containsOperatorOrCall(_ text: String) -> Bool {
        guard let tokens = try? CalcEngine.tokenize(text) else { return false }
        return tokens.contains { if case .op = $0 { return true }; if case .leftParen = $0 { return true }; return false }
    }

    /// `name = expression` with an identifier on the left.
    static func parseDefinition(_ text: String) -> (name: String, expression: String)? {
        guard text.contains("="), let regex = definitionRegex,
              let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) else { return nil }
        let ns = text as NSString
        let name = ns.substring(with: match.range(at: 1))
        let expression = ns.substring(with: match.range(at: 2))
        guard !expression.hasPrefix("="), CalcEngine.constants[name] == nil else { return nil }
        return (name, expression)
    }

    // MARK: - Blocks

    /// Evaluates every line: `name = expr` assigns, `expr` computes, `total`/`sum` adds the results since the
    /// last blank line, `#`/`//` start comments.
    static func evaluateBlock(lines: ArraySlice<Line>, engine: inout CalcEngine, options: CalcOptions) -> [CalcAnnotation] {
        var result: [CalcAnnotation] = []
        var runningResults: [Double] = []
        for line in lines {
            var content = line.text
            for marker in ["//", "#"] {
                if let range = content.range(of: marker) { content = String(content[..<range.lowerBound]) }
            }
            let trimmed = content.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                runningResults.removeAll()
                continue
            }
            // "Groceries:" is a label, not a calculation.
            if trimmed.hasSuffix(":") { continue }
            let endLocation = line.start + (trimmingTrailingWhitespace(content) as NSString).length

            var expression = trimmed
            var target: String?
            if let definition = parseDefinition(trimmed) {
                target = definition.name
                expression = definition.expression
            }
            if expression.hasSuffix("=") { expression = String(expression.dropLast()) }

            let lowered = expression.lowercased().trimmingCharacters(in: .whitespaces)
            let value: Double?
            let isTotal = (lowered == "total" || lowered == "sum") && engine.variables[expression] == nil
            if isTotal {
                value = runningResults.reduce(0, +)
                engine.ans = value
            } else {
                value = try? engine.evaluate(expression)
            }

            if let value {
                if let target { engine.variables[target] = value }
                // `total` adds the results above it (named values like "rent = 950" included), not earlier totals.
                if !isTotal { runningResults.append(value) }
                result.append(CalcAnnotation(line: line.number, location: endLocation,
                                             text: CalcEngine.format(value, fractionDigits: options.fractionDigits), kind: .value))
            } else {
                let message = errorMessage(for: expression, engine: engine)
                result.append(CalcAnnotation(line: line.number, location: endLocation, text: message, kind: .error))
            }
        }
        return result
    }

    static func errorMessage(for expression: String, engine: CalcEngine) -> String {
        do {
            _ = try engine.value(of: expression)
            return ""
        } catch {
            return (error as? LocalizedError)?.errorDescription ?? "Error"
        }
    }
}

/// Spreadsheet-like formulas in Markdown tables.
///
/// Columns are A, B, C…; rows are the body rows 1, 2, 3… (the header row is not counted). A cell whose text starts
/// with `=` is a formula: `=SUM(above)`, `=AVG(left)`, `=SUM(B)`, `=MAX(B1:B4)`, `=B2*C2*1.19`. Plain cells are read as
/// numbers when possible (`$1,200.50`, `19%`).
enum TableCalculator {
    struct Cell {
        var text: String
        /// UTF-16 offset just after the trimmed cell text.
        var endLocation: Int
    }

    /// Splits a table row into cells with their positions (`\|` is an escaped pipe inside a cell).
    static func cells(of line: CalcAnalyzer.Line) -> [Cell] {
        let ns = line.text as NSString
        var segments: [(start: Int, end: Int)] = []
        var segmentStart = 0
        var index = 0
        while index < ns.length {
            let char = ns.character(at: index)
            if char == 92 { // backslash escapes the next character
                index += 2
                continue
            }
            if char == 124 { // |
                segments.append((segmentStart, index))
                segmentStart = index + 1
            }
            index += 1
        }
        segments.append((segmentStart, ns.length))

        func isBlank(_ segment: (start: Int, end: Int)) -> Bool {
            ns.substring(with: NSRange(location: segment.start, length: segment.end - segment.start))
                .trimmingCharacters(in: .whitespaces).isEmpty
        }
        let trimmedRow = line.text.trimmingCharacters(in: .whitespaces)
        if trimmedRow.hasPrefix("|"), let first = segments.first, isBlank(first) { segments.removeFirst() }
        if trimmedRow.hasSuffix("|"), let last = segments.last, isBlank(last) { segments.removeLast() }

        return segments.map { segment in
            let raw = ns.substring(with: NSRange(location: segment.start, length: segment.end - segment.start))
            let rightTrimmed = raw.replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression)
            return Cell(text: raw.trimmingCharacters(in: .whitespaces),
                        endLocation: line.start + segment.start + (rightTrimmed as NSString).length)
        }
    }

    static func number(from text: String) -> Double? {
        var cleaned = text.trimmingCharacters(in: .whitespaces)
        for symbol in ["$", "€", "£", "¥", "CHF", "*", "_", "`"] { cleaned = cleaned.replacingOccurrences(of: symbol, with: "") }
        cleaned = cleaned.trimmingCharacters(in: .whitespaces)
        var isPercent = false
        if cleaned.hasSuffix("%") { isPercent = true; cleaned.removeLast() }
        cleaned = cleaned.replacingOccurrences(of: ",", with: "")
        guard let value = Double(cleaned) else { return nil }
        return isPercent ? value / 100 : value
    }

    static func columnLetter(_ index: Int) -> String {
        var n = index
        var letters = ""
        repeat {
            letters = String(UnicodeScalar(UInt8(65 + n % 26))) + letters
            n = n / 26 - 1
        } while n >= 0
        return letters
    }

    static func columnIndex(_ letters: String) -> Int? {
        var value = 0
        for scalar in letters.uppercased().unicodeScalars {
            guard scalar.value >= 65, scalar.value <= 90 else { return nil }
            value = value * 26 + Int(scalar.value - 64)
        }
        return value - 1
    }

    /// Computes every formula in the body rows. Returns values per (row, column) for formula cells.
    static func evaluate(body: [[String]]) -> [[Double?]] {
        var values: [[Double?]] = body.map { $0.map(number(from:)) }
        var state: [[Int]] = body.map { $0.map { _ in 0 } } // 0 = not visited, 1 = in progress, 2 = done

        func value(_ row: Int, _ column: Int) -> Double? {
            guard row >= 0, row < body.count, column >= 0, column < body[row].count else { return nil }
            let text = body[row][column]
            guard text.hasPrefix("=") else { return values[row][column] }
            if state[row][column] == 2 { return values[row][column] }
            if state[row][column] == 1 { return nil } // circular reference
            state[row][column] = 1
            let computed = evaluateFormula(String(text.dropFirst()), row: row, column: column, lookup: value)
            values[row][column] = computed
            state[row][column] = 2
            return computed
        }

        for row in body.indices {
            for column in body[row].indices where body[row][column].hasPrefix("=") {
                _ = value(row, column)
            }
        }
        return values.enumerated().map { rowIndex, row in
            row.enumerated().map { columnIndex, v in body[rowIndex][columnIndex].hasPrefix("=") ? v : nil }
        }
    }

    /// Replaces ranges and references with numbers, then evaluates with `CalcEngine`.
    static func evaluateFormula(_ formula: String, row: Int, column: Int,
                                lookup: (Int, Int) -> Double?) -> Double? {
        var expression = formula
        let rowCount = 10_000

        func list(_ cells: [(Int, Int)]) -> String {
            let numbers = cells.compactMap { lookup($0.0, $0.1) }
            return numbers.isEmpty ? "0" : numbers.map { CalcEngine.format($0, fractionDigits: 12) }.joined(separator: "; ")
        }

        // above / below / left / right
        let directional: [(String, () -> [(Int, Int)])] = [
            ("above", { (0..<row).map { ($0, column) } }),
            ("below", { ((row + 1)..<(row + 1 + rowCount)).map { ($0, column) } }),
            ("left", { (0..<column).map { (row, $0) } }),
            ("right", { ((column + 1)..<(column + 64)).map { (row, $0) } })
        ]
        for (word, cells) in directional {
            // Only look the cells up when the word is used: evaluating them eagerly would compute other formula
            // cells while this one is still in progress and mistake that for a circular reference.
            let pattern = "\\b\(word)\\b"
            guard expression.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil else { continue }
            expression = expression.replacingOccurrences(of: pattern, with: list(cells()),
                                                         options: [.regularExpression, .caseInsensitive])
        }

        // Ranges: B1:B4, A2:C2
        if let rangeRegex = try? NSRegularExpression(pattern: #"\b([A-Za-z]{1,2})(\d+):([A-Za-z]{1,2})(\d+)\b"#) {
            while let match = rangeRegex.firstMatch(in: expression, range: NSRange(location: 0, length: (expression as NSString).length)) {
                let ns = expression as NSString
                guard let c1 = columnIndex(ns.substring(with: match.range(at: 1))),
                      let r1 = Int(ns.substring(with: match.range(at: 2))),
                      let c2 = columnIndex(ns.substring(with: match.range(at: 3))),
                      let r2 = Int(ns.substring(with: match.range(at: 4))) else { return nil }
                // Clamped to the table: "A1:A999999999" must not build a billion cells.
                var cells: [(Int, Int)] = []
                let firstRow = max(1, min(r1, r2)), lastRow = min(rowCount, max(r1, r2))
                let firstColumn = max(0, min(c1, c2)), lastColumn = min(63, max(c1, c2))
                if firstRow <= lastRow && firstColumn <= lastColumn {
                    for r in firstRow...lastRow {
                        for c in firstColumn...lastColumn { cells.append((r - 1, c)) }
                    }
                }
                expression = ns.replacingCharacters(in: match.range, with: list(cells))
            }
        }

        // Whole columns inside a function: SUM(B) -> every other body cell of column B.
        if let columnRegex = try? NSRegularExpression(pattern: #"\(\s*([A-Za-z]{1,2})\s*\)"#) {
            while let match = columnRegex.firstMatch(in: expression, range: NSRange(location: 0, length: (expression as NSString).length)) {
                let ns = expression as NSString
                let letters = ns.substring(with: match.range(at: 1))
                guard CalcEngine.constants[letters.lowercased()] == nil, let c = columnIndex(letters) else { break }
                let cells = (0..<rowCount).filter { $0 != row || c != column }.map { ($0, c) }
                expression = ns.replacingCharacters(in: match.range, with: "(" + list(cells) + ")")
            }
        }

        // Single references: B2
        if let refRegex = try? NSRegularExpression(pattern: #"\b([A-Za-z]{1,2})(\d+)\b"#) {
            while let match = refRegex.firstMatch(in: expression, range: NSRange(location: 0, length: (expression as NSString).length)) {
                let ns = expression as NSString
                guard let c = columnIndex(ns.substring(with: match.range(at: 1))),
                      let r = Int(ns.substring(with: match.range(at: 2))),
                      let v = lookup(r - 1, c) else { return nil }
                expression = ns.replacingCharacters(in: match.range, with: "(" + CalcEngine.format(v, fractionDigits: 12) + ")")
            }
        }

        return try? CalcEngine().value(of: expression)
    }

    static func annotations(header: CalcAnalyzer.Line, body: [CalcAnalyzer.Line], options: CalcOptions) -> [CalcAnnotation] {
        let rows = body.map(cells(of:))
        guard rows.contains(where: { $0.contains { $0.text.hasPrefix("=") } }) else { return [] }
        let values = evaluate(body: rows.map { $0.map(\.text) })
        var result: [CalcAnnotation] = []
        for (rowIndex, row) in rows.enumerated() {
            for (columnIndex, cell) in row.enumerated() where cell.text.hasPrefix("=") {
                let line = body[rowIndex]
                if let value = values[rowIndex][columnIndex] {
                    result.append(CalcAnnotation(line: line.number, location: cell.endLocation,
                                                 text: CalcEngine.format(value, fractionDigits: options.fractionDigits), kind: .table,
                                                 label: columnLetter(columnIndex) + "\(rowIndex + 1)"))
                } else {
                    result.append(CalcAnnotation(line: line.number, location: cell.endLocation, text: "?", kind: .error,
                                                 label: columnLetter(columnIndex) + "\(rowIndex + 1)"))
                }
            }
        }
        return result
    }

    /// Markdown with every formula cell replaced by its value (for the preview).
    static func replacingFormulas(inTableLines lines: [String], options: CalcOptions) -> [String] {
        guard lines.count >= 3 else { return lines }
        let parsed = lines.enumerated().map { CalcAnalyzer.Line(number: $0.offset, start: 0, text: $0.element) }
        let bodyLines = Array(parsed[2...])
        let rows = bodyLines.map(cells(of:))
        let values = evaluate(body: rows.map { $0.map(\.text) })
        var output = Array(lines[0..<2])
        for (rowIndex, row) in rows.enumerated() {
            var cellsText = row.map(\.text)
            for (columnIndex, text) in cellsText.enumerated() where text.hasPrefix("=") {
                let shown = values[rowIndex][columnIndex].map { CalcEngine.format($0, fractionDigits: options.fractionDigits) } ?? "⚠︎"
                cellsText[columnIndex] = "**\(shown)**"
            }
            output.append("| " + cellsText.map { $0.replacingOccurrences(of: "|", with: "\\|") }.joined(separator: " | ") + " |")
        }
        return output
    }
}
