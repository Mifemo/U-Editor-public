import Foundation

/// OpenDocument text (ODT, flat FODT) and spreadsheets (ODS).
public enum OpenDocumentReader {
    /// ODT: `content.xml` + `styles.xml` of the container.
    public static func markdown(fromODT archive: any ZipArchive) throws -> String {
        guard let content = OfficeArchive.parseXML(archive, "content.xml") else {
            throw FormatError.parse("Not an OpenDocument file (content.xml missing).")
        }
        var roots = [content]
        if let styles = OfficeArchive.parseXML(archive, "styles.xml") { roots.append(styles) }
        return try render(content: content, styleRoots: roots)
    }

    /// FODT: one XML file.
    public static func markdown(fromFODT data: Data) throws -> String {
        let root = try OXNode.parse(data)
        return try render(content: root, styleRoots: [root])
    }

    private static func render(content: OXNode, styleRoots: [OXNode]) throws -> String {
        guard let text = content.descendants("text").first(where: { $0.name == "office:text" }) ?? content.descendants("text").first
        else { throw FormatError.parse("The document has no text body.") }
        let converter = ODFConverter(styleRoots: styleRoots)
        var blocks = MDBlocks()
        converter.blocks(of: text, into: &blocks)
        let result = blocks.joined()
        return result.isEmpty ? "" : result + "\n"
    }

    /// ODS / flat ODS: all sheets.
    public static func sheets(fromODS archive: any ZipArchive) throws -> [SheetTable] {
        guard let content = OfficeArchive.parseXML(archive, "content.xml") else {
            throw FormatError.parse("Not an OpenDocument file (content.xml missing).")
        }
        return sheets(in: content)
    }

    static func sheets(in root: OXNode) -> [SheetTable] {
        guard let body = root.descendants("spreadsheet").first else { return [] }
        return body.kids("table").map { (table: OXNode) -> SheetTable in
            var rows: [[String]] = []
            for row in rowElements(table) {
                let repeated = max(0, min(Int(row.attr("number-rows-repeated") ?? "") ?? 1, 100))
                var cells: [String] = []
                for cell in row.elements where cell.local == "table-cell" || cell.local == "covered-table-cell" {
                    let value = cellValue(cell)
                    let times = max(0, Int(cell.attr("number-columns-repeated") ?? "") ?? 1)
                    cells.append(contentsOf: Array(repeating: value, count: value.isEmpty ? min(times, 256) : min(times, 100)))
                }
                while let last = cells.last, last.isEmpty { cells.removeLast() }
                let copies = cells.isEmpty ? 1 : repeated
                for _ in 0..<copies { rows.append(cells) }
            }
            while let last = rows.last, last.isEmpty { rows.removeLast() }
            return SheetTable(name: table.attr("name") ?? "Sheet", table: tableModel(rows))
        }
    }

    private static func rowElements(_ table: OXNode) -> [OXNode] {
        var rows: [OXNode] = []
        for element in table.elements {
            switch element.local {
            case "table-row": rows.append(element)
            case "table-header-rows", "table-row-group", "table-rows": rows.append(contentsOf: rowElements(element))
            default: break
            }
        }
        return rows
    }

    private static func cellValue(_ cell: OXNode) -> String {
        let display = cell.kids("p").map { $0.plainText }.joined(separator: "\n")
        switch cell.attr("value-type") {
        case "float": return cell.attr("value") ?? display
        case "percentage", "currency": return display.isEmpty ? (cell.attr("value") ?? "") : display
        case "date": return cell.attr("date-value") ?? display
        case "time": return cell.attr("time-value") ?? display
        case "boolean": return (cell.attr("boolean-value") ?? display).uppercased()
        case "string": return cell.attr("string-value") ?? display
        default: return display
        }
    }
}

/// One sheet of a spreadsheet; the first row becomes the header.
public struct SheetTable: Sendable, Equatable {
    public var name: String
    public var table: TableModel

    public init(name: String, table: TableModel) {
        self.name = name
        self.table = table
    }
}

func tableModel(_ rows: [[String]]) -> TableModel {
    guard let first = rows.first else { return TableModel() }
    return TableModel(header: first, rows: Array(rows.dropFirst()))
}

/// Maps ODF text content (headings, paragraphs, lists, tables, inline styles) to Markdown.
struct ODFConverter {
    private struct Flags { var bold = false; var italic = false; var strike = false }

    private let flags: [String: Flags]
    /// list style name → level (1-based) → ordered?
    private let listStyles: [String: [Int: Bool]]

    init(styleRoots: [OXNode]) {
        var parents: [String: String] = [:]
        var own: [String: Flags] = [:]
        var lists: [String: [Int: Bool]] = [:]
        for root in styleRoots {
            for style in root.descendants("style") {
                guard let name = style.attr("name") else { continue }
                if let parent = style.attr("parent-style-name") { parents[name] = parent }
                var flag = Flags()
                if let props = style.child("text-properties") {
                    let weight = props.attr("font-weight") ?? ""
                    flag.bold = weight == "bold" || (Int(weight) ?? 0) >= 600
                    let fontStyle = props.attr("font-style") ?? ""
                    flag.italic = fontStyle == "italic" || fontStyle == "oblique"
                    let line = props.attr("text-line-through-style") ?? "none"
                    flag.strike = line != "none"
                }
                own[name] = flag
            }
            for listStyle in root.descendants("list-style") {
                guard let name = listStyle.attr("name") else { continue }
                var levels: [Int: Bool] = [:]
                for level in listStyle.elements {
                    let index = Int(level.attr("level") ?? "") ?? 1
                    levels[index] = level.local == "list-level-style-number"
                }
                lists[name] = levels
            }
        }
        var resolved: [String: Flags] = [:]
        for (name, flag) in own {
            var merged = flag
            var current = parents[name]
            var depth = 0
            while let parent = current, depth < 5 {
                if let inherited = own[parent] {
                    merged.bold = merged.bold || inherited.bold
                    merged.italic = merged.italic || inherited.italic
                    merged.strike = merged.strike || inherited.strike
                }
                current = parents[parent]
                depth += 1
            }
            resolved[name] = merged
        }
        flags = resolved
        listStyles = lists
    }

    func blocks(of container: OXNode, into out: inout MDBlocks) {
        for element in container.elements {
            switch element.local {
            case "h":
                let level = min(max(Int(element.attr("outline-level") ?? "") ?? 1, 1), 6)
                let text = OfficeMarkdown.render(inline(element, base: Flags()), plain: true)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty { out.add(String(repeating: "#", count: level) + " " + text) }
            case "p":
                out.add(paragraphText(element))
            case "list":
                list(element, depth: 0, styleName: nil, into: &out)
            case "table":
                out.add(table(element))
            case "section", "text-box", "frame":
                blocks(of: element, into: &out)
            default:
                break
            }
        }
    }

    func paragraphText(_ p: OXNode) -> String {
        let base = p.attr("style-name").flatMap { flags[$0] } ?? Flags()
        return OfficeMarkdown.render(inline(p, base: base)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func list(_ node: OXNode, depth: Int, styleName: String?, into out: inout MDBlocks) {
        let style = node.attr("style-name") ?? styleName
        let ordered = style.flatMap { listStyles[$0]?[depth + 1] } ?? false
        let indent = String(repeating: "    ", count: depth)
        for item in node.elements where item.local == "list-item" || item.local == "list-header" {
            var first = true
            for child in item.elements {
                switch child.local {
                case "p", "h":
                    let text = child.local == "h"
                        ? OfficeMarkdown.render(inline(child, base: Flags()), plain: true).trimmingCharacters(in: .whitespacesAndNewlines)
                        : paragraphText(child)
                    guard !text.isEmpty else { continue }
                    out.add(indent + (first ? (ordered ? "1. " : "- ") : "  ") + text, list: true)
                    first = false
                case "list":
                    list(child, depth: depth + 1, styleName: style, into: &out)
                default:
                    break
                }
            }
        }
    }

    private func table(_ node: OXNode) -> String {
        var rows: [[String]] = []
        func collect(_ parent: OXNode) {
            for element in parent.elements {
                switch element.local {
                case "table-row":
                    var cells: [String] = []
                    for cell in element.elements where cell.local == "table-cell" || cell.local == "covered-table-cell" {
                        let text = cell.kids("p").map { paragraphText($0) }.filter { !$0.isEmpty }.joined(separator: " ")
                        let times = max(0, Int(cell.attr("number-columns-repeated") ?? "") ?? 1)
                        cells.append(contentsOf: Array(repeating: text, count: min(times, 20)))
                    }
                    rows.append(cells)
                case "table-header-rows", "table-row-group", "table-rows":
                    collect(element)
                default:
                    break
                }
            }
        }
        collect(node)
        guard let header = rows.first else { return "" }
        return FormatMarkdown.renderTable(TableModel(header: header, rows: Array(rows.dropFirst())))
            .trimmingCharacters(in: .newlines)
    }

    private func inline(_ node: OXNode, base: Flags) -> [MDRun] {
        var runs: [MDRun] = []
        for item in node.content {
            switch item {
            case .text(let text):
                runs.append(MDRun(text: OfficeMarkdown.escape(OfficeMarkdown.collapseWhitespace(text)),
                                  bold: base.bold, italic: base.italic, strike: base.strike))
            case .element(let element):
                switch element.local {
                case "span":
                    var merged = base
                    if let flag = element.attr("style-name").flatMap({ flags[$0] }) {
                        merged.bold = merged.bold || flag.bold
                        merged.italic = merged.italic || flag.italic
                        merged.strike = merged.strike || flag.strike
                    }
                    runs.append(contentsOf: inline(element, base: merged))
                case "a":
                    let label = OfficeMarkdown.render(inline(element, base: base))
                    if let href = element.attrs["xlink:href"], !label.isEmpty {
                        runs.append(MDRun(text: "[\(label)](\(href))"))
                    } else {
                        runs.append(MDRun(text: label))
                    }
                case "s":
                    runs.append(MDRun(text: String(repeating: " ", count: max(0, min(Int(element.attr("c") ?? "") ?? 1, 64)))))
                case "tab":
                    runs.append(MDRun(text: " "))
                case "line-break":
                    runs.append(MDRun(text: "  \n"))
                case "frame":
                    for image in element.descendants("image") {
                        guard let href = image.attrs["xlink:href"] else { continue }
                        let alt = element.child("desc")?.plainText ?? element.child("title")?.plainText ?? ""
                        runs.append(MDRun(text: "![\(alt)](\(href))"))
                    }
                case "note", "annotation", "bookmark", "bookmark-start", "bookmark-end", "soft-page-break":
                    break
                default:
                    runs.append(contentsOf: inline(element, base: base))
                }
            }
        }
        return runs
    }
}
