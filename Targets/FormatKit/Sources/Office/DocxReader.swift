import Foundation

/// Word (.docx) to Markdown: paragraph styles become headings and lists, runs become bold/italic/strike,
/// tables become pipe tables, images become links to their media path. Pure XML, no AppKit.
public enum DocxReader {
    public static func markdown(from archive: any ZipArchive) throws -> String {
        guard let document = OfficeArchive.parseXML(archive, "word/document.xml"),
              let body = document.child("body") else {
            throw FormatError.parse("Not a Word document (word/document.xml missing).")
        }
        let converter = DocxConverter(
            styles: DocxConverter.parseStyles(OfficeArchive.parseXML(archive, "word/styles.xml")),
            numbering: DocxConverter.parseNumbering(OfficeArchive.parseXML(archive, "word/numbering.xml")),
            rels: OfficePath.relationships(archive, part: "word/document.xml"))
        var blocks = MDBlocks()
        converter.blocks(of: body, into: &blocks)
        let text = blocks.joined()
        return text.isEmpty ? "" : text + "\n"
    }
}

struct DocxStyle {
    var name: String
    var outline: Int?
    var numId: String?
    var ilvl: Int?
    var basedOn: String?
}

struct DocxConverter {
    let styles: [String: DocxStyle]
    /// numId → level → ordered?
    let numbering: [String: [Int: Bool]]
    let rels: [String: (target: String, type: String, external: Bool)]

    static func parseStyles(_ root: OXNode?) -> [String: DocxStyle] {
        guard let root else { return [:] }
        var out: [String: DocxStyle] = [:]
        for style in root.kids("style") {
            guard let id = style.attr("styleId") else { continue }
            let pPr = style.child("pPr")
            let numPr = pPr?.child("numPr")
            out[id] = DocxStyle(
                name: style.child("name")?.attr("val") ?? id,
                outline: pPr?.child("outlineLvl")?.attr("val").flatMap { Int($0) },
                numId: numPr?.child("numId")?.attr("val"),
                ilvl: numPr?.child("ilvl")?.attr("val").flatMap { Int($0) },
                basedOn: style.child("basedOn")?.attr("val"))
        }
        return out
    }

    static func parseNumbering(_ root: OXNode?) -> [String: [Int: Bool]] {
        guard let root else { return [:] }
        var abstract: [String: [Int: Bool]] = [:]
        for node in root.kids("abstractNum") {
            guard let id = node.attr("abstractNumId") else { continue }
            var levels: [Int: Bool] = [:]
            for lvl in node.kids("lvl") {
                let level = lvl.attr("ilvl").flatMap { Int($0) } ?? 0
                let format = lvl.child("numFmt")?.attr("val") ?? "bullet"
                levels[level] = format != "bullet" && format != "none"
            }
            abstract[id] = levels
        }
        var out: [String: [Int: Bool]] = [:]
        for num in root.kids("num") {
            guard let numId = num.attr("numId"), let ref = num.child("abstractNumId")?.attr("val") else { continue }
            out[numId] = abstract[ref] ?? [:]
        }
        return out
    }

    // MARK: Styles

    private func resolved(_ styleId: String?) -> [DocxStyle] {
        var chain: [DocxStyle] = []
        var current = styleId
        var guardCount = 0
        while let id = current, let style = styles[id], guardCount < 8 {
            chain.append(style)
            current = style.basedOn
            guardCount += 1
        }
        return chain
    }

    func headingLevel(_ styleId: String?) -> Int? {
        for style in resolved(styleId) {
            let name = style.name.lowercased()
            if name == "title" { return 1 }
            if name.hasPrefix("heading") {
                let digits = name.dropFirst("heading".count).trimmingCharacters(in: .whitespaces)
                if let level = Int(digits) { return min(max(level, 1), 6) }
            }
            if let outline = style.outline, outline < 9 { return min(outline + 1, 6) }
        }
        if let id = styleId, styles[id] == nil, id.lowercased().hasPrefix("heading"),
           let level = Int(id.dropFirst("heading".count)) {
            return min(max(level, 1), 6)
        }
        return nil
    }

    private func styleName(_ styleId: String?) -> String {
        resolved(styleId).first?.name.lowercased() ?? (styleId ?? "").lowercased()
    }

    // MARK: Blocks

    func blocks(of container: OXNode, into out: inout MDBlocks) {
        for element in container.elements {
            switch element.local {
            case "p":
                let (text, list) = paragraph(element)
                out.add(text, list: list)
            case "tbl":
                out.add(table(element))
            case "sdt":
                if let content = element.child("sdtContent") { blocks(of: content, into: &out) }
            default:
                break
            }
        }
    }

    private func paragraph(_ p: OXNode) -> (String, Bool) {
        let pPr = p.child("pPr")
        let styleId = pPr?.child("pStyle")?.attr("val")
        let level = headingLevel(styleId)
        let text = OfficeMarkdown.render(inlineRuns(p), plain: level != nil)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return ("", false) }
        if let level { return (String(repeating: "#", count: level) + " " + text, false) }

        var numId = pPr?.child("numPr")?.child("numId")?.attr("val")
        var ilvl = pPr?.child("numPr")?.child("ilvl")?.attr("val").flatMap { Int($0) }
        if numId == nil {
            for style in resolved(styleId) where style.numId != nil {
                numId = style.numId
                ilvl = ilvl ?? style.ilvl
                break
            }
        }
        let name = styleName(styleId)
        if let numId, numId != "0" {
            let depth = max(ilvl ?? 0, 0)
            let ordered = numbering[numId]?[depth] ?? false
            return (String(repeating: "    ", count: depth) + (ordered ? "1. " : "- ") + text, true)
        }
        if name.hasPrefix("list bullet") { return ("- " + text, true) }
        if name.hasPrefix("list number") { return ("1. " + text, true) }
        if name == "quote" || name == "intense quote" { return ("> " + text, false) }
        return (text, false)
    }

    private func table(_ tbl: OXNode) -> String {
        var rows: [[String]] = []
        for tr in tbl.kids("tr") {
            var cells: [String] = []
            for tc in tr.kids("tc") {
                let parts = tc.kids("p").map { OfficeMarkdown.render(inlineRuns($0), plain: true)
                    .trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                cells.append(parts.joined(separator: " "))
                let span = tc.child("tcPr")?.child("gridSpan")?.attr("val").flatMap { Int($0) } ?? 1
                if span > 1 { cells.append(contentsOf: Array(repeating: "", count: min(span, 64) - 1)) }
            }
            rows.append(cells)
        }
        guard let header = rows.first else { return "" }
        return FormatMarkdown.renderTable(TableModel(header: header, rows: Array(rows.dropFirst())))
            .trimmingCharacters(in: .newlines)
    }

    // MARK: Inline

    private func inlineRuns(_ node: OXNode) -> [MDRun] {
        var runs: [MDRun] = []
        for element in node.elements {
            switch element.local {
            case "r":
                runs.append(contentsOf: run(element))
            case "hyperlink":
                let inner = inlineRuns(element)
                if let rid = element.attrs["r:id"], let rel = rels[rid], rel.external {
                    let label = OfficeMarkdown.render(inner)
                    runs.append(MDRun(text: label.isEmpty ? "" : "[\(label)](\(rel.target))"))
                } else {
                    runs.append(contentsOf: inner)
                }
            case "ins", "smartTag", "fldSimple", "customXml", "sdtContent":
                runs.append(contentsOf: inlineRuns(element))
            case "sdt":
                if let content = element.child("sdtContent") { runs.append(contentsOf: inlineRuns(content)) }
            default:
                break
            }
        }
        return runs
    }

    private func toggle(_ node: OXNode?) -> Bool {
        guard let node else { return false }
        return !["0", "false", "off"].contains(node.attr("val")?.lowercased() ?? "")
    }

    private func run(_ r: OXNode) -> [MDRun] {
        let props = r.child("rPr")
        let bold = toggle(props?.child("b"))
        let italic = toggle(props?.child("i"))
        let strike = toggle(props?.child("strike")) || toggle(props?.child("dstrike"))
        var runs: [MDRun] = []
        var pending = ""
        func flush() {
            if !pending.isEmpty {
                runs.append(MDRun(text: OfficeMarkdown.escape(pending), bold: bold, italic: italic, strike: strike))
                pending = ""
            }
        }
        for element in r.elements {
            switch element.local {
            case "t": pending += element.plainText
            case "tab": pending += " "
            case "noBreakHyphen": pending += "-"
            case "br", "cr":
                if element.attr("type") != "page" { pending += "  \n" }
            case "drawing", "pict":
                for blip in element.descendants("blip") {
                    let rid = blip.attrs["r:embed"] ?? blip.attrs["r:link"]
                    guard let rid, let rel = rels[rid] else { continue }
                    flush()
                    let alt = element.descendants("docPr").first?.attr("descr") ?? ""
                    runs.append(MDRun(text: "![\(alt)](\(rel.target))"))
                }
            default:
                break
            }
        }
        flush()
        return runs
    }
}
